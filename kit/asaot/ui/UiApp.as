// asaot.ui.UiApp -- the scheduler that owns the retained tree and runs the three
// passes (design doc sections 3 and 5.2).
//
// ONE INVALIDATE ENTRY POINT. Everything that changes goes through
// `invalidate(dirty)` (a single int OR) and, at the frame boundary, ONE reflow:
//
//   notify -> invalidate -> _pending |= dirty
//   ENTER_FRAME -> if pending: describe -> reconcile -> [measure -> solve -> arrange] -> paint
//
// A steady frame (no notify, no structure change, no hover) does NOTHING: no
// describe, no reconcile, no measure, no engine.calculate, no paint. That is the
// property CheckUi.as pins with counters, and it is the honest version of the
// design doc's "zero redraw" goal -- the design doc (section 5.2 / 11.1) already
// records that the window backend marks every visible window dirty every frame,
// so literal zero-redraw needs a backend idle mode; what we CAN and DO guarantee
// is zero describe/reflow work.
//
// The reflow runs inside the stage's ENTER_FRAME broadcast, i.e. on the frame
// boundary, BEFORE the window is presented (Stage_dispatchFrame runs before the
// present in the compiler's frame pump), so a notify on frame N is visible in the
// same frame's present.
package asaot.ui
{
    import asaot.ui.anim.Anim;
    import asaot.ui.anim.Motion;
    import asaot.ui.anim.Tween;
    import asaot.ui.as3.As3LayoutEngine;
    import asaot.ui.style.Edges;

    import flash.display.BitmapData;
    import flash.display.DisplayObject;
    import flash.display.DisplayObjectContainer;
    import flash.display.InteractiveObject;
    import flash.display.Stage;
    import flash.events.Event;
    import flash.events.FocusEvent;
    import flash.events.KeyboardEvent;
    import flash.events.MouseEvent;
    import flash.events.TouchEvent;
    import flash.geom.Matrix;
    import flash.text.TextField;
    import flash.ui.Mouse;
    import flash.ui.MouseCursor;
    import flash.ui.Multitouch;
    import flash.utils.Dictionary;
    import flash.utils.getTimer;

    public class UiApp
    {
        public var view:View;
        public var engine:LayoutEngine;
        public var cfg:Object;
        public var stage:Stage;
        public var stageContainer:DisplayObjectContainer;

        // Reused per-node scratch for layoutGet, so arrange allocates nothing.
        public var rectScratch:Array;

        // ---- pass counters (the CheckUi invariants read these) ----------
        public var describeCalls:int;
        public var reconcileVisits:int;
        public var layoutSolves:int;
        public var measurePasses:int;
        public var arrangePasses:int;
        public var paintPasses:int = 0;
        // Bumped by every scroll viewport whose PUBLISHED slide moved (see
        // ScrollViewWidget.paint). The slide is written during paint, i.e. after both
        // trees were solved, so `reflow` compares this epoch with the one the overlay
        // was last solved at and re-solves it in the same frame when a pane slid under
        // an open popover/menu (probes/widgets/popover-scroll).
        public var scrollEpoch:int = 0;
        public var invalidateCalls:int;
        public var enterFrameTicks:int;
        // Keyboard/focus diagnostics. `tabMoves` counts ring moves the LIBRARY
        // performed (not the runtime's own), `keyEvents` counts every KEY_DOWN the
        // stage handed us -- so a probe can tell "the key never arrived" from
        // "it arrived and nothing handled it".
        public var tabMoves:int;
        public var keyEvents:int;

        // Reused scratch for the two per-keypress walks (a keymap context set and the
        // ordered tab ring). Steady state allocates nothing: AGENTS.md's hot-path rule
        // applies to a key repeat exactly as it does to a frame.
        private var ctxScratch:Array = [];
        private var ringScratch:Vector.<UiNode> = new Vector.<UiNode>();

        // ---- the platform facts (MOBILE.md E1) ---------------------------
        // ONE owner, so every consumer (this class today, a widget that needs the
        // keyboard rect tomorrow) reads the same answers. Never null: an app that
        // says nothing gets `DesktopEnv`, which is the honest floor for every target
        // this library can build today.
        public var env:Env;
        private var _envSub:Subscription;
        // A safe-area change arrives OUTSIDE the frame (a platform callback), but the
        // fold happens INSIDE one, so the request is latched here rather than acted
        // on from the callback: folding mid-frame would write engine style during a
        // paint pass.
        private var _safeDirty:Boolean;
        // Diagnostics: how many Env notifications this app has folded. A probe that
        // expects "one" change and gets two has found a double-notify in the
        // producer, which is otherwise invisible.
        public var envChanges:int;

        private var root:UiNode;
        // The keyboard owner. Library state, not display-list state: see
        // UiNode.tabEnabled for why the tab ring is a walk of the retained tree
        // rather than the runtime's `as_tab_scan`.
        private var _focus:UiNode;
        // The SECOND retained root: everything that floats above the layout tree
        // (dialog / drawer / popover / menu / toast). Reconciled from
        // View.renderOverlay(). It is a separate display object attached after
        // the main root, so it is painted last and can cover the whole window;
        // it never participates in the main tree's flex layout.
        private var overlayRoot:UiNode;
        // The FPS HUD's own tree (see showFps). A THIRD retained root: chrome that
        // must sit above BOTH author trees and must never take a click. Its backing
        // is attached LAST and re-raised on every reconcile, which is the whole
        // "nothing can cover it" guarantee -- there is no z-index in this engine.
        private var _fps:FpsPanel;
        private var fpsRoot:UiNode;
        private var _fpsDirty:Boolean;
        private var reconciler:Reconciler;
        private var _pending:int;
        private var _needsPaint:Boolean;
        private var _solvedW:Number = 0;
        // The `scrollEpoch` the overlay tree was last solved at.
        private var _overlayEpoch:int = 0;
        private var _solvedH:Number;
        private var _running:Boolean;
        // The palette generation this app has already applied. `Theme.themeEpoch()`
        // changes when `Theme.setTheme()` swaps the palette; the difference is the whole
        // signal that a theme switch happened, and it is checked once per frame.
        private var _themeEpoch:int;
        // The same latch for `I18n.epoch()`. Kept SEPARATE from `_themeEpoch` because
        // the two events ask for different work: a palette swap must re-resolve every
        // node's style, a language swap only changes the strings a factory read.
        private var _i18nEpoch:int;
        // ... and a THIRD latch for `Theme.metricsEpoch()`. A geometry swap is the one
        // event that needs BOTH the palette swap's work and a re-solve, which is
        // exactly why it gets its own epoch instead of reusing `_themeEpoch` (that
        // would push every palette swap through a layout pass for nothing).
        private var _metricsEpoch:int;
        // A1: the opt-in animated theme swap (null until first used).
        private var _themeTrans:ThemeTransition;
        // A2: follow the system appearance / reduced-motion (default off).
        private var _followSystem:Boolean;
        private var _sysDirty:Boolean;

        // ---- opt-in phase profiling -------------------------------------
        // The `perf` probe times whole operations (one reflow of a describe),
        // which cannot say WHICH phase a frame went to. These counters split a
        // reflow into render / reconcile / measure / solve / arrange / paint and
        // are only touched when `profile` is on, so a shipping app pays a single
        // boolean test per phase. getTimer() is integer milliseconds: a phase
        // under 1 ms reads 0 on a given frame, which is why the probe averages
        // over hundreds of frames instead of trusting one.
        public static var profile:Boolean = false;
        public var profRenderMs:Number = 0;
        public var profReconcileMs:Number = 0;
        public var profMeasureMs:Number = 0;
        public var profSolveMs:Number = 0;
        public var profArrangeMs:Number = 0;
        public var profPaintMs:Number = 0;
        public var profFrames:int = 0;
        public var profRenderMax:Number = 0;
        public var profMeasureMax:Number = 0;

        public function UiApp(view:View):void
        {
            this.view = view;
            // The pure-AS3 engine is the ONLY implementation: the native (Yoga)
            // path is shelved (seam/README.md section 2), so there is no
            // compile-time switch and no silent fallback.
            this.engine = new As3LayoutEngine();
            this.cfg = this.engine.createConfig(0, true);   // web defaults: row + stretch
            this.rectScratch = [0, 0, 0, 0];
            this.reconciler = new Reconciler(this);
            this.root = null;
            this._fps = null;
            this.fpsRoot = null;
            this._fpsDirty = false;
            this._pending = 0;
            this._needsPaint = false;
            this._solvedW = -1;
            this._solvedH = -1;
            this._running = false;
            this._themeEpoch = Theme.themeEpoch();
            this._i18nEpoch = I18n.epoch();
            this._metricsEpoch = Theme.metricsEpoch();
            this._themeTrans = null;
            this._followSystem = false;
            this._sysDirty = false;
            this.describeCalls = 0;
            this.reconcileVisits = 0;
            this.layoutSolves = 0;
            this.measurePasses = 0;
            this.arrangePasses = 0;
            this.paintPasses = 0;
            this.invalidateCalls = 0;
            this.enterFrameTicks = 0;
            this.tabMoves = 0;
            this.keyEvents = 0;
            this._focus = null;
            // Touch: one router per app. `hasHover` defaults to TRUE because every
            // target this library can build today is a desktop window -- a platform
            // that knows better calls setHasHover(false) and hover stops existing.
            this.router = new PointerRouter(this);
            this._hasHover = true;
            this._synthetic = false;
            this.syntheticMoves = 0;
            this.pickCalls = 0;
            // The env comes FIRST, before the router is even consulted, because
            // `_hasHover` above is the default for "no platform said otherwise" and
            // bindEnv(null-answer) must be able to correct it. DesktopEnv is the
            // floor rather than a placeholder: see its header for which of the nine
            // facts it may honestly claim.
            this.env = new DesktopEnv();
            this._envSub = null;
            this._safeDirty = false;
            this.envChanges = 0;
            if (view != null) view.attachApp(this);
        }

        public function mount(stage:Stage):void
        {
            this.stage = stage;
            // THE RUNTIME'S TOUCH->MOUSE MAPPING IS OFF (AIR 3's
            // Multitouch.mapTouchToMouse, default true). This library IS the touch
            // policy: PointerRouter decides press / tap / drag / long-press from the
            // TOUCH stream (slop, the scroller delay, a revoked drag), then synthesizes
            // the node-level mouse events the widgets already listen for. A mapped
            // mouse press from the runtime cannot be taken back once a widget has seen
            // it, so leaving it on would double every tap -- measured with XCUITest on
            // a real finger: one tap fired a button's click twice and a checkbox
            // toggled twice, i.e. back to where it started. It would also click after a
            // scroll drag, which the router exists to prevent.
            //
            // A REAL mouse is unaffected: the flag only filters the events the runtime
            // derived from a touch, so desktop hover/press/click keep working exactly
            // as before. An app that wants the runtime's mapping back can set the
            // property again after mount().
            Multitouch.mapTouchToMouse = false;
            // NOTE: the root backing is NOT attached here, so the author keeps
            // the design doc's `stage.addChild(root)` idiom explicit (call
            // attachRoot()). This also lets `mount` build + lay out the tree
            // before the window exists.
            this.view.mount(stage);
            stage.addEventListener(Event.ENTER_FRAME, onEnterFrame);
            stage.addEventListener(Event.RESIZE, onResize);
            // Keyboard and runtime focus. KEY_DOWN bubbles from whatever the runtime
            // made the target (the focused object, else the stage), so ONE stage
            // listener sees every key in the window.
            stage.addEventListener(KeyboardEvent.KEY_DOWN, onKeyDown);
            // The runtime focuses a TextField on mouse-down by itself (measured on
            // adl: FOCUS_IN fires BEFORE the field's own mouseDown listener). We
            // mirror that into library focus so the ring, the tab anchor and the
            // input's commit-on-blur all agree with what the runtime did.
            stage.addEventListener(FocusEvent.FOCUS_IN, onStageFocusIn);
            stage.addEventListener(FocusEvent.FOCUS_OUT, onStageFocusOut);
            // Hover (see the block above). ONE listener, for the whole window, on
            // purpose -- and now that G25 is fixed the reason is no longer "roll events
            // do not exist" but "one listener, sharing the click's hit test".
            stage.addEventListener(MouseEvent.MOUSE_MOVE, onStageMouseMove);
            stage.addEventListener(Event.MOUSE_LEAVE, onStageMouseLeave);
            // TOUCH. One stage listener per phase, exactly like the mouse above: a
            // phase target is recomputed by the platform per touch, and a per-node
            // listener would be one more thing that can outlive its node.
            //
            // Today nothing in the runtime dispatches these (G5 in compiler-gaps.md:
            // the window backend has no touch source), so the only sequences that
            // arrive are ones a program synthesizes -- the routing and press semantics
            // are checkable either way, and `probes/widgets/pointer-touch` is what
            // keeps this honest.
            stage.addEventListener(TouchEvent.TOUCH_BEGIN, onStageTouchBegin);
            stage.addEventListener(TouchEvent.TOUCH_MOVE, onStageTouchMove);
            stage.addEventListener(TouchEvent.TOUCH_END, onStageTouchEnd);
            stage.addEventListener(InputConstants.TOUCH_CANCEL, onStageTouchCancel);
            this._running = true;
            this.invalidate(Dirty.ALL);
            this.reflow();
        }

        // The author-facing `stage.addChild(root)` step: attach the retained
        // root display object to the container. Idempotent.
        public function attachRoot():void
        {
            this.stageContainer = this.stage;
            if (this.root != null && this.root.backing != null && this.root.backing.parent == null
                && this.stageContainer != null)
            {
                this.stageContainer.addChild(this.root.backing);
            }
            // The HUD's tree can have been described BEFORE this call (showFps()
            // invoked before mount), so it is attached here as well -- and LAST,
            // which is exactly what makes it the topmost object on the stage.
            if (this.fpsRoot != null && this.fpsRoot.backing != null
                && this.fpsRoot.backing.parent == null && this.stageContainer != null)
            {
                this.stageContainer.addChild(this.fpsRoot.backing);
                this.markFpsChrome();
            }
        }

        // ---- the FPS HUD (showFps) ----------------------------------------
        // `showFps("top-right")` mounts a frame-rate panel in a THIRD retained tree
        // described by `asaot.ui.FpsPanel`. WHY A THIRD TREE AND NOT A CHILD OF THE
        // OVERLAY: `View.renderOverlay()` belongs to the AUTHOR (dialog, drawer,
        // popover, toast), and appending library chrome to it would put a node in
        // every app's overlay root that the author never described -- a dialog's
        // own tree would sit one child deeper, and a probe pinning "the overlay has
        // N children" would then be measuring the HUD instead of the app.
        //
        // The panel is OPT-IN, OFF by default: an instrument that appears without
        // being asked for is not chrome, it is a defect.
        public function showFps(corner:String = "top-right"):void
        {
            // The constructor validates the corner and THROWS on an unknown one --
            // a silently mis-placed HUD is a bug you would only find in a screenshot.
            if (this._fps == null)
            {
                this._fps = new FpsPanel(corner);
            }
            else if (this._fps.corner != corner)
            {
                // A CORNER CHANGE REBUILDS THE NODES, it does not merely re-describe
                // them. `inset` merges PER COMPONENT in the style resolver (a null side
                // means "keep the parent's"), so describing the same node with
                // `[12,12,null,null]` after `[null,null,12,12]` produces a box pinned to
                // ALL FOUR edges -- measured: a 104x216 slab in the wrong corner.
                // Dropping the retained tree rebuilds it from the baseline, where no
                // inset is set yet. The MEASUREMENT survives (same FpsPanel).
                this._fps.setCorner(corner);
                this.dropFpsRoot();
            }
            this._fpsDirty = true;
            // Describe NOW when the app is already mounted. The caller is typically
            // an entry point that captures `stage.numChildren` as a baseline on the
            // next line; a root that appeared two frames later would read as a leak.
            if (this.stage != null && this.view != null) this.reflow();
            else this.invalidate(Dirty.ALL);
        }

        public function hideFps():void
        {
            this.dropFpsRoot();
            this._fps = null;
            this._fpsDirty = false;
        }

        // Tear the HUD's tree down but keep its sampled numbers (see showFps).
        private function dropFpsRoot():void
        {
            if (this.fpsRoot != null)
            {
                this.reconciler.destroyRoot(this.fpsRoot);
                this.fpsRoot = null;
            }
            this._fpsDirty = true;
        }

        // The panel's own published numbers, for a probe or an in-app readout.
        // Null while the HUD is hidden.
        public function fpsPanel():FpsPanel
        {
            return this._fps;
        }

        // One describe + solve + paint of the HUD tree. Deliberately NOT routed
        // through the main-tree branches above: the HUD changes on its own clock
        // (4x/second), and a reflow of the whole page to update three numbers would
        // make the instrument a measurable part of what it measures.
        private function reflowFps(availW:Number, availH:Number):void
        {
            this._fpsDirty = false;
            this.fpsRoot = this.reconciler.reconcile(this.fpsRoot, this._fps.describe(), null);
            if (this.fpsRoot.backing != null && this.fpsRoot.backing.parent == null
                && this.stageContainer != null)
            {
                this.stageContainer.addChild(this.fpsRoot.backing);
            }
            this.markFpsChrome();
            this.solveRoot(this.fpsRoot, availW, availH);
            this.paintAll(this.fpsRoot);
            this.raiseFps();
        }

        // BOTH FLAGS. `mouseEnabled = false` only stops the HUD's own box from
        // reporting a hit; `as_pick_hit_m` still walks its CHILDREN, and the panel
        // has a painted background, so it would answer for them. mouseChildren =
        // false takes the whole subtree out of the hit test, which is what "chrome
        // drawn over content" has to mean: the control underneath keeps its clicks.
        private function markFpsChrome():void
        {
            if (this.fpsRoot == null || this.fpsRoot.backing == null) return;
            this.fpsRoot.backing.mouseEnabled = false;
            this.fpsRoot.backing.mouseChildren = false;
        }

        // Keep the HUD the LAST child of the container. Normally it already is
        // (it was attached after both author roots); this repairs the case where a
        // root was re-attached later in the frame.
        private function raiseFps():void
        {
            if (this.fpsRoot == null || this.fpsRoot.backing == null) return;
            if (this.stageContainer == null || this.fpsRoot.backing.parent == null) return;
            var top:int = this.stageContainer.numChildren - 1;
            if (top >= 0 && this.stageContainer.getChildIndex(this.fpsRoot.backing) != top)
            {
                this.stageContainer.setChildIndex(this.fpsRoot.backing, top);
            }
        }

        public function rootDisplay():DisplayObject
        {
            return this.root != null ? this.root.backing : null;
        }

        // The overlay root (null until the view first returns a non-null
        // renderOverlay()). Exposed for tests and for widgets that need the
        // window-sized coordinate space.
        public function getOverlayRoot():UiNode
        {
            return this.overlayRoot;
        }

        public function overlayDisplay():DisplayObject
        {
            return this.overlayRoot != null ? this.overlayRoot.backing : null;
        }

        // The HUD's retained root (null until showFps() describes one). Exposed for
        // the same reason as getOverlayRoot(): a test has to be able to read the
        // tree the panel lives in, and it is deliberately NOT a child of either
        // author tree.
        public function getFpsRoot():UiNode
        {
            return this.fpsRoot;
        }

        // ---- the single dirty entry point -------------------------------
        public function invalidate(dirty:int):void
        {
            this._pending = this._pending | dirty;
            this.invalidateCalls = this.invalidateCalls + 1;
        }

        // Hover / press: decoration only, never a reflow (section 3.3).
        public function markPaint(node:UiNode):void
        {
            node.dirty = node.dirty | Dirty.M_PAINT;
            this._needsPaint = true;
        }

        // ---- pointer: hover is DERIVED here, not received -----------------
        //
        // G25 IS FIXED (v0.4.239): the runtime dispatches rollOver/rollOut/mouseOver/
        // mouseOut per object, with AIR's ordering. This block is therefore NOT a
        // workaround any more, and it stays for two reasons that are about this library:
        //
        //   1. THE HIT TEST MUST BE THE CLICK'S. `as_pick_hit` is what routes a click;
        //      deriving hover from rectangles computed here would be a SECOND rule, and
        //      its failure mode -- a control that lights up but cannot be clicked -- is
        //      invisible in every screenshot.
        //   2. ONE LISTENER FOR THE WINDOW, NOT ONE PER NODE. The chain is recomputed
        //      from the hit object's ancestry, so no node owns a listener that could
        //      outlive it and run a closure over nulled fields.
        //
        // MOUSE_MOVE bubbles and, when nothing is hit, targets the stage. Hit target ->
        // nearest registered backing -> that node plus every ANCESTOR of it (ANCESTORS
        // because AIR's mouseOver bubbles: a card with a hover background must light
        // while the pointer is over its children).
        //
        // AND IT IS CHECKED AGAINST THE ENGINE. Since the fix, `probes/widgets/pointer`
        // catches the runtime's OWN mouseOver at the stage and asserts its target lies
        // inside the node this code hovers, and that rollOver reaches the entered node
        // and its ancestors but no sibling subtree. "Our hover is the engine's hover"
        // is a measurement there, not a claim here.
        private var _nodeOf:Dictionary;     // backing -> UiNode (identity lookup)
        private var _regCount:int;          // entries in _nodeOf (O(1) diagnostic)
        private var _hover:UiNode;          // deepest node under the pointer
        public var hoverMoves:int;          // every MOUSE_MOVE the stage sent

        // ---- touch (MOBILE.md M0) ---------------------------------------
        //
        // The router turns a touch series into the mouse vocabulary the kinds already
        // speak; it is the ONLY consumer of TouchEvent in the library. `_synthetic`
        // marks the events the router itself dispatches, because they bubble back to
        // this same stage listener -- and re-deriving hover from a target this app
        // chose would make the derived hover agree with itself by construction, which
        // is exactly the failure mode the block above exists to prevent.
        public var router:PointerRouter;
        private var _hasHover:Boolean;      // false on touch-first devices (MOBILE.md E1/P5)
        private var _synthetic:Boolean;
        public var syntheticMoves:int;      // MOUSE_MOVEs the router dispatched
        public var pickCalls:int;           // pickAt() calls (O(tree); press-rate only)

        // Called by UiNode.createBacking. The registry is how a hit target (which
        // may be a TextField or a child node's backing) finds its owner in O(depth)
        // instead of an O(tree) walk per mouse move.
        public function nodeBackingBuilt(n:UiNode):void
        {
            if (n == null || n.backing == null) return;
            if (this._nodeOf == null) this._nodeOf = new Dictionary();
            if (this._nodeOf[n.backing] == null) this._regCount = this._regCount + 1;
            this._nodeOf[n.backing] = n;
        }

        // Called by UiNode.destroySubtree BEFORE the node's fields are nulled.
        public function nodeBackingGone(n:UiNode):void
        {
            if (n == null) return;
            // A destroyed node must not survive in two places. The registry is a
            // GC root for both key and value (a leak), and the hover chain would
            // hold a node whose `app` is null -- the next mouse move would then
            // run `app.markPaint` on null, i.e. exactly the #1009 that the
            // listener teardown of 2026-10-24 removed.
            if (this._nodeOf != null && n.backing != null && this._nodeOf[n.backing] == n)
            {
                delete this._nodeOf[n.backing];
                this._regCount = this._regCount - 1;
            }
            if (this._hover != null && this.onChain(this._hover, n)) this.setHoverTarget(null);
        }

        // Diagnostics: how many backings are registered. Read only by probes -- a
        // leak here is invisible on screen (the stale entries draw nothing).
        public function hoverRegistryCount():int
        {
            return this._regCount;
        }

        public function getHover():UiNode
        {
            return this._hover;
        }

        // Is `n` on `x`'s ancestor chain (or `x` itself)?
        private function onChain(x:UiNode, n:UiNode):Boolean
        {
            var p:UiNode = x;
            while (p != null)
            {
                if (p == n) return true;
                p = p.parent;
            }
            return false;
        }

        // The node that owns a display object: walk UP from the hit target until a
        // registered backing appears. The runtime answers the pick with the
        // DEEPEST interactive object (a selectable TextField, a child node's
        // backing), and every one of those lives inside exactly one node's
        // backing, so the walk is bounded by the display depth.
        public function nodeAt(o:DisplayObject):UiNode
        {
            if (this._nodeOf == null) return null;
            var d:DisplayObject = o;
            while (d != null)
            {
                var n:UiNode = this._nodeOf[d] as UiNode;
                if (n != null) return n;
                d = d.parent;
            }
            return null;
        }

        // ---- lifted nodes (an OPEN popup, re-parented onto the stage container) --
        // A lifted node's stage position is derived from its ANCESTORS' scroll offsets
        // (UiNode.visualX/Y), and scrolling a pane repaints the pane, not the open
        // dropdown above it. The node therefore never gets a dirty bit of its own, and
        // nothing else would re-seat it: the popup would stay where the trigger was
        // before the wheel turned (probes/widgets/select-scroll). The list is re-seated
        // once per frame at the end of the reflow, and it is EMPTY unless a popup is
        // open, so the loop costs nothing in the common case.
        private var liftedList:Vector.<UiNode>;

        public function registerLifted(n:UiNode):void
        {
            if (this.liftedList == null) this.liftedList = new Vector.<UiNode>();
            for (var i:int = 0; i < this.liftedList.length; i++)
            {
                if (this.liftedList[i] == n) return;
            }
            this.liftedList.push(n);
        }

        public function unregisterLifted(n:UiNode):void
        {
            if (this.liftedList == null) return;
            for (var i:int = 0; i < this.liftedList.length; i++)
            {
                if (this.liftedList[i] == n)
                {
                    this.liftedList.splice(i, 1);
                    return;
                }
            }
        }

        public function liftedCount():int
        {
            return this.liftedList == null ? 0 : this.liftedList.length;
        }

        // This frame's scrollRect values are final by now (the paint pass has run).
        private function reseatLifted():void
        {
            if (this.liftedList == null || this.liftedList.length == 0) return;
            var i:int = this.liftedList.length - 1;
            while (i >= 0)
            {
                var n:UiNode = this.liftedList[i];
                // A node that closed (or was unmounted) in this pass: drop it here so
                // the list cannot accumulate dead entries.
                if (!n.lifted || n.backing == null)
                {
                    this.liftedList.splice(i, 1);
                    i--;
                    continue;
                }
                var x:Number = n.visualX();
                var y:Number = n.visualY();
                if (n.backing.x != x) n.backing.x = x;
                if (n.backing.y != y) n.backing.y = y;
                i--;
            }
        }

        public function setHoverTarget(n:UiNode):void
        {
            var old:UiNode = this._hover;
            if (old == n) return;
            this._hover = n;
            // Clear the old chain MINUS the ancestors the new one still has:
            // sliding from a label onto the button beside it must not blink the
            // parent's hover off for a frame.
            var p:UiNode = old;
            while (p != null)
            {
                if (!this.onChain(n, p)) p.setHover(0);
                p = p.parent;
            }
            p = n;
            while (p != null)
            {
                p.setHover(1);
                p = p.parent;
            }
            this.applyCursor();
        }

        // Mouse.cursor is PROCESS-WIDE and it OVERRIDES the runtime's own rule
        // (src/emit.ts ASC_window_update_cursor only computes ibeam/hand while
        // cursor == "auto"), so a stale "hand" would stick to the whole window and
        // a text field would lose its I-beam. Hence: re-derive from the hover
        // chain on every change, and hand the decision back with "auto" when
        // nothing on the chain asks for a shape.
        public function applyCursor():void
        {
            var want:String = null;
            var p:UiNode = this._hover;
            while (p != null)
            {
                var c:String = p.resolved != null ? p.resolved.cursor : null;
                if (c != null) { want = c; break; }
                p = p.parent;
            }
            if (want == null) want = MouseCursor.AUTO;
            if (Mouse.cursor != want) Mouse.cursor = want;
        }

        private function onStageMouseMove(e:MouseEvent):void
        {
            this.hoverMoves = this.hoverMoves + 1;
            // A MOVE THE ROUTER INVENTED IS NOT EVIDENCE OF A POINTER. It bubbled here
            // from an event we crafted for a node we picked, so its target IS our own
            // guess -- deriving hover from it would let the router confirm itself.
            if (this._synthetic) return;
            // A finger has no "over" (MOBILE.md P5). Clear the chain rather than freeze
            // it: otherwise the last desktop hover stays lit for the rest of the session.
            if (!this._hasHover)
            {
                this.setHoverTarget(null);
                return;
            }
            this.setHoverTarget(this.nodeAt(e.target as DisplayObject));
        }

        private function onStageMouseLeave(e:Event):void
        {
            this.setHoverTarget(null);
        }

        // ---- touch routing (MOBILE.md M0) --------------------------------
        //
        // The four phases are forwarded, not interpreted: press delay, slop and long
        // press are one policy and it lives in PointerRouter, so a second touch channel
        // later (pen, platform stylus) reuses the same decisions.

        private function onStageTouchBegin(e:TouchEvent):void { this.router.begin(e); }
        private function onStageTouchMove(e:TouchEvent):void { this.router.move(e); }
        private function onStageTouchEnd(e:TouchEvent):void { this.router.end(e); }
        private function onStageTouchCancel(e:TouchEvent):void { this.router.cancel(e); }

        // Does this window have a hovering pointer at all? A touch-first platform sets
        // this to false and the 103 hover branches in the kinds stop running -- one
        // verdict here instead of a `hasHover` test inside every widget (MOBILE.md P5).
        public function setHasHover(v:Boolean):void
        {
            if (this._hasHover == v) return;
            this._hasHover = v;
            if (v)
            {
                if (this._hover != null) this.applyCursor();
            }
            else
            {
                this.setHoverTarget(null);
            }
        }

        public function hasHover():Boolean
        {
            return this._hasHover;
        }

        // ---- the environment (MOBILE.md E1) --------------------------------
        //
        // `bindEnv` is the ONE place an app tells the kit what the platform is. It
        // does two things and nothing else: it reads the answers that have a
        // consumer TODAY (hasHover -> the 103 hover branches; safeArea -> the root
        // padding), and it subscribes so a change to either is honoured without the
        // app calling back.
        //
        // THE OTHER SEVEN FACTS ARE DELIVERED, NOT CONSUMED -- on purpose, and the
        // `Env` interface says which: keyboardRect needs S7, appState needs E7,
        // isDark needs E5, reduceMotion needs E8, locale needs E6. Delivering them
        // through one interface now is what lets each of those land as a consumer
        // instead of as a change to the shape every backend implements.
        //
        // Binding twice is legal: the old subscription is dropped, which is what a
        // probe that swaps a fake env for the real one needs.
        public function bindEnv(e:Env):void
        {
            if (e == null)
            {
                // NOT a silent fallback to the desktop answers: an app that binds
                // null has a bug, and hiding it would make "why is there no hover"
                // a build-wide mystery.
                throw new Error('asaot.ui: bindEnv(null) -- an app always has an Env; keep the DesktopEnv '
                    + 'or bind a real one');
            }
            if (this._envSub != null)
            {
                this._envSub.cancel();
                this._envSub = null;
            }
            this.env = e;
            var self:UiApp = this;
            this._envSub = e.subscribe(function (d:int):void { self.envChanged(d); });
            this.envChanged(0);
        }

        // A notification means "something in the environment moved"; the app does not
        // branch on which, because every consumer reads the value it needs and the
        // compare-before-notify writers on EnvBase already suppressed no-ops.
        //
        // The work is LATCHED, never done here: a platform callback can arrive
        // outside the frame, and folding an inset means writing engine style and
        // re-resolving nodes -- which must happen at a frame boundary, exactly like
        // every other change in this class.
        private function envChanged(dirty:int):void
        {
            this.envChanges = this.envChanges + 1;
            if (this.env == null) return;
            this.setHasHover(this.env.hasHover);
            this._safeDirty = true;
            // A2: a system appearance / reduced-motion change is folded at the next
            // frame boundary (syncSystemEnv), never inside the platform callback.
            this._sysDirty = true;
            // A reflow has to RUN for the latch to be consumed. `_needsPaint` is the
            // cheapest honest wake-up: it asks for a frame boundary without asking
            // for a re-describe (the description did not change -- the platform
            // did), and the layout gate then sees the bits the fold raises.
            if (this.root != null) this._needsPaint = true;
        }

        // ---- A2: follow the system (MOBILE.md E5 / E8) ----------------------
        // OPT-IN. Default off: the author owns Theme and Motion.reducedMotion exactly
        // as before. With it on, the OS drives BOTH -- Env.isDark picks the palette and
        // Env.reduceMotion drives the accessibility switch -- and a change to either is
        // honoured without the app calling back. The fold is latched (_sysDirty) and
        // runs at a frame boundary, like every other engine write.
        public function get followSystem():Boolean { return this._followSystem; }

        public function setFollowSystem(v:Boolean):void
        {
            this._followSystem = v;
            if (v)
            {
                this._sysDirty = true;
                this.syncSystemEnv();
                this._needsPaint = true;
            }
        }

        private function syncSystemEnv():void
        {
            if (!this._followSystem || this.env == null) return;
            Motion.reducedMotion = this.env.reduceMotion;
            var want:ThemeTokens = this.env.isDark ? ThemeTokens.dark() : ThemeTokens.light();
            if (!Theme.isTheme(want)) Theme.setTheme(want);
            this._sysDirty = false;
        }

        // ---- A1: the animated theme swap (opt-in) ---------------------------
        // `setTheme` stays the instant default. This is the same swap plus a snapshot
        // reveal (fade / circle / sweep). Reduced motion, ms <= 0, type "none", or an
        // unmounted stage all collapse to the plain instant swap -- never a silent
        // animation behind the accessibility switch's back.
        public function setThemeAnimated(t:ThemeTokens, opts:Object = null):void
        {
            var type:String = "fade";
            var ms:Number = 240;
            var ox:Number = NaN;
            var oy:Number = NaN;
            if (opts != null)
            {
                if (opts.type != null) type = String(opts.type);
                if (opts.ms != null) ms = Number(opts.ms);
                if (opts.originX != null) ox = Number(opts.originX);
                if (opts.originY != null) oy = Number(opts.originY);
            }
            if (type != "fade" && type != "circle" && type != "sweep" && type != "none")
            {
                throw new Error('asaot.ui: setThemeAnimated type must be fade|circle|sweep|none (got "'
                    + type + '")');
            }
            if (Motion.reducedMotion || ms <= 0 || type == "none" || this.stage == null)
            {
                Theme.setTheme(t);
                if (this.root != null) this.markThemeDirty(this.root);
                if (this.overlayRoot != null) this.markThemeDirty(this.overlayRoot);
                this.invalidate(Dirty.THEME);
                this.reflow();
                this._themeEpoch = Theme.themeEpoch();
                return;
            }
            var w:Number = this.stage.stageWidth > 0 ? this.stage.stageWidth : this._solvedW;
            var h:Number = this.stage.stageHeight > 0 ? this.stage.stageHeight : this._solvedH;
            if (isNaN(ox)) ox = w / 2;
            if (isNaN(oy)) oy = h / 2;
            if (this._themeTrans == null) this._themeTrans = new ThemeTransition();
            this._themeTrans.cancel();
            // OLD appearance, then the swap reflowed synchronously, then NEW.
            // SNAPSHOTS ARE CAPTURED AT DEVICE RESOLUTION, not logical: on a HiDPI
            // backing (contentsScaleFactor > 1) a logical-size bitmap would be
            // upscaled when displayed, blurring the reveal and misaligning it with
            // the sharp live tree (the shimmer/jitter at the mask edge). draw() with
            // a scale matrix re-rasterizes the display list at full device pixels;
            // ThemeTransition scales the Bitmap back to logical so it lands 1:1.
            var scale:Number = this.stage.contentsScaleFactor;
            if (!(scale > 0)) scale = 1;
            var dw:int = Math.round(w * scale);
            var dh:int = Math.round(h * scale);
            var snapM:Matrix = new Matrix(scale, 0, 0, scale);
            var oldBd:BitmapData = new BitmapData(dw, dh, true, 0x00000000);
            oldBd.draw(this.stage, snapM);
            Theme.setTheme(t);
            if (this.root != null) this.markThemeDirty(this.root);
            if (this.overlayRoot != null) this.markThemeDirty(this.overlayRoot);
            this.invalidate(Dirty.THEME);
            this.reflow();
            this._themeEpoch = Theme.themeEpoch();
            var newBd:BitmapData = new BitmapData(dw, dh, true, 0x00000000);
            newBd.draw(this.stage, snapM);
            this._themeTrans.begin(this.stageContainer, oldBd, newBd, type, ms, ox, oy, w, h);
            this._needsPaint = true;
        }

        public function get themeTransitionActive():Boolean
        {
            return this._themeTrans != null && this._themeTrans.active;
        }

        public function get themeTransitionProgress():Number
        {
            return this._themeTrans == null ? 1 : this._themeTrans.progress;
        }

        // Push the platform's insets onto every node that claims them. ONE walk, on
        // the frames that can change either input: a reconcile (a new node, or a
        // flipped `safeArea:` opt) or an Env notification. A settled frame does not
        // run this at all -- the same invariant CheckUi pins for describe/measure.
        //
        // The OVERLAY root gets it too: a dialog is drawn on top of the whole window
        // and must clear the notch as well. Nodes inside either tree that did not
        // declare the opt are left alone (their mask is NONE, so the fold never
        // touches their padding).
        private function applySafeArea():void
        {
            this._safeDirty = false;
            var ins:Edges = this.env != null ? this.env.safeArea : null;
            if (ins == null)
            {
                throw new Error('asaot.ui: Env.safeArea returned null -- an Env must answer all four sides '
                    + '(use Edges.of(0,0,0,0) for "none")');
            }
            if (this.root != null) this.applySafeAreaIn(this.root, ins);
            if (this.overlayRoot != null) this.applySafeAreaIn(this.overlayRoot, ins);
        }

        private function applySafeAreaIn(n:UiNode, ins:Edges):void
        {
            var m:int = n.safeAreaMask;
            if (m != SafeArea.NONE)
            {
                n.setSafeInsets((m & SafeArea.TOP) != 0 ? ins.top : 0,
                    (m & SafeArea.RIGHT) != 0 ? ins.right : 0,
                    (m & SafeArea.BOTTOM) != 0 ? ins.bottom : 0,
                    (m & SafeArea.LEFT) != 0 ? ins.left : 0);
            }
            var kids:Vector.<UiNode> = n.children;
            for (var i:int = 0; i < kids.length; i++) this.applySafeAreaIn(kids[i], ins);
        }

        // THE NODE UNDER A ROOT-SPACE POINT. Touch arrives without a target (the
        // platform that would have hit-tested for us does not exist here -- G5), so the
        // library has to answer the question itself, and the honest way is to ask the
        // ENGINE's geometry rather than re-derive rectangles: `hitTestPoint(true)` is
        // the same painted-content region `as_pick_hit` walks, so a mask, a scrollRect
        // or a rotated child is accounted for by the code that draws it.
        //
        // What is NOT delegated is the ORDER: deepest first, later siblings on top, the
        // overlay tree above everything -- that is the retained tree's own fact.
        //
        // The remaining gap is measured, not assumed: `probes/widgets/pointer-touch`
        // dispatches a real engine pointer to the same coordinates and asserts that this
        // pick and the engine's hover agree. If they ever drift, that probe is red.
        public function pickAt(x:Number, y:Number):UiNode
        {
            this.pickCalls = this.pickCalls + 1;
            var hit:UiNode = null;
            if (this.overlayRoot != null) hit = this.pickIn(this.overlayRoot, x, y, true);
            if (hit == null) hit = this.pickLifted(x, y);
            if (hit == null && this.root != null) hit = this.pickIn(this.root, x, y, true);
            return hit;
        }

        // A LIFTED POPUP IS PICKED BY DISPLAY ORDER, NOT TREE ORDER. `applyLift` moves
        // the backing onto the stage container, so it paints above the main tree -- but
        // it is still a layout CHILD of its owner, and `pickIn` walks children from the
        // last one back. A later SIBLING than the owner therefore won the point: a tap on
        // an open dropdown row landed on the spacer behind it whenever one was nested in
        // a viewport (found by probes/widgets/select-scroll). Walking the stage
        // container's own child list is the only order that matches the rasterizer, and
        // it also resolves stacked popups correctly.
        private function pickLifted(x:Number, y:Number):UiNode
        {
            var host:DisplayObjectContainer = this.stageContainer;
            if (host == null) return null;
            var i:int = host.numChildren - 1;
            while (i >= 0)
            {
                var d:DisplayObject = host.getChildAt(i);
                var n:UiNode = this.nodeAt(d);
                if (n != null && n.lifted)
                {
                    var got:UiNode = this.pickIn(n, x, y, false);
                    if (got != null) return got;
                }
                i--;
            }
            return null;
        }

        // `skipLifted` is false only for the subtree of a node `pickLifted` matched:
        // the node ITSELF is lifted, and everything inside it is ordinary content.
        private function pickIn(n:UiNode, x:Number, y:Number, skipLifted:Boolean):UiNode
        {
            if (n == null || n.backing == null) return null;
            if (skipLifted && n.lifted) return null;
            if (!n.backing.visible) return null;
            // `inert()` walks the ancestor chain, so a disabled container has already
            // made this whole subtree unpickable -- returning here keeps the walk O(1)
            // for the common disabled case instead of testing every descendant.
            if (n.inert()) return null;
            var kidsVector:Vector.<UiNode> = n.children;
            if (kidsVector != null)
            {
                var i:int = kidsVector.length - 1;
                while (i >= 0)
                {
                    var got:UiNode = this.pickIn(kidsVector[i], x, y, skipLifted);
                    if (got != null) return got;
                    i--;
                }
            }
            if (n.backing.hitTestPoint(x, y, true)) return n;
            return null;
        }

        // Dispatch one of the four mouse events a touch stands in for, AT THE NODE THE
        // ROUTER CHOSE. `localX/localY` are computed against this node's box so every
        // existing handler (`e.localY` in the menu rows, the slider's drag math) reads
        // exactly what a real mouse would have given it.
        public function dispatchPointerMouse(type:String, n:UiNode, sx:Number, sy:Number):void
        {
            if (n == null || n.backing == null) return;
            if (type == MouseEvent.MOUSE_MOVE) this.syntheticMoves = this.syntheticMoves + 1;
            var lx:Number = sx - n.visualX();
            var ly:Number = sy - n.visualY();
            var ev:MouseEvent = new MouseEvent(type, true, true, lx, ly, null, false, false, false, false, 0);
            this._synthetic = true;
            try
            {
                n.backing.dispatchEvent(ev);
            }
            finally
            {
                this._synthetic = false;
            }
        }

        // Mark a whole subtree's styles stale and ask for a repaint. Styles are NOT
        // rebuilt here: the next reconcile re-resolves each node against the new
        // palette, which is one pass instead of two and keeps the "one writer per bit"
        // rule that `markLayoutDirty` documents. Layout is deliberately NOT marked --
        // a palette swap never changes a number, and forcing a re-solve would repaint
        // the tree through the expensive door for nothing.
        private function markThemeDirty(n:UiNode):void
        {
            n.lastStyleStale = true;
            n.dirty |= Dirty.M_PAINT;
            for (var i:int = 0; i < n.children.length; i++) this.markThemeDirty(n.children[i]);
        }

        // The metrics twin of markThemeDirty. The ONLY difference is the missing half of
        // the sentence above: a geometry swap DOES change numbers, so every node has to
        // be measured again. The root's layout gate is raised by the caller (one bit on
        // each node would be a re-solve per node through the slow door).
        private function markMetricsDirty(n:UiNode):void
        {
            n.lastStyleStale = true;
            n.dirty |= Dirty.M_PAINT;
            for (var i:int = 0; i < n.children.length; i++) this.markMetricsDirty(n.children[i]);
        }

        // ---- frame boundary ---------------------------------------------
        private function onEnterFrame(e:Event):void
        {
            this.enterFrameTicks = this.enterFrameTicks + 1;
            if (!this._running) return;
            // A2: fold a system appearance / reduced-motion change FIRST, so the theme
            // epoch check below sees the palette the OS just asked for in THIS frame.
            if (this._sysDirty) this.syncSystemEnv();
            // A THEME SWITCH IS A FRAME BOUNDARY EVENT, and it runs FIRST: everything
            // below (the author's tick, the reconcile, the paint) must already see the
            // new palette. Two things have to happen, and they are different things:
            //   * a DESCRIBE pass (`invalidate`), because the overlay chrome and every
            //     factory-baked refinement were rebuilt with new pointers -- only a
            //     re-describe hands those pointers to the resolver. `Dirty.THEME` was
            //     declared for years with no consumer; this is its consumer.
            //   * `lastStyleStale` + M_PAINT on every node, because a node whose
            //     refinement pointer did NOT move (the author's own style, or a widget
            //     that paints from `Theme.tokens()` directly) still has to re-resolve
            //     its baseline and repaint.
            if (Theme.themeEpoch() != this._themeEpoch)
            {
                this._themeEpoch = Theme.themeEpoch();
                if (this.root != null) this.markThemeDirty(this.root);
                if (this.overlayRoot != null) this.markThemeDirty(this.overlayRoot);
                this.invalidate(Dirty.THEME);
            }
            // A METRICS SWITCH IS THE SAME EVENT PLUS A SOLVE, and it is checked
            // separately because a palette swap must stay cheap (markThemeDirty's whole
            // justification). Everything the palette path does happens here too -- the
            // describe, because `ThemeMetrics` reaches colours as well as numbers via
            // the same baseline table -- and then the numbers are re-solved.
            if (Theme.metricsEpoch() != this._metricsEpoch)
            {
                this._metricsEpoch = Theme.metricsEpoch();
                if (this.root != null) this.markMetricsDirty(this.root);
                if (this.overlayRoot != null) this.markMetricsDirty(this.overlayRoot);
                this.invalidate(Dirty.THEME);
                if (this.root != null)
                {
                    this.root.dirty |= Dirty.M_MEASURE | Dirty.M_ARRANGE;
                    this.root.markLayoutDirty();
                }
                if (this.overlayRoot != null)
                {
                    this.overlayRoot.dirty |= Dirty.M_MEASURE | Dirty.M_ARRANGE;
                    this.overlayRoot.markLayoutDirty();
                }
            }
            // A LOCALE SWITCH IS THE SECOND FRAME-BOUNDARY EVENT, and it is NOT a
            // theme switch: no style pointer moved, so no node is marked stale and
            // `markThemeDirty` would only cost a pointless re-resolve. What has to
            // happen is:
            //   * a DESCRIBE (`Dirty.VALUE`), because the factories call I18n.t() and
            //     only a re-describe hands the new strings to the nodes. `VALUE` is the
            //     honest bit -- the app-level input these strings are computed from
            //     changed -- and a bit of its own would renumber the pin set the
            //     probes assert on for nothing.
            //   * a LAYOUT re-solve, because `isRTL` is a layout input no style carries
            //     and the layout gate only re-runs when a root has M_MEASURE|M_ARRANGE.
            // The text nodes themselves need no help: a changed payload makes
            // TextWidget.payload raise measure/arrange/paint (UiNode.applyPayload).
            if (I18n.epoch() != this._i18nEpoch)
            {
                this._i18nEpoch = I18n.epoch();
                this.invalidate(Dirty.VALUE);
                if (this.root != null)
                {
                    this.root.dirty |= Dirty.M_MEASURE | Dirty.M_ARRANGE;
                    this.root.markLayoutDirty();
                }
                if (this.overlayRoot != null)
                {
                    this.overlayRoot.dirty |= Dirty.M_MEASURE | Dirty.M_ARRANGE;
                    this.overlayRoot.markLayoutDirty();
                }
            }
            // The author tick runs FIRST, for the same reason the reflow runs in
            // ENTER_FRAME at all: an invalidation raised here must be visible in
            // THIS frame's present. The clock is getTimer() (monotonic ms since
            // start) -- see the comment on View.tick for why not frame count and
            // why not an epoch clock. The SAME value drives the animator, so the
            // clock is read exactly once per frame.
            var now:Number = getTimer();
            // The HUD's clock. ONE call per frame, and it returns true only when a
            // 250ms sampling window closed -- the sole reason the HUD re-describes.
            if (this._fps != null && this._fps.tick(now)) this._fpsDirty = true;
            this.view.tick(now);
            // Advance wall-time tweens and keep their nodes repainting until they
            // land. `advance` returns true while anything is still animating (a
            // tween that just landed counts for one more frame, so its exact final
            // value gets painted). The active list is walked by reference, so this
            // allocates nothing.
            if (Anim.advance(now))
            {
                var tweens:Array = Anim.activeList();
                for (var ti:int = 0; ti < tweens.length; ti++)
                {
                    var tw:Tween = Tween(tweens[ti]);
                    if (tw.active && tw.node != null) this.markPaint(tw.node);
                }
            }
            // A1: advance the snapshot reveal. While it runs it keeps asking for frames
            // (the overlay is display-list, not a retained node, so markPaint alone would
            // not present it).
            if (this._themeTrans != null && this._themeTrans.tick(now)) this._needsPaint = true;
            // A window resize arrives as an Event too, but some backends report a
            // changed drawable size without one, so compare the stage size as a
            // cheap safety net (this is the section 3.3 "window size changed" row).
            if (this.stage != null && this.stage.stageWidth > 0
                && (this.stage.stageWidth != this._solvedW || this.stage.stageHeight != this._solvedH))
            {
                this.invalidate(Dirty.STRUCTURE);
            }
            if (this._pending != 0 || this._needsPaint || this._fpsDirty) this.reflow();
        }

        private function onResize(e:Event):void
        {
            this.invalidate(Dirty.STRUCTURE);
        }

        // ---- the reflow --------------------------------------------------
        public function reflow():void
        {
            var availW:Number = (this.stage != null && this.stage.stageWidth > 0) ? this.stage.stageWidth : 560;
            var availH:Number = (this.stage != null && this.stage.stageHeight > 0) ? this.stage.stageHeight : 460;

            // CONSUME THE PAINT REQUEST AT THE TOP, not at the bottom. A paint pass
            // can RAISE the next one -- SpinnerWidget's spin does exactly that: it
            // derives its angle from the frame clock and ends with `markPaint(n)`.
            // Clearing `_needsPaint` at the END of reflow therefore erased the
            // request that the pass just made, and a spinning spinner repainted
            // ONCE and then froze. It only looked alive because of an unrelated
            // accident: `_solvedW` used to be written only by the main root's solve
            // branch, so the ENTER_FRAME size check saw a mismatch every frame and
            // re-described the view, which repainted as a side effect. Fixing the
            // percentage-root re-solve below removed that accident and exposed it.
            // Swapping the flag here is the honest form: this number is what THIS
            // frame asked for; anything marked during the pass belongs to the next.
            var wantsPaint:Boolean = this._needsPaint;
            this._needsPaint = false;
            if (profile) this.profFrames = this.profFrames + 1;

            // A WINDOW RESIZE MUST RE-SOLVE PERCENTAGE-SIZED ROOTS. `size: [100%,100%]`
            // is resolved against `avail` at SOLVE time, but nothing in the tree
            // changed -- the styles are the same pointers, so the reconciler's
            // pointer test skips resolveStyle and the roots keep the rect they were
            // solved with. The overlay host is exactly that shape: it was measured
            // at the 560x460 fallback (the first frame runs before the window
            // exists) and stayed there while the stage was already 760x560, so every
            // overlay surface was laid out in a 200px-too-narrow box.
            if (availW != this._solvedW || availH != this._solvedH)
            {
                if (this.root != null)
                {
                    this.root.dirty |= Dirty.M_MEASURE | Dirty.M_ARRANGE;
                    this.root.markLayoutDirty();
                }
                if (this.overlayRoot != null)
                {
                    this.overlayRoot.dirty |= Dirty.M_MEASURE | Dirty.M_ARRANGE;
                    this.overlayRoot.markLayoutDirty();
                }
                // The HUD is window-anchored too (`inset` against a 100% host), so
                // a resize has to re-solve it or it keeps the old corner offset.
                if (this.fpsRoot != null)
                {
                    this.fpsRoot.dirty |= Dirty.M_MEASURE | Dirty.M_ARRANGE;
                    this.fpsRoot.markLayoutDirty();
                    this._fpsDirty = true;
                }
            }

            var reconciled:Boolean = false;
            var reconciledOverlay:Boolean = false;
            if (this._pending != 0)
            {
                var tPhase:Number = profile ? getTimer() : 0;
                var desc:Node = this.view.render();
                this.describeCalls = this.describeCalls + 1;
                if (profile) { var dR:Number = getTimer() - tPhase; this.profRenderMs = this.profRenderMs + dR; if (dR > this.profRenderMax) this.profRenderMax = dR; tPhase = getTimer(); }
                if (desc == null)
                {
                    throw new Error('asaot.ui: View.render() returned null (see api-design section 1.1)');
                }
                this.root = this.reconciler.reconcile(this.root, desc, null);
                if (profile) { this.profReconcileMs = this.profReconcileMs + (getTimer() - tPhase); }
                if (this.root.backing != null && this.root.backing.parent == null && this.stageContainer != null)
                {
                    this.stageContainer.addChild(this.root.backing);
                }

                // The overlay tree (see View.renderOverlay). Reconciled in the
                // same describe phase, but SOLVED after the main tree so an
                // anchored overlay reads this frame's final anchor rect.
                var odesc:Node = this.view.renderOverlay();
                if (odesc != null)
                {
                    this.overlayRoot = this.reconciler.reconcile(this.overlayRoot, odesc, null);
                    if (this.overlayRoot.backing != null && this.overlayRoot.backing.parent == null
                        && this.stageContainer != null)
                    {
                        this.stageContainer.addChild(this.overlayRoot.backing);
                    }
                    reconciledOverlay = true;
                }
                else if (this.overlayRoot != null)
                {
                    this.reconciler.destroyRoot(this.overlayRoot);
                    this.overlayRoot = null;
                    reconciledOverlay = true;
                }
                reconciled = true;
            }

            // Keep the overlay on top of the display list. It is normally added
            // after the main root and therefore already on top; this only has to
            // repair the one case where the main root was re-attached later.
            if (reconciledOverlay && this.overlayRoot != null && this.overlayRoot.backing != null
                && this.overlayRoot.backing.parent != null && this.stageContainer != null)
            {
                var top:int = this.stageContainer.numChildren - 1;
                if (top >= 0 && this.stageContainer.getChildIndex(this.overlayRoot.backing) != top)
                {
                    this.stageContainer.setChildIndex(this.overlayRoot.backing, top);
                }
            }
            // ... and the HUD above the overlay, for the same reason and every
            // frame: it is chrome and content must never paint over it.
            this.raiseFps();

            // SAFE AREA FOLD (MOBILE.md E2). Runs BEFORE the layout gate, because
            // folding an inset changes padding -- i.e. it is a layout input -- and
            // AFTER both reconciles, because its input is two-sided: a new node with
            // a `safeArea:` opt, or an Env notification that moved the numbers.
            // `_safeDirty` is the second case; it is latched by envChanged rather
            // than acted on there, so the engine is only written at a frame boundary.
            if (reconciled || this._safeDirty) this.applySafeArea();

            var layoutRan:Boolean = false;
            if (this.root != null && (this.root.dirty & (Dirty.M_MEASURE | Dirty.M_ARRANGE)) != 0)
            {
                this.solveRoot(this.root, availW, availH);
                layoutRan = true;
            }
            // MAIN FIRST, OVERLAY SECOND. An anchored overlay (popover / menu)
            // reads its anchor's solved rect during its own measure pass, so the
            // anchor has to be final by then -- that ordering is the whole reason
            // this is a second `solveRoot` call and not one merged tree.
            if (this.overlayRoot != null
                && (this.overlayRoot.dirty & (Dirty.M_MEASURE | Dirty.M_ARRANGE)) != 0)
            {
                this.solveRoot(this.overlayRoot, availW, availH);
                layoutRan = true;
            }

            if (layoutRan)
            {
                // A full sweep, and that is a MEASURED decision, not inertia:
                // replacing this with paintDirty cost probes/widgets/stick its
                // sticky bands (a widget whose paint publishes state the next
                // scroll step reads), while removing painting altogether moved
                // the layout phase by 0ms (temp/dissect2.cjs). Painting is not
                // where the frame time is; measurePass is. Do not "optimise"
                // this line again without re-running both.
                this.paintPasses = this.paintPasses + 1;
                var tPaint:Number = profile ? getTimer() : 0;
                if (this.root != null) paintAll(this.root);
                if (this.overlayRoot != null) paintAll(this.overlayRoot);
                if (profile) this.profPaintMs = this.profPaintMs + (getTimer() - tPaint);
            }
            else if (wantsPaint || reconciled)            {
                // A reconciled frame MUST get a paint sweep even when nothing
                // reflowed. An author change that only affects decoration (a
                // background, a border colour) arrives as a re-describe plus
                // node-level M_PAINT bits and *no* measure/arrange dirty anywhere
                // -- `style/Style.diffFlags` classifies it as paint-only, exactly
                // like a widget payload that returns false. Without this branch
                // the paint pass was skipped entirely, the M_PAINT bits were
                // never consumed, and the change silently never reached the
                // screen until some unrelated reflow happened to repaint it.
                // (The animation path hid this: `Anim` calls `markPaint` every
                // frame of a tween, so an animating app repainted continuously.)
                // `paintDirty` paints only nodes whose M_PAINT bit is set, so the
                // extra work is one O(n) walk plus O(changed) painting.
                this.paintPasses = this.paintPasses + 1;
                var tPaint2:Number = profile ? getTimer() : 0;
                if (this.root != null) paintDirty(this.root);
                if (this.overlayRoot != null) paintDirty(this.overlayRoot);
                if (profile) this.profPaintMs = this.profPaintMs + (getTimer() - tPaint2);
            }

            // THE FLOATING LAYER GETS THE LAST WORD ON ITS OWN PLACEMENT. Two inputs it
            // reads are only final HERE, after the main tree has been arranged and
            // painted:
            //   * the SLIDE a pane publishes (written in paint), which is what makes an
            //     anchored panel follow the trigger the reader is looking at;
            //   * the rect of an ANCHOR THAT IS ITSELF AN OVERLAY (a submenu hangs off a
            //     row of its parent menu). On the frame a nested surface is created its
            //     parent panel has not been arranged yet, so that first measure reads the
            //     previous frame's row -- and because a scroll raises no layout dirty bit,
            //     nothing ever solved it again: the submenu kept its first-frame position
            //     forever (probes/widgets/popover-scroll phase 5).
            // The cost is one more solve+paint of a tree that is a panel and its children,
            // and only on a frame where the overlay changed or a pane actually moved.
            // viewport publishes is written in PAINT, so at the moment the overlay tree
            // was solved above it still read the PREVIOUS frame's shift -- and, because
            // scrolling raises no layout dirty bit, it was never solved again at all:
            // an anchored popover/menu stayed at the height the anchor had BEFORE the

            if (this.overlayRoot != null
                && (reconciledOverlay || this.scrollEpoch != this._overlayEpoch))
            {
                this.overlayRoot.dirty |= Dirty.M_MEASURE | Dirty.M_ARRANGE;
                this.overlayRoot.markLayoutDirty();
                this.solveRoot(this.overlayRoot, availW, availH);
                this.paintPasses = this.paintPasses + 1;
                paintAll(this.overlayRoot);
            }

            // The HUD's own describe/solve/paint, on its own 4Hz clock. Runs AFTER
            // both author trees so it is described against a final window size.
            if (this._fps != null && this._fpsDirty) this.reflowFps(availW, availH);

            this._pending = 0;
            // The overlay has now been solved at THIS scroll state (either by the
            // normal path or by the re-solve above).
            this._overlayEpoch = this.scrollEpoch;
            // The lifted popups are the one thing whose stage position depends on an
            // ANCESTOR's scroll, so they are re-seated after the paint pass, when this
            // frame's scrollRect values are final (see liftedList).
            this.reseatLifted();
            // The pointer shape is re-derived at the END of the pass, so a style
            // change under a stationary pointer still reaches the window (the
            // hover chain is unchanged, so no callback would otherwise fire).
            this.applyCursor();

        }

        // One root: intrinsic measure, engine solve, arrange. Shared by the main
        // tree and the overlay tree so the two can never drift apart in how they
        // are driven.
        private function solveRoot(r:UiNode, availW:Number, availH:Number):void
        {
            var tPhase:Number = profile ? getTimer() : 0;
            this.measurePasses = this.measurePasses + 1;
            measurePass(r);
            if (profile) { var dM:Number = getTimer() - tPhase; this.profMeasureMs = this.profMeasureMs + dM; if (dM > this.profMeasureMax) this.profMeasureMax = dM; tPhase = getTimer(); }
            this.layoutSolves = this.layoutSolves + 1;
            // THE DIRECTION IS THE LOCALE'S, not a constant: `isRTL()` mirrors every
            // row/reverse and swaps START/END padding, and the engine has resolved it
            // per solve since the layout port (seam/asaot/ui/as3/As3LayoutEngine.as
            // resolveDirection). It is read HERE, per solve, so a locale switch is
            // picked up by the frame that re-solves -- never passed in by a caller that
            // could disagree with the text the nodes were described with.
            this.engine.calculate(r.engineNode, availW, availH,
                I18n.isRTL() ? LayoutConstants.DIR_RTL : LayoutConstants.DIR_LTR);
            if (profile) { this.profSolveMs = this.profSolveMs + (getTimer() - tPhase); tPhase = getTimer(); }
            this.arrangePasses = this.arrangePasses + 1;
            arrangePass(r, 0, 0);
            if (profile) this.profArrangeMs = this.profArrangeMs + (getTimer() - tPhase);
            this._solvedW = availW;
            this._solvedH = availH;
        }

        private function measurePass(n:UiNode):void
        {
            n.measureSelf();
            n.dirty = n.dirty & ~Dirty.M_MEASURE;
            for (var i:int = 0; i < n.children.length; i++) measurePass(n.children[i]);
        }

        private function arrangePass(n:UiNode, px:Number, py:Number):void
        {
            n.arrangeSelf(px, py);
            n.dirty = n.dirty & ~Dirty.M_ARRANGE;
            for (var i:int = 0; i < n.children.length; i++)
            {
                arrangePass(n.children[i], n.absX, n.absY);
            }
        }

        private function paintAll(n:UiNode):void
        {
            // CONSUME THE BIT BEFORE PAINTING. A paint pass may raise its OWN next
            // frame (SpinnerWidget's spin ends with `markPaint`); clearing the bit
            // afterwards erased that request and the spinner repainted once. Same
            // rule as `wantsPaint` at the top of reflow: what this pass asked for is
            // being served now, what the pass raises belongs to the next one.
            n.dirty = n.dirty & ~Dirty.M_PAINT;
            n.paintSelf();
            for (var i:int = 0; i < n.children.length; i++) paintAll(n.children[i]);
        }

        private function paintDirty(n:UiNode):void
        {
            if ((n.dirty & Dirty.M_PAINT) != 0)
            {
                n.dirty = n.dirty & ~Dirty.M_PAINT;
                n.paintSelf();
            }
            for (var i:int = 0; i < n.children.length; i++) paintDirty(n.children[i]);
        }

        // ---- focus --------------------------------------------------------
        // Focus is ONE library pointer plus a per-node int (`state.focused`).
        // Moving it repaints two nodes and re-solves nothing: a ring is decoration,
        // exactly like hover (design doc 3.3).
        public function focusedNode():UiNode
        {
            return this._focus;
        }

        // Programmatic focus. `null` clears it. An inert or invisible node is
        // refused rather than silently half-focused.
        public function focusNode(n:UiNode):void
        {
            if (n != null && (n.inert() || !n.visible || n.app != this)) return;
            if (n == this._focus)
            {
                this.applyStageFocus();
                return;
            }
            if (this._focus != null) this._focus.setFocused(0);
            this._focus = n;
            if (n != null) n.setFocused(1);
            this.applyStageFocus();
        }

        // Called by a node that became inert while focused.
        public function dropFocus(n:UiNode):void
        {
            if (this._focus == n) this.focusNode(null);
        }

        // Focus the first tab stop inside `root` (document / tabIndex order). Returns
        // false when the subtree has no stop. This is the opt-in modal auto-focus:
        // moving focus INSIDE the floating layer is also what engages the existing
        // Tab trap (focusNext), so a dialog that calls this on open gets both
        // auto-focus and trapping from the one ring rule.
        public function focusFirstWithin(root:UiNode):Boolean
        {
            var ring:Vector.<UiNode> = new Vector.<UiNode>();
            collectFocus(root, ring);
            ring = this.orderRing(ring);
            if (ring.length == 0) return false;
            this.focusNode(ring[0]);
            return true;
        }

        // Put the runtime's `stage.focus` where the focused node wants it. Only an
        // editable kind claims it (WidgetFocus); everything else clears it, which
        // is what makes clicking a button blur a text field -- the AIR-measured
        // behaviour for a non-TextField target.
        private function applyStageFocus():void
        {
            if (this.stage == null) return;
            var want:DisplayObject = this._focus == null ? null : this._focus.focusTarget();
            if (want == this.stage.focus) return;
            if (want is TextField) this.stage.focus = InteractiveObject(want);
            else if (this.stage.focus != null) this.stage.focus = null;
        }

        // ---- the tab ring -------------------------------------------------
        // Pre-order over the RETAINED tree, main tree first and the floating layer
        // second (it is drawn on top, so it comes last in reading order too). A node
        // is a stop iff it is tabEnabled, visible, and nothing above it is disabled.
        //
        // TRAP: once focus is INSIDE the floating layer, Tab stays there. That is
        // the one rule that gives a modal dialog a focus trap without UiApp having
        // to know what a dialog is -- and it cannot trap the page behind a MENU,
        // because opening a menu never moves the focus into it.
        private function focusNext(dir:int):void
        {
            var ring:Vector.<UiNode> = new Vector.<UiNode>();
            if (this._focus != null && inTree(this.overlayRoot, this._focus))
            {
                collectFocus(this.overlayRoot, ring);
            }
            else
            {
                collectFocus(this.root, ring);
                collectFocus(this.overlayRoot, ring);
            }
            ring = this.orderRing(ring);
            var m:int = ring.length;
            if (m == 0) return;
            var at:int = -1;
            for (var i:int = 0; i < m; i++) { if (ring[i] == this._focus) { at = i; break; } }
            var next:int;
            if (at >= 0) next = (at + dir + m) % m;
            else next = dir > 0 ? 0 : m - 1;
            this.tabMoves = this.tabMoves + 1;
            this.focusNode(ring[next]);
        }

        // `tabIndex` ORDERS THE RING, HTML-style: every explicit index first (ascending,
        // ties in document order), then everything that left it at -1, in document
        // order. The field had no consumer at all until now, so the ring was purely
        // document order and an author could not put a "Skip to content" button first.
        //
        // NO SORT AND NO VISITED-SET: the output vector IS the visited set, so this
        // needs one reusable buffer (a Tab press allocates nothing) and picks the
        // smallest index not yet emitted. n is the number of focus stops -- tens, not
        // thousands -- so the quadratic scan is invisible.
        private function orderRing(ring:Vector.<UiNode>):Vector.<UiNode>
        {
            var n:int = ring.length;
            var any:Boolean = false;
            for (var i0:int = 0; i0 < n; i0++) { if (ring[i0].tabIndex >= 0) { any = true; break; } }
            if (!any) return ring;

            var out:Vector.<UiNode> = this.ringScratch;
            out.length = 0;
            var guard:int = 0;
            while (guard <= n)
            {
                guard++;
                var bestV:int = -1;
                var found:Boolean = false;
                for (var j:int = 0; j < n; j++)
                {
                    var ti:int = ring[j].tabIndex;
                    if (ti < 0) continue;
                    if (emitted(out, ti)) continue;
                    if (!found || ti < bestV) { found = true; bestV = ti; }
                }
                if (!found) break;
                // Every node sharing that index, in DOCUMENT order -- which is what makes
                // the ties stable without carrying their positions around.
                for (var k0:int = 0; k0 < n; k0++)
                {
                    if (ring[k0].tabIndex == bestV) out.push(ring[k0]);
                }
            }
            for (var m0:int = 0; m0 < n; m0++)
            {
                if (ring[m0].tabIndex < 0) out.push(ring[m0]);
            }
            return out;
        }

        private static function emitted(out:Vector.<UiNode>, index:int):Boolean
        {
            for (var i:int = 0; i < out.length; i++)
            {
                if (out[i].tabIndex == index) return true;
            }
            return false;
        }

        private function collectFocus(n:UiNode, out:Vector.<UiNode>):void
        {
            if (n == null) return;
            // A hidden subtree has no stops. `visible` is the Element flag, which is
            // what a closed dialog sets -- the runtime's own ring walk does not check
            // it, and would happily put the caret inside a closed dialog.
            if (!n.visible) return;
            if (n.tabEnabled && !n.inert()) out.push(n);
            for (var i:int = 0; i < n.children.length; i++) collectFocus(n.children[i], out);
        }

        private function inTree(root:UiNode, n:UiNode):Boolean
        {
            var p:UiNode = n;
            while (p != null)
            {
                if (p == root) return root != null;
                p = p.parent;
            }
            return false;
        }

        // The retained node that owns this display object (or one of its internal
        // objects, e.g. an input field). Identity walk, no map, no hashing.
        private function findNodeFor(o:DisplayObject):UiNode
        {
            var hit:UiNode = findIn(this.overlayRoot, o);
            if (hit != null) return hit;
            return findIn(this.root, o);
        }

        private function findIn(n:UiNode, o:DisplayObject):UiNode
        {
            if (n == null) return null;
            if (n.backing == o || n.tf == o) return n;
            for (var i:int = 0; i < n.children.length; i++)
            {
                var hit:UiNode = findIn(n.children[i], o);
                if (hit != null) return hit;
            }
            return null;
        }

        private function onStageFocusIn(e:FocusEvent):void
        {
            var n:UiNode = findNodeFor(e.target as DisplayObject);
            if (n == null || n == this._focus) return;
            // Do NOT call focusNode(): the runtime already moved stage.focus, and
            // re-assigning it here would re-enter as_set_focus.
            if (this._focus != null) this._focus.setFocused(0);
            this._focus = n;
            n.setFocused(1);
        }

        private function onStageFocusOut(e:FocusEvent):void
        {
            var n:UiNode = findNodeFor(e.target as DisplayObject);
            if (n == null || n != this._focus) return;
            // A focus move within the library is already handled by focusNode (it
            // sets the new node after clearing the old). This branch is the runtime
            // blurring us -- focus became null -- so the pointer must go too.
            var rel:UiNode = e.relatedObject == null ? null : findNodeFor(e.relatedObject as DisplayObject);
            if (rel == null)
            {
                n.setFocused(0);
                this._focus = null;
            }
        }

        // ---- keys ---------------------------------------------------------
        private function onKeyDown(e:KeyboardEvent):void
        {
            this.keyEvents = this.keyEvents + 1;
            var kc:int = e.keyCode;

            // KEYMAP FIRST -- ahead of Tab. A binding the author installed is the
            // MOST specific statement about what a key means in their app, so it
            // wins over every built-in, including Tab (a user may legitimately want
            // Tab to do something else in an editor). An UNBOUND key falls through
            // untouched, which is what keeps plain typing inside a text field.
            var ctx:Array = this.contextsOf(this._focus);
            var hit:Object = ActionRegistry.lookup(kc, e.ctrlKey, e.altKey, e.shiftKey,
                                                   e.commandKey, ctx);
            if (hit != null)
            {
                e.preventDefault();
                ActionRegistry.dispatch(String(hit.id), hit.payload as Object);
                return;
            }

            // TAB. The runtime ALSO moves focus on Tab (as_focus_tab over the display
            // list) after the event is dispatched, unless the event was cancelled --
            // so preventing the default is not optional here, it is the difference
            // between one ring and two.
            if (kc == 9)
            {
                this.focusNext(e.shiftKey ? -1 : 1);
                e.preventDefault();
                return;
            }

            var f:UiNode = this._focus;
            if (f == null) return;
            // A kind that knows the key consumes it first (menu arrows, dialog Esc,
            // input Enter). `is` on an optional interface -- see WidgetKeys.
            if (f.widget is WidgetKeys)
            {
                if (WidgetKeys(f.widget).onKey(f, kc, e.shiftKey))
                {
                    e.preventDefault();
                    return;
                }
            }
            // Default activation: Enter / Space press the focused control. Skipped
            // when the focus target is an editable field -- there, Enter is the
            // field's commit and Space is a character, and swallowing either would
            // break typing.
            if (kc == 13 || kc == 32)
            {
                if (f.focusTarget() is TextField) return;
                e.preventDefault();
                // `Control.action` -- declared since the first commit, dispatched now.
                // A control that names an action is activated by that action; a
                // control without one keeps the plain click handler.
                if (f.action != null)
                {
                    ActionRegistry.dispatch(f.action, null);
                    return;
                }
                f.handleClick();
            }
        }

        // The key contexts of the focused node, INNERMOST FIRST (design doc 6.2).
        // Built into a reused array: this runs on every key repeat.
        private function contextsOf(n:UiNode):Array
        {
            var out:Array = this.ctxScratch;
            out.length = 0;
            var p:UiNode = n;
            while (p != null)
            {
                if (p.keyContext != null && p.keyContext != "") out.push(p.keyContext);
                p = p.parent;
            }
            return out;
        }

        // ---- introspection for tests / a11y ----------------------------
        public function getRoot():UiNode
        {
            return this.root;
        }

        public function findByKey(k:Object):UiNode
        {
            var hit:UiNode = findScoped(this.root, k);
            if (hit != null) return hit;
            // The overlay tree is a second root; a key is unique across BOTH trees
            // (the main tree wins a collision, which is also what a test author
            // expects: content over chrome).
            hit = findScoped(this.overlayRoot, k);
            if (hit != null) return hit;
            // ... and the HUD tree is the third, searched LAST for the same reading:
            // an app key never loses to a library key.
            return findScoped(this.fpsRoot, k);
        }

        private function findScoped(n:UiNode, k:Object):UiNode
        {
            if (n == null) return null;
            if (n.key != null && String(n.key) == String(k)) return n;
            for (var i:int = 0; i < n.children.length; i++)
            {
                var hit:UiNode = findScoped(n.children[i], k);
                if (hit != null) return hit;
            }
            return null;
        }

        public function isRunning():Boolean
        {
            return this._running;
        }
    }
}