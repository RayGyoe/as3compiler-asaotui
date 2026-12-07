// asaot.ui.UiEditableAccImpl -- the selection contract, for the three kinds that
// own an EDITABLE TextField (textField, textArea, numberInput).
//
// WHY THIS IS NARROWER THAN UiTextAccImpl
// ---------------------------------------
// A label's TextField is not `type = "input"`, so its selection indices are a
// property of a field the user cannot put a caret in. Answering them from a
// button would claim "this button has a text selection", and the host discovers
// support by probing for the getters (see UiTextAccImpl's header). So the
// selection contract is a further subclass, chosen in createBacking by
// `tf.type == "input"` -- the runtime's own distinction, not a kind list.
//
// THE TWO INDICES ARE THE FIELD'S OWN, NEVER A CACHED COPY
// --------------------------------------------------------
// AIR: selectionAnchorIndex is "the zero-based character index value of the first
// character in the current selection", selectionActiveIndex the last. Both are
// read from the live TextField on every call, because the caret moves without
// anything in this kit being told: the runtime owns the caret, and a cached
// index would go stale on the very next keystroke.
//
// With no selection the field reports begin == end == caret, which is exactly
// what a host asking "where is the caret" needs.
package asaot.ui
{
    import flash.accessibility.ISimpleTextSelection;

    public class UiEditableAccImpl extends UiTextAccImpl implements ISimpleTextSelection
    {
        public function UiEditableAccImpl(node:UiNode):void
        {
            super(node);
        }

        public function get selectionAnchorIndex():int
        {
            if (!this.live()) return 0;
            var n:UiNode = this._node;
            if (n.tf == null) return 0;
            return n.tf.selectionBeginIndex;
        }

        public function get selectionActiveIndex():int
        {
            if (!this.live()) return 0;
            var n:UiNode = this._node;
            if (n.tf == null) return 0;
            return n.tf.selectionEndIndex;
        }
    }
}
