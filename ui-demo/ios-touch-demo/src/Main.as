package iostouch {
  import asaot.ui.*;
  import asaot.ui.style.*;
  import flash.display.Screen;
  import flash.display.Sprite;
  import flash.display.Stage;
  import flash.display.StageAlign;
  import flash.display.StageScaleMode;
  import flash.geom.Rectangle;
  import flash.events.Event;
  import flash.events.TouchEvent;
  import flash.system.Capabilities;
  import flash.ui.Multitouch;
  import flash.ui.MultitouchInputMode;
  import flash.utils.setTimeout;

  // ui-demo/ios-touch-demo -- the phone test app (asaotui).
  //
  // WHY THIS EXISTS AND NOT "the gallery on a phone"
  // ------------------------------------------------
  // air-gallery is a 1000x700 desktop documentation site: 53 pages, 41 kinds, 121
  // hover branches, a macOS archive manifest. Putting it on a phone would test the
  // WRONG thing -- a desktop layout squeezed into a portrait screen -- and its build
  // manifest names the macOS Skia/SDL archives, which the iOS arm deliberately
  // refuses (applyIosBaseArm drops non-iOS link sets and says so).
  //
  // This app tests what a phone actually needs, end to end:
  //   * the compiler's REAL touch path (SDL_FINGER* -> TouchEvent -> the kit's
  //     PointerRouter), which is what closes G5 -- the kit's touch probes so far
  //     synthesize TouchEvents in AS3 and say so in their own headers;
  //   * the mobile shell facts (MobileEnv: no hover, touch declared, and the REAL
  //     safe-area insets + scale measured from Screen);
  //   * the phone skeleton (appBar + navStack + tabBar) and a finger-draggable
  //     scrollView with momentum and rubber overscroll.
  //   * a WIDGET SHOWCASE sized for a phone: a Controls page (checkbox, radio group,
  //     slider, progress, spinner, badges, avatars, chips, tabs, accordion, text
  //     field, number input) and a Contacts page (a list with avatars and badges).
  //     The tour drives three Controls widgets (checkbox, radio, slider) and one
  //     Contacts row; the rest are SHOWN, not driven -- see README.
  //
  // IT RUNS A SELF-TEST TOUR, THEN STAYS INTERACTIVE. An iOS app does not exit when
  // the program is done, so the frame loop lives as long as the window does; the
  // tour's verdict goes to the console (captured with `simctl launch --console-pty`
  // / `devicectl --console`) AND onto the screen, because the window arm has no text
  // view -- see run-ios.cjs for how each host is captured.
  //
  // COORDINATES: `Stage.dispatchTouch` takes WINDOW pixels, not stage points. The
  // measured ratio on the simulator is stage/Window = 300/402 = 0.746, so the tour
  // does not hardcode a scale: it injects one probe touch, reads back the stageX the
  // engine derived, and divides by what it sent. That is also a check of the
  // window->stage conversion itself.
  public class Main extends Sprite {
    private var app:UiApp;
    private var view:TouchView;
    private var env:MobileEnv;
    private var screen:Screen;

    private var checks:int = 0;
    private var failures:String = "";

    // The model. Counters, not state: every assertion is about how many times the
    // library called back, which is what a touch that "half works" gets wrong. The
    // showcase pages add the values their widgets are controlled by, so a re-render
    // after a callback shows the widget's new state instead of snapping it back.
    private var st:Object = { clicks: 0, toggles: 0, tab: 0, phase: "boot", verdict: "",
      cbA: false, cbB: true, plan: "m", vol: 0.4, prog: 0.45, seg: 0, acc: 0, qty: 1,
      row: 0 };

    // stage-per-window, measured by the probe touch. 1 until measured; the tour
    // asserts it was measured rather than assuming it.
    private var scale:Number = 1;
    private var scaleMeasured:Boolean = false;
    private var probeStageX:Number = 0;
    private var probeSeen:Boolean = false;

    private var rows:Array = [];
    private var people:Array = [];

    // The drag series' geometry, carried across the per-frame phases above.
    private var dragX:Number = 0;
    private var dragY:Number = 0;
    private var dragBeforeY:Number = 0;

    public function Main() {
      if (stage) start(); else addEventListener(Event.ADDED_TO_STAGE, onAdded);
    }

    private function onAdded(e:Event):void {
      removeEventListener(Event.ADDED_TO_STAGE, onAdded);
      start();
    }

    private function start():void {
      // TOUCH_POINT is what makes this backend dispatch TouchEvent at all: AIR's
      // documented default is "gesture", and no gesture recognition is implemented,
      // so the default dispatches NOTHING. A phone app that forgets this line is
      // silently touch-dead.
      Multitouch.inputMode = MultitouchInputMode.TOUCH_POINT;

      // NO_SCALE is a deliberate choice, not a default: this demo exists to measure
      // REAL phone geometry, so the stage's coordinate space must BE the screen. The
      // default scaleMode is showAll, which keeps the descriptor's 402x874 as the
      // coordinate space and scales the content up to the window (measured on an
      // iPhone 17 Pro Max: 1.094x, which is exactly the geometry this demo would then
      // fail to test -- and with a screen-sized layout it clipped the right edge).
      // With NO_SCALE the stage answers the screen (compiler G57) and every point in
      // this app is a real device point; phaseScaleCheck asserts exactly that.
      stage.scaleMode = StageScaleMode.NO_SCALE;
      stage.align = StageAlign.TOP_LEFT;

      var i:int = 0;
      while (i < 30) { rows.push("Row " + (i + 1)); i = i + 1; }

      people = [
        { name: "Ada Lovelace", role: "Analytical Engine", tag: "12" },
        { name: "Grace Hopper", role: "Compilers", tag: "7" },
        { name: "Alan Turing", role: "Machines", tag: "3" },
        { name: "Katherine Johnson", role: "Orbits", tag: "9" },
        { name: "Margaret Hamilton", role: "Flight software", tag: "5" },
        { name: "Barbara Liskov", role: "Substitution", tag: "2" },
        { name: "Donald Knuth", role: "The Art", tag: "8" },
        { name: "Radia Perlman", role: "Spanning tree", tag: "4" }
      ];

      view = new TouchView(this);
      app = new UiApp(view);
      // A phone shell declares its facts, and the insets are MEASURED rather than
      // guessed: the compiler bridges `Screen.safeArea` (UIKit `safeAreaInsets`) and
      // `Screen.contentsScaleFactor` (`UIScreen.scale`) on iOS, so the honest zeros
      // this used to pass are no longer the truth on a notched device. The insets
      // are folded against `bounds` -- the stage's own box, the space the layout
      // pads inside; on iOS `visibleBounds` equals `bounds`.
      screen = Screen.mainScreen;
      var ins:Array = insetsOf(screen);
      env = new MobileEnv(screen.contentsScaleFactor, ins[0], ins[1], ins[2], ins[3]);
      app.bindEnv(env);
      app.mount(stage);
      app.attachRoot();

      // The engine's own touch events are what the tour reads to measure the scale.
      stage.addEventListener(TouchEvent.TOUCH_BEGIN, onProbeTouch);
      // The layout is derived from the stage's size, so a stage that changes under a
      // running app (a rotation) has to re-lay out. The tour asserts stage == screen,
      // which is what the compiler guarantees on iOS (G57).
      stage.addEventListener(Event.RESIZE, onStageResize);

      setTimeout(phaseScale, 900);
    }

    private function onStageResize(e:Event):void {
      view.invalidate(Dirty.ALL);
    }

    private function report():void {
      trace("iostouch: stage " + stage.stageWidth + "x" + stage.stageHeight);
      trace("iostouch: caps maxTouchPoints=" + Multitouch.maxTouchPoints
            + " supportsTouchEvents=" + Multitouch.supportsTouchEvents
            + " supportsGestureEvents=" + Multitouch.supportsGestureEvents
            + " supportedGestures=" + Multitouch.supportedGestures
            + " touchscreenType=" + Capabilities.touchscreenType
            + " inputMode=" + Multitouch.inputMode);
      trace("iostouch: screen bounds=" + screen.bounds.x + "," + screen.bounds.y + ","
            + screen.bounds.width + "," + screen.bounds.height
            + " safeArea=" + screen.safeArea.x + "," + screen.safeArea.y + ","
            + screen.safeArea.width + "," + screen.safeArea.height
            + " contentsScaleFactor=" + screen.contentsScaleFactor);
      trace("iostouch: env hasTouch=" + env.hasTouch + " hasHover=" + env.hasHover
            + " pixelRatio=" + env.pixelRatio
            + " safeArea=" + env.safeArea.top + "/" + env.safeArea.right
            + "/" + env.safeArea.bottom + "/" + env.safeArea.left
            + " appHasHover=" + app.hasHover());
    }

    // The screen's own box -> [top, right, bottom, left] insets of the safe area.
    // The base is `bounds`, stated once here: `visibleBounds` is ALREADY inset on a
    // notched desktop display, and folding both would double-count the notch.
    private function insetsOf(ms:Screen):Array {
      var b:Rectangle = ms.bounds;
      var s:Rectangle = ms.safeArea;
      return [s.y - b.y, (b.x + b.width) - (s.x + s.width),
              (b.y + b.height) - (s.y + s.height), s.x - b.x];
    }

    // TouchView folds these into its fixed middle-column height: `safeArea: "top"`
    // / `"bottom"` become PADDING on the bars, so a real inset makes the bars
    // taller and leaves less room between them.
    public function get safeTop():Number { return env == null ? 0 : env.safeArea.top; }
    public function get safeBottom():Number { return env == null ? 0 : env.safeArea.bottom; }

    // The size the phone skeleton is laid out for. On iOS the stage IS the screen
    // (compiler G57), so this reads the SCREEN: the stage's own numbers are only
    // meaningful once the window exists, while the screen's are right from the first
    // render -- and the tour asserts the two agree, so a stage that stops following
    // the screen fails loudly instead of quietly leaving black bars.
    public function get stageW():Number { return screen == null ? 402 : screen.bounds.width; }
    public function get stageH():Number { return screen == null ? 874 : screen.bounds.height; }

    // ---- phase 1: measure stage-per-window from a real injected touch --------
    private function phaseScale():void {
      mark("scale");
      // Reported HERE, not from start(): `stage.stageWidth` only means something once
      // the window exists, and with G57 it is the screen's size rather than the
      // descriptor's -- so this line is the evidence for both.
      report();
      probeSeen = false;
      // WINDOW pixels. Whatever stage point this lands on is the engine's own
      // conversion, so the ratio is measured rather than assumed.
      stage.dispatchTouch(90, 200, 200, 0.5, "touchBegin");
      stage.dispatchTouch(90, 200, 200, 0.0, "touchEnd");
      setTimeout(phaseScaleCheck, 250);
    }

    private function onProbeTouch(e:TouchEvent):void {
      // DIAGNOSTIC (kept): every touchBegin the engine dispatched, with the stage
      // point it carries. A wrong pick with the RIGHT stage point is the engine's
      // hit test; a wrong stage point is the window->stage conversion.
      trace("iostouch: touchBegin id=" + e.touchPointID + " stageX=" + e.stageX
            + " stageY=" + e.stageY + " localX=" + e.localX + " localY=" + e.localY);
      if (probeSeen) return;
      probeSeen = true;
      probeStageX = e.stageX;
    }

    private function phaseScaleCheck():void {
      expect(probeSeen, "the injected touch produced no TouchEvent (inputMode=" + Multitouch.inputMode + ")");
      // G57: on iOS AIR's stage IS the screen. A stage still sized from the
      // descriptor leaves the right/bottom of a bigger phone black (measured on an
      // iPhone 17 Pro Max: 402x874 stage on a 440x956 screen).
      expect(stage.stageWidth == screen.bounds.width && stage.stageHeight == screen.bounds.height,
          "the stage (" + stage.stageWidth + "x" + stage.stageHeight + ") is not the screen ("
          + screen.bounds.width + "x" + screen.bounds.height + ")");
      if (probeSeen) {
        scale = probeStageX / 200;
        scaleMeasured = true;
        trace("iostouch: scale stage/window = " + scale + " (stageX " + probeStageX + " from window 200)");
        expect(scale > 0.05 && scale < 4, "the measured scale is implausible (" + scale + ")");
      }
      setTimeout(phaseTap, 250);
    }

    // ---- phase 2: a tap on a button is a press + a click ---------------------
    private function phaseTap():void {
      mark("tap");
      var before:int = st.clicks;
      var p:UiNode = app.findByKey("btn");
      expect(p != null, "the button node is missing");
      if (p != null) {
        var c:Array = centerOf(p);
        // DIAGNOSTIC (kept: it is how the high-resolution coordinate question was
        // settled). The aim point, the button's own rect and the appBar's rect, so a
        // pick that lands on the wrong node can be attributed to the LAYOUT (rects
        // moved) or to the ENGINE's hit test (rects identical, pick differs).
        var bar:UiNode = app.findByKey("bar");
        trace("iostouch: aim btn rect=" + p.absX + "," + p.absY + "," + p.absW + "," + p.absH
              + " center=" + c[0] + "," + c[1] + " scale=" + scale
              + " bar rect=" + (bar == null ? "<none>" : (bar.absX + "," + bar.absY + "," + bar.absW + "," + bar.absH)));
        touchAt(1, c[0], c[1], "touchBegin");
        touchAt(1, c[0], c[1], "touchEnd");
      }
      setTimeout(function ():void {
        trace("iostouch: tap -> clicks=" + st.clicks
              + " router press=" + app.router.pressCounts
              + " taps=" + app.router.taps
              + " lastTap=" + nameOf(app.router.lastTapNode));
        expect(st.clicks == before + 1, "the tap did not click the button (" + st.clicks + ")");
        setTimeout(phaseToggle, 250);
      }, 300);
    }

    // ---- phase 3: a tap on a switch changes it -------------------------------
    //
    // The tap goes to the TRACK, not to the node's centre. A hit test asks what was
    // DRAWN (the runtime's as_pick_hit), and SwitchWidget paints a 36x20 pill at the
    // RIGHT end of its box with the label on the left -- so the centre of a wide
    // switch is empty space that picks as the page behind it. A finger taps the
    // pill; so does this.
    private function phaseToggle():void {
      mark("toggle");
      var before:int = st.toggles;
      var p:UiNode = app.findByKey("sw");
      expect(p != null, "the switch node is missing");
      if (p != null) {
        var c:Array = switchTrackCenter(p);
        touchAt(2, c[0], c[1], "touchBegin");
        touchAt(2, c[0], c[1], "touchEnd");
      }
      setTimeout(function ():void {
        expect(st.toggles == before + 1, "the tap did not flip the switch (" + st.toggles + ")");
        setTimeout(phaseDrag, 250);
      }, 300);
    }

    // ---- phase 4: a finger DRAGS the scroller --------------------------------
    //
    // Inside a scroller the press WAITS (the list might be scrolling), so this is
    // also the router's delayed-press path. The assertion is on the CONTENT's
    // position, not on an internal offset field: a scroller whose content does not
    // move is broken whatever its offset says.
    //
    // THE SERIES IS SPREAD OVER FRAMES, one event per timer, exactly as
    // probes/widgets/touch-scroll does it. A begin/move/move/end burst inside ONE
    // frame is not a drag: the scroller delay has not elapsed, and the widget
    // measures its own velocity from the interval between finger positions, so a
    // zero-interval series has no velocity to coast on. (Measured: the burst left
    // the content exactly where it was.)
    private function phaseDrag():void {
      mark("drag");
      var sv:UiNode = app.findByKey("sv");
      var row0:UiNode = app.findByKey("row0");
      expect(sv != null, "the scroll view is missing");
      expect(row0 != null, "the first row is missing");
      if (sv == null || row0 == null) { setTimeout(phaseTab, 250); return; }
      // The assertion is on the viewport's OFFSET, not on a child's absY: a
      // scrollView scrolls by moving its backing's scrollRect, so the layout of the
      // rows does not change at all -- absY is the wrong instrument (measured: it
      // stayed put through a drag the router reported as complete).
      dragBeforeY = ScrollViewNode(sv.desc).offsetY;
      var c:Array = centerOf(sv);
      dragX = c[0];
      dragY = c[1];
      touchAt(3, dragX, dragY, "touchBegin");
      // Longer than PRESS_DELAY_MS (130): the delayed press lands first, which is
      // what a real finger's dwell looks like.
      setTimeout(phaseDragMove1, 170);
    }

    private function phaseDragMove1():void {
      touchAt(3, dragX, dragY - 20, "touchMove");   // 20pt > PRESS_SLOP_PT (8): the drag starts
      setTimeout(phaseDragMove2, 40);
    }

    private function phaseDragMove2():void {
      touchAt(3, dragX, dragY - 60, "touchMove");
      setTimeout(phaseDragEnd, 40);
    }

    private function phaseDragEnd():void {
      touchAt(3, dragX, dragY - 100, "touchEnd");
      setTimeout(phaseDragCheck, 350);
    }

    private function phaseDragCheck():void {
      var sv:ScrollViewNode = ScrollViewNode(app.findByKey("sv").desc);
      trace("iostouch: drag moved offsetY " + dragBeforeY + " -> " + sv.offsetY
            + " (maxOffsetY=" + sv.maxOffsetY
            + " router dragStarts=" + app.router.dragStarts
            + " dragMoves=" + app.router.dragMoves
            + " dragEnds=" + app.router.dragEnds + ")");
      expect(sv.offsetY != dragBeforeY,
          "the drag did not scroll the viewport (offsetY stayed " + dragBeforeY + ")");
      setTimeout(phaseTab, 400);
    }

    // ---- phase 5: a tap on a tab bar cell switches tabs ----------------------
    private function phaseTab():void {
      mark("tab");
      var before:int = st.tab;
      var p:UiNode = app.findByKey("tab1");
      expect(p != null, "the second tab cell is missing");
      if (p != null) {
        var c:Array = centerOf(p);
        touchAt(4, c[0], c[1], "touchBegin");
        touchAt(4, c[0], c[1], "touchEnd");
      }
      setTimeout(function ():void {
        expect(st.tab != before, "the tap did not switch tabs (still " + st.tab + ")");
        setTimeout(phaseList, 400);
      }, 350);
    }

    // ---- phase 6: a tap on a list row selects it -----------------------------
    //
    // ListWidget maps a click's y to a row by walking its children, so the tap can
    // land anywhere inside the row -- the assertion is that the SELECTION moved.
    private function phaseList():void {
      mark("list");
      var p:UiNode = app.findByKey("tab3");
      expect(p != null, "the contacts tab cell is missing");
      if (p != null) {
        var c:Array = centerOf(p);
        touchAt(5, c[0], c[1], "touchBegin");
        touchAt(5, c[0], c[1], "touchEnd");
      }
      setTimeout(function ():void {
        expect(st.tab == 3, "the tap did not switch to the contacts tab (still " + st.tab + ")");
        var before:int = int(st.row);
        var row:UiNode = app.findByKey("p2");
        expect(row != null, "the third contact row is missing");
        if (row != null) {
          var rc:Array = centerOf(row);
          touchAt(6, rc[0], rc[1], "touchBegin");
          touchAt(6, rc[0], rc[1], "touchEnd");
        }
        setTimeout(function ():void {
          trace("iostouch: list row " + before + " -> " + st.row);
          expect(int(st.row) != before,
              "the tap did not select a contact row (still " + st.row + ")");
          setTimeout(phaseControls, 400);
        }, 350);
      }, 400);
    }

    // ---- phase 7: checkbox / radio / slider on the controls page -------------
    //
    // These three live in the page's TOP card, outside the scroller, so a tap is a
    // plain press: inside a scroller the router delays the press to tell a tap from
    // a scroll, which is the drag phase's business, not this one's.
    private function phaseControls():void {
      mark("controls");
      var p:UiNode = app.findByKey("tab2");
      expect(p != null, "the controls tab cell is missing");
      if (p != null) {
        var c:Array = centerOf(p);
        touchAt(7, c[0], c[1], "touchBegin");
        touchAt(7, c[0], c[1], "touchEnd");
      }
      setTimeout(phaseControlsCheck, 400);
    }

    private function phaseControlsCheck():void {
      expect(st.tab == 2, "the tap did not switch to the controls tab (still " + st.tab + ")");
      var cb:UiNode = app.findByKey("cbA");
      expect(cb != null, "the checkbox is missing");
      var beforeCb:Boolean = Boolean(st.cbA);
      if (cb != null) {
        var c1:Array = boxCenter(cb);
        touchAt(8, c1[0], c1[1], "touchBegin");
        touchAt(8, c1[0], c1[1], "touchEnd");
      }
      setTimeout(function ():void {
        expect(Boolean(st.cbA) != beforeCb,
            "the tap did not toggle the checkbox (still " + st.cbA + ")");
        var r:UiNode = app.findByKey("rB");
        expect(r != null, "the yearly radio is missing");
        if (r != null) {
          var c2:Array = boxCenter(r);
          touchAt(9, c2[0], c2[1], "touchBegin");
          touchAt(9, c2[0], c2[1], "touchEnd");
        }
        setTimeout(function ():void {
          expect(st.plan == "y",
              "the tap did not select the yearly radio (plan=" + st.plan + ")");
          var sl:UiNode = app.findByKey("slVol");
          expect(sl != null, "the slider is missing");
          var beforeVol:Number = Number(st.vol);
          if (sl != null) {
            var c3:Array = sliderPoint(sl, 0.75);
            touchAt(10, c3[0], c3[1], "touchBegin");
            touchAt(10, c3[0], c3[1], "touchEnd");
          }
          setTimeout(function ():void {
            trace("iostouch: slider vol " + beforeVol + " -> " + st.vol);
            expect(Number(st.vol) != beforeVol,
                "the tap did not move the slider (vol=" + st.vol + ")");
            finish();
          }, 350);
        }, 350);
      }, 350);
    }

    private function finish():void {
      st.verdict = failures == "" ? ("PASS " + checks + " checks") : ("FAIL " + failures);
      mark("done");
      trace("iostouch: " + st.verdict);
    }

    // ---- helpers -------------------------------------------------------------

    private function mark(phase:String):void {
      st.phase = phase;
      trace("iostouch: phase " + phase);
      view.invalidate(Dirty.VALUE);
    }

    // A stage point -> the WINDOW pixels dispatchTouch wants. Before the scale is
    // measured this is the identity, which is why phase 1 runs first.
    private function touchAt(id:int, stageX:Number, stageY:Number, type:String):void {
      var k:Number = scaleMeasured ? scale : 1;
      stage.dispatchTouch(id, stageX / k, stageY / k, type == "touchEnd" ? 0.0 : 0.5, type);
    }

    private function centerOf(n:UiNode):Array {
      return [n.absX + n.absW / 2, n.absY + n.absH / 2];
    }

    // CheckboxWidget paints a 16x16 box at the node's LEFT edge, vertically centred
    // (`g.drawRoundRect(0, cy, 16, 16, 3, 3)`), and RadioWidget a 16pt indicator
    // centred on x=8 (`g.drawCircle(8, cy, 7)`). A hit test asks what was DRAWN, so
    // the tap goes to the box -- the node's centre is the label's empty band, the
    // same trap the switch has.
    private function boxCenter(n:UiNode):Array {
      return [n.absX + 8, n.absY + n.absH / 2];
    }

    // SliderWidget's track spans the node's whole width with its top at `absH - 12`
    // and a height of 8, and `onPress` maps `e.stageX - n.absX` onto 0..1 -- so a tap
    // at a fraction of the width sets that fraction.
    private function sliderPoint(n:UiNode, f:Number):Array {
      return [n.absX + n.absW * f, n.absY + n.absH - 8];
    }

    // SwitchWidget's pill: `g.drawRoundRect(0, ty, 36, 20, 20, 20)` on the node's
    // first shape, i.e. the LEFT end of the box -- `measure` sizes the node as
    // `42 + labelWidth` (36pt track + a 6pt gap), and `arrange` puts the label at
    // x=42. So the track's centre is 18pt in from the left edge, vertically centred.
    // Taken from the widget's own paint/arrange rather than guessed; a tap at the
    // node's CENTRE lands in the label's empty band and picks the page behind it.
    private function switchTrackCenter(n:UiNode):Array {
      return [n.absX + 18, n.absY + n.absH / 2];
    }

    private function nameOf(n:UiNode):String {
      if (n == null) return "<none>";
      var k:String = (n.key == null) ? "" : String(n.key);
      return n.kind + "[" + k + "]";
    }

    private function expect(ok:Boolean, msg:String):void {
      checks = checks + 1;
      if (!ok) failures = failures + msg + "; ";
    }

    public function get state():Object { return st; }
    public function get rowsData():Array { return rows; }
    public function get peopleData():Array { return people; }

    // A controlled widget's value, written back by its own onChange so the next
    // render shows what the finger did instead of snapping it back.
    public function setField(name:String, value:Object):void {
      st[name] = value;
      view.invalidate(Dirty.VALUE);
    }
    public function bump(kind:String):void {
      if (kind == "click") st.clicks = st.clicks + 1;
      else if (kind == "toggle") st.toggles = st.toggles + 1;
      view.invalidate(Dirty.VALUE);
    }
    public function setTab(i:int):void {
      st.tab = i;
      view.invalidate(Dirty.ALL);
    }
    public function touchCount():int { return checks; }
    public function failureText():String { return failures; }
  }
}
