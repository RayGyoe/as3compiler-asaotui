// asaot.ui.UiAccImpl -- the AccessibilityImplementation every UiNode's backing
// carries, answering MSAA's twelve methods from the retained node's semantics.
//
// WHY EVERY NODE HAS ONE
// ----------------------
// The Reconciler already refuses a node without a `role` (Reconciler.as), so the
// kit's invariant is "every element is a semantic element". The implementation is
// the other half of that invariant: a role with nothing to answer MSAA is a
// shape, not a contract. One instance per node, built in createBacking and never
// rebuilt -- a per-frame implementation would allocate for every node on every
// frame.
//
// THE TWELVE ARE NOT ALL OPTIONAL
// -------------------------------
// AIR's base class answers ten of them silently and THROWS #2143 / #2144 from
// get_accRole / get_accState ("must be overridden from its default"). A subclass
// that overrides only the convenient ones therefore makes the two most important
// ones -- what a thing IS and what state it is in -- throw at the host. All twelve
// are implemented here for exactly that reason.
//
// CHILD IDS ARE NEVER REUSED
// --------------------------
// AIR's reference: "You should arrange so as to NOT reuse child IDs; if a child
// element is deleted, its ID should never be used again for the lifetime of that
// AccessibilityImplementation instance." So an id is allocated from a monotonic
// counter the first time a child is seen and stored on the child (UiNode.accId);
// an index would be reused the moment a sibling is removed, and a screen reader
// holding a stale id would land on the wrong element.
//
// errno IS LEFT AT ZERO
// ---------------------
// AIR documents an errno protocol ("set errno to E_MEMBERNOTFOUND ... causes your
// return value to be ignored"), but its constants appendix is a dead link on
// airsdk.dev and the SDK has no counterpart -- the values are AIR's own. Rather
// than guess a number, this implementation answers through its RETURN VALUE
// (null / 0 / false are legal MSAA answers, and AIR's own base class uses them)
// and never sets errno. A guessed error code would make a host discard a correct
// answer.
package asaot.ui
{
    import flash.accessibility.AccessibilityImplementation;
    import flash.geom.Rectangle;

    public class UiAccImpl extends AccessibilityImplementation
    {
        // `protected`, not private: the text contracts (UiTextAccImpl /
        // UiEditableAccImpl) read the SAME node through it. They are not a second
        // copy of this state -- a duplicated reference would let a subclass answer
        // from a node this implementation already considers torn down.
        protected var _node:UiNode;
        // Monotonic; 0 is reserved for "the component itself" (MSAA's CHILDID_SELF).
        private var _nextId:uint;

        public function UiAccImpl(node:UiNode):void
        {
            super();
            this._node = node;
            this._nextId = 1;
        }

        // A destroyed node answers as AIR's base class does. `app` is the field
        // destroySubtree nulls first, so it -- not a null `_node` -- is what
        // distinguishes a torn-down node from a live one: the impl outlives the
        // backing it was hung on only for the instant between the two teardowns.
        protected function live():Boolean
        {
            return this._node != null && this._node.app != null;
        }

        // The child a childID names, or null. Ids are sparse and unordered by
        // construction, so this is a scan over the children comparing a stored id
        // -- not an index lookup.
        private function childOf(id:uint):UiNode
        {
            if (!this.live()) return null;
            var kids:Vector.<UiNode> = this._node.children;
            for (var i:int = 0; i < kids.length; i++)
            {
                if (kids[i].accId == id) return kids[i];
            }
            return null;
        }

        // childID 0 is MSAA's CHILDID_SELF; anything else must name a live child.
        private function targetOf(childID:uint):UiNode
        {
            if (!this.live()) return null;
            if (childID == 0) return this._node;
            return this.childOf(childID);
        }

        // ---- the four MSAA getters ---------------------------------------

        public override function get_accName(childID:uint):String
        {
            return A11y.nameOf(this.targetOf(childID));
        }

        public override function get_accValue(childID:uint):String
        {
            return A11y.valueOf(this.targetOf(childID));
        }

        public override function get_accRole(childID:uint):uint
        {
            var t:UiNode = this.targetOf(childID);
            if (t == null) return A11y.ROLE_SYSTEM_CLIENT;
            return A11y.roleOf(t.role);
        }

        public override function get_accState(childID:uint):uint
        {
            return A11y.stateOf(this.targetOf(childID));
        }

        public override function get_accDefaultAction(childID:uint):String
        {
            return A11y.defaultActionOf(this.targetOf(childID));
        }

        // ---- structure ----------------------------------------------------

        // Every child gets an id, in tree order, and the ids of children that have
        // gone are simply absent -- which is what "never reuse" means from the
        // host's side. A hidden child is still listed: `visible` is the Element
        // flag (CSS visibility:hidden), so the node occupies its layout box and
        // reports STATE_SYSTEM_INVISIBLE rather than vanishing from the tree.
        public override function getChildIDArray():Array
        {
            if (!this.live()) return null;
            var kids:Vector.<UiNode> = this._node.children;
            var out:Array = [];
            for (var i:int = 0; i < kids.length; i++)
            {
                var k:UiNode = kids[i];
                if (k.accId == 0)
                {
                    k.accId = this._nextId;
                    this._nextId++;
                }
                out.push(k.accId);
            }
            return out;
        }

        // AIR's geometric labelling rule, and only the part this kit can honour:
        // "For buttons, any text falling entirely inside the button is considered
        // a label." The coordinates are relative to the component's upper-left
        // corner, so the test is containment in (0,0,absW,absH).
        //
        // A role that should never take part in automatic labelling does NOT
        // implement this method at all, which AIR equates to always answering
        // false -- so returning false for the other roles is the documented
        // behaviour, not a shortcut.
        public override function isLabeledBy(rect:Rectangle):Boolean
        {
            if (!this.live() || rect == null) return false;
            if (this._node.role != "button") return false;
            if (rect.width <= 0 || rect.height <= 0) return false;
            return rect.x >= 0 && rect.y >= 0
                && rect.x + rect.width <= this._node.absW
                && rect.y + rect.height <= this._node.absH;
        }

        // ---- geometry -----------------------------------------------------

        // Stage pixels relative to THIS component's origin (AIR's wording), and
        // VISUAL rather than layout -- see A11y.rectOf, which subtracts the
        // ancestors' scroll slide so a control inside a scrolled pane reports
        // where the user actually sees it.
        public override function accLocation(childID:uint):*
        {
            var t:UiNode = this.targetOf(childID);
            if (t == null) return null;
            return A11y.rectOf(t, this._node);
        }

        // ---- focus and selection -----------------------------------------

        // The id of the child holding focus WITHIN this component, or 0. AIR:
        // "If no child has child focus, the method returns zero." A focus deeper
        // than a direct child belongs to that descendant's own implementation, so
        // this answers 0 rather than reaching down past its own level.
        public override function get_accFocus():uint
        {
            if (!this.live()) return 0;
            var f:UiNode = this._node.app.focusedNode();
            if (f == null) return 0;
            var kids:Vector.<UiNode> = this._node.children;
            for (var i:int = 0; i < kids.length; i++)
            {
                if (kids[i] == f) return kids[i].accId;
            }
            return 0;
        }

        // null, not an empty Array: AIR's own base class answers null, and this kit
        // has no selection model to report. A list's selected row is the LIST's
        // state (STATE_SYSTEM_SELECTED on that row), which is a different
        // mechanism than MSAA selection -- answering an empty array here would
        // claim "this component has a selection, and it is empty".
        public override function get_accSelection():Array
        {
            return null;
        }

        // ---- the two actions ---------------------------------------------

        // The default action is the click, so it calls the SAME handler a pointer
        // would. Nothing here reaches into the widget: `onClick` is the one
        // contract every kind already implements, which is what makes "press this
        // button" mean exactly what clicking it means.
        public override function accDoDefaultAction(childID:uint):void
        {
            var t:UiNode = this.targetOf(childID);
            if (t == null) return;
            if (t.onClick != null) t.onClick();
        }

        // AIR: "The childID parameter will always be nonzero. This method always
        // applies to a child element rather than the overall component; Flash
        // Player manages the selection of the overall component itself." So a
        // childID of 0 is refused rather than silently treated as the component.
        //
        // Only TAKEFOCUS is honoured. The selection flags (TAKESELECTION /
        // EXTENDSELECTION / ADDSELECTION / REMOVESELECTION) describe a selection
        // model this kit does not expose, and moving a focus the flags did not ask
        // to move would be worse than ignoring them.
        public override function accSelect(selectionFlag:uint, childID:uint):void
        {
            if (childID == 0) return;
            var t:UiNode = this.childOf(childID);
            if (t == null) return;
            if ((selectionFlag & A11y.SELFLAG_TAKEFOCUS) != 0)
            {
                // focusNode refuses an inert or invisible node, which is the
                // behaviour a screen reader should get: "focus the disabled
                // button" must not half-focus it.
                t.app.focusNode(t);
            }
        }
    }
}
