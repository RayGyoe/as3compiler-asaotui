// asaot.ui.UiTextAccImpl -- the text contract, for every node whose backing owns
// a TextField.
//
// WHY A SUBCLASS AND NOT TWO MORE GETTERS ON UiAccImpl
// ----------------------------------------------------
// AIR's ISearchableText is ONE read-only property and no methods, and its own
// reference says the implementation "does not have to formally declare that it
// implements this interface; you can simply declare getters for these two
// properties" -- which means the PRESENCE OF THE GETTER IS THE DECLARATION. A
// host discovers text support by probing for it. So a node with no text must not
// carry `searchText` at all, and that cannot be expressed by a flag on one class:
// AS3 is statically typed, so the getter exists on every instance or on none.
//
// The TextField is not only the editable controls' -- a button, a checkbox, a
// chip, a badge and a progress bar all own one for their label. Those labels ARE
// searchable text, which is why this class covers every node with a `tf` and the
// selection contract (UiEditableAccImpl) is the narrower one.
//
// WHY A PASSWORD ANSWERS null
// ---------------------------
// `displayAsPassword` masks the glyphs on screen, so returning the underlying
// string here would hand the real password to anything that indexes the page.
// A masked field has no searchable text, and saying so is the only honest answer.
package asaot.ui
{
    import flash.accessibility.ISearchableText;

    public class UiTextAccImpl extends UiAccImpl implements ISearchableText
    {
        public function UiTextAccImpl(node:UiNode):void
        {
            super(node);
        }

        public function get searchText():String
        {
            if (!this.live()) return null;
            var n:UiNode = this._node;
            if (n.tf == null) return null;
            if (n.password) return null;
            return n.tf.text;
        }
    }
}
