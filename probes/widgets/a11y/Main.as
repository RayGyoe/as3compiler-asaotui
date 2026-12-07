// probes/widgets/a11y -- the AccessibilityImplementation every UiNode's backing
// carries must answer MSAA's twelve methods from the retained node's semantics
// (flash.accessibility, as3compiler stage 473 / v0.4.456).
//
// Output prefix MUST equal the directory name (`a11y`).
//
// WHY THIS PROBE CALLS THE METHODS ITSELF
// ---------------------------------------
// There is no platform accessibility bridge yet (Windows UIA / macOS
// NSAccessibility are open items in the compiler), so `Accessibility.active` is
// false and `sendEvent` / `updateProperties` reach NO implementation -- exactly
// what adl does with no screen reader attached. Nothing in a running app calls
// these twelve methods, which is precisely why they need a caller here: a method
// nobody invokes cannot be wrong in a way anyone notices. Every assertion below
// is a direct call, so removing a mapping turns this red.
//
// TWO METHODS ARE NOT OPTIONAL. AIR's base class THROWS #2143 from get_accRole
// and #2144 from get_accState ("must be overridden from its default"), so a
// subclass that skipped them would fail at the host, not return a wrong value --
// assertions 3/7/9/11/12 would throw rather than compare.
//
// Protocol (tools/probe.cjs): dir name == output prefix; write <OUT>.rects.txt,
// <OUT>.bmp, <OUT>.done (PASS | FAIL <reason>).
import asaot.ui.*;
import asaot.ui.style.StyleRefinement;
import flash.accessibility.AccessibilityImplementation;
import flash.accessibility.AccessibilityProperties;
import flash.display.BitmapData;
import flash.display.Stage;
import flash.display.StageAlign;
import flash.display.StageScaleMode;
import flash.filesystem.File;
import flash.filesystem.FileMode;
import flash.filesystem.FileStream;
import flash.geom.Rectangle;
import flash.utils.ByteArray;
import flash.utils.setTimeout;
import flash.accessibility.ISearchableText;
import flash.accessibility.ISimpleTextSelection;

var W:int = 240;
var H:int = 260;
var OUT:String = "a11y";

var problems:String = "";
var log:String = "";
var clicks:int = 0;

class A11yProbe extends View
{
    override public function render():Node
    {
        return column({ key: "root", style: StyleRefinement.from({
            size: [240, 260], padding: 10, gap: 8, background: 0xFFFFFF }) }, [
            button({ key: "btn", label: "Save", onClick: function ():void { clicks = clicks + 1; } }),
            checkbox({ key: "cb", label: "Agree", checked: true }),
            textField({ key: "tf", value: "hello" }),
            textField({ key: "pw", value: "secret", password: true }),
            box({ key: "hidden", visible: false,
                  style: StyleRefinement.from({ size: [100, 20], background: 0xE2E8F0 }) }, []),
            button({ key: "dis", label: "Off", disabled: true })
        ]);
    }
    public function A11yProbe():void { super(); }
}

var view:A11yProbe = new A11yProbe();
var stage:Stage = new Stage();
stage.scaleMode = StageScaleMode.NO_SCALE;
stage.align = StageAlign.TOP_LEFT;
var app:UiApp = new UiApp(view);
app.mount(stage);
app.attachRoot();

setTimeout(run, 500);
stage.showWindow(W, H, "probe a11y");

function say(s:String):void { log = log + s + String.fromCharCode(10); trace(s); }
function bad(s:String):void { problems = problems + s + "; "; }
function check(cond:Boolean, s:String):void { if (!cond) bad(s); }

function implOf(n:UiNode):UiAccImpl
{
    if (n == null || n.backing == null) return null;
    return n.backing.accessibilityImplementation as UiAccImpl;
}

function propsOf(n:UiNode):AccessibilityProperties
{
    if (n == null || n.backing == null) return null;
    return n.backing.accessibilityProperties as AccessibilityProperties;
}

// The childID the root assigned to a node, read through the ROOT's own array so
// the probe never guesses an id.
function idOf(rootImpl:UiAccImpl, n:UiNode):uint
{
    var ids:Array = rootImpl.getChildIDArray();
    var kids:Vector.<UiNode> = n.parent.children;
    for (var i:int = 0; i < kids.length; i++)
    {
        if (kids[i] == n) return uint(ids[i]);
    }
    return 0;
}

function run():void
{
    app.reflow();
    var root:UiNode = app.findByKey("root");
    var btn:UiNode = app.findByKey("btn");
    var cb:UiNode = app.findByKey("cb");
    var tfn:UiNode = app.findByKey("tf");
    var pw:UiNode = app.findByKey("pw");
    var hidden:UiNode = app.findByKey("hidden");
    var dis:UiNode = app.findByKey("dis");
    if (root == null || btn == null || cb == null || tfn == null || pw == null
        || hidden == null || dis == null)
    {
        bad("a node is missing");
        finish();
        return;
    }

    // ---- A. the two AIR hooks are hung on the backing --------------------
    var bi:UiAccImpl = implOf(btn);
    var ri:UiAccImpl = implOf(root);
    check(bi != null, "button backing has no UiAccImpl");
    check(ri != null, "root backing has no UiAccImpl");
    check(propsOf(btn) != null, "button backing has no AccessibilityProperties");
    if (bi == null || ri == null) { finish(); return; }

    // ---- B. role / name / value / state / default action -----------------
    // These four would THROW #2143/#2144 if the subclass had not overridden the
    // two that AIR's base class refuses to answer.
    var rBtn:String = "";
    try { rBtn = String(bi.get_accRole(0)); } catch (e1:Error) { rBtn = "threw " + e1.message; }
    check(rBtn == String(A11y.ROLE_SYSTEM_PUSHBUTTON), "button role is " + rBtn);

    var nBtn:String = bi.get_accName(0);
    check(nBtn == "Save", "button name is '" + nBtn + "'");
    check(bi.get_accDefaultAction(0) == "Press", "button default action is not \"Press\"");
    check(bi.get_accValue(0) == null, "a button has no MSAA value");

    var ci:UiAccImpl = implOf(cb);
    check(String(ci.get_accRole(0)) == String(A11y.ROLE_SYSTEM_CHECKBUTTON), "checkbox role is wrong");
    check((ci.get_accState(0) & A11y.STATE_SYSTEM_CHECKED) != 0, "a checked checkbox lacks STATE_SYSTEM_CHECKED");
    check(ci.get_accName(0) == "Agree", "checkbox name is wrong");

    var ti:UiAccImpl = implOf(tfn);
    check(String(ti.get_accRole(0)) == String(A11y.ROLE_SYSTEM_TEXT), "textField role is wrong");
    var tfv:String = ti.get_accValue(0);
    check(tfv == "hello", "textField value is '" + tfv + "'");

    var hi:UiAccImpl = implOf(hidden);
    check((hi.get_accState(0) & A11y.STATE_SYSTEM_INVISIBLE) != 0, "a hidden node lacks STATE_SYSTEM_INVISIBLE");

    var di:UiAccImpl = implOf(dis);
    check((di.get_accState(0) & A11y.STATE_SYSTEM_UNAVAILABLE) != 0, "a disabled node lacks STATE_SYSTEM_UNAVAILABLE");
    check((bi.get_accState(0) & A11y.STATE_SYSTEM_UNAVAILABLE) == 0, "an enabled button reports UNAVAILABLE");
    // AIR: FOCUSABLE / FOCUSED are the host's to report, never the implementation's.
    check((bi.get_accState(0) & A11y.STATE_SYSTEM_FOCUSABLE) == 0, "the implementation reported FOCUSABLE");
    check((bi.get_accState(0) & A11y.STATE_SYSTEM_FOCUSED) == 0, "the implementation reported FOCUSED");

    // ---- C. child ids: present, non-zero, STABLE, never reused -----------
    var ids:Array = ri.getChildIDArray();
    check(ids != null && ids.length == 6, "root child id array length is " + (ids == null ? "null" : String(ids.length)));
    var allNonZero:Boolean = true;
    for (var i:int = 0; i < ids.length; i++) { if (uint(ids[i]) == 0) allNonZero = false; }
    check(allNonZero, "a child id is 0 (reserved for CHILDID_SELF)");
    var ids2:Array = ri.getChildIDArray();
    var stable:Boolean = ids2.length == ids.length;
    for (var j:int = 0; stable && j < ids.length; j++) { if (uint(ids2[j]) != uint(ids[j])) stable = false; }
    check(stable, "child ids changed between two reads");

    var idBtn:uint = idOf(ri, btn);
    check(idBtn != 0, "the button was not assigned a child id");
    check(String(ri.get_accRole(idBtn)) == String(A11y.ROLE_SYSTEM_PUSHBUTTON), "role by child id is wrong");
    check(ri.get_accName(idBtn) == "Save", "name by child id is wrong");
    check(ri.get_accName(9999) == null, "an unknown child id must answer null, not a node");
    check(ri.get_accRole(9999) == A11y.ROLE_SYSTEM_CLIENT, "an unknown child id must answer ROLE_SYSTEM_CLIENT");

    // ---- D. geometry: Stage pixels relative to THIS component ------------
    var self:Rectangle = bi.accLocation(0);
    check(self != null && self.width == btn.absW && self.height == btn.absH,
          "accLocation(0) size does not match the node's own box");
    check(self != null && self.x == 0 && self.y == 0, "accLocation(0) is not relative to the component origin");
    var rel:Rectangle = ri.accLocation(idBtn);
    check(rel != null && rel.x == btn.visualX() - root.visualX() && rel.y == btn.visualY() - root.visualY(),
          "a child's accLocation is not relative to the answering component");

    // ---- E. isLabeledBy: AIR's button rule, and nothing else -------------
    check(bi.isLabeledBy(new Rectangle(2, 2, 10, 10)) == true, "text fully inside a button is not a label");
    check(bi.isLabeledBy(new Rectangle(2, 2, 10000, 10)) == false, "text wider than the button is a label");
    check(ti.isLabeledBy(new Rectangle(2, 2, 10, 10)) == false, "a text field must not claim automatic labelling");
    check(bi.isLabeledBy(null) == false, "isLabeledBy(null) must be false");

    // ---- F. focus and actions -------------------------------------------
    app.focusNode(null);
    ri.accSelect(A11y.SELFLAG_TAKEFOCUS, idBtn);
    check(app.focusedNode() == btn, "accSelect(TAKEFOCUS) did not move the focus to the child");
    check(ri.get_accFocus() == idBtn, "get_accFocus does not report the focused child");
    // AIR: accSelect's childID is ALWAYS nonzero -- the host owns the component's
    // own selection, so a zero must be refused rather than treated as "self".
    ri.accSelect(A11y.SELFLAG_TAKEFOCUS, 0);
    check(app.focusedNode() == btn, "accSelect with childID 0 must not move the focus");
    check(ri.get_accSelection() == null, "get_accSelection must answer null, not an empty array");

    var before:int = clicks;
    bi.accDoDefaultAction(0);
    check(clicks == before + 1, "accDoDefaultAction did not run the node's onClick");
    // A disabled control must not act: the handler path is inert-guarded, and the
    // implementation must not reach around it.
    var disClicks:int = clicks;
    di.accDoDefaultAction(0);
    check(clicks == disClicks, "accDoDefaultAction ran a disabled control's handler");

    // ---- G. the AccessibilityProperties fallback and the role table -------
    var bp:AccessibilityProperties = propsOf(btn);
    check(bp != null && bp.name == "Save", "AccessibilityProperties.name was not synchronised");
    // The two hooks must agree, and the description must carry the name itself:
    // `ariaName` was "" for every control whose factory guarded only `== null`.
    check(btn.ariaName == "Save", "the button's description carries no ariaName (dead factory guard)");
    check(btn.accProps == bp, "the node's AccessibilityProperties is not the one on the backing");
    check(bp.name == bi.get_accName(0), "the two accessibility hooks disagree on the name");
    check(A11y.unknownRoles().length == 0, "unmapped roles: " + A11y.unknownRoles().join(","));
    // A11y's own constants are transcribed from oleacc.h; SELFLAG order is the
    // easy one to invert from memory, so it is pinned by value.
    check(A11y.SELFLAG_TAKEFOCUS == 1 && A11y.SELFLAG_TAKESELECTION == 2
          && A11y.SELFLAG_EXTENDSELECTION == 4 && A11y.SELFLAG_ADDSELECTION == 8
          && A11y.SELFLAG_REMOVESELECTION == 16, "SELFLAG constants do not match oleacc.h");
    check(A11y.ROLE_SYSTEM_PUSHBUTTON == 43 && A11y.ROLE_SYSTEM_CHECKBUTTON == 44
          && A11y.ROLE_SYSTEM_TEXT == 42 && A11y.STATE_SYSTEM_INVISIBLE == 0x8000,
          "role/state constants do not match oleacc.h");

    // ---- H. every factory's default name actually fires -------------------
    // OptionSupport.applyOpts turns an ABSENT ariaName into "" (not null), so a
    // guard testing only `== null` can never fire -- twelve factories shipped exactly
    // that dead guard and answered every assistive client with an unnamed control.
    // These calls are the gate that keeps them fixed; they need no mount because a
    // factory only builds a description.
    check(Element(button({ label: "B" })).ariaName == "B", "button() has no default name");
    check(Element(checkbox({ label: "C" })).ariaName == "C", "checkbox() has no default name");
    check(Element(chip("D")).ariaName == "D", "chip() has no default name");
    check(Element(colorWheel("E")).ariaName == "E", "colorWheel() has no default name");
    check(Element(progress("F")).ariaName == "F", "progress() has no default name");
    check(Element(radio("G")).ariaName == "G", "radio() has no default name");
    check(Element(slider("H")).ariaName == "H", "slider() has no default name");
    check(Element(text("I")).ariaName == "I", "text() has no default name");
    check(Element(toggle("J")).ariaName == "J", "toggle() has no default name");
    check(Element(toast({ message: "K" })).ariaName == "K", "toast() has no default name");
    check(Element(dialog({ title: "L" })).ariaName == "L", "dialog() has no default name");
    check(Element(drawer({ title: "M" })).ariaName == "M", "drawer() has no default name");
    // An EMPTY title is not a name.
    check(Element(dialog({ title: "" })).ariaName == "dialog", "a dialog with an empty title is unnamed");
    check(Element(drawer({ title: "" })).ariaName == "drawer", "a drawer with an empty title is unnamed");
    check(Element(dialog()).ariaName == "dialog", "a titleless dialog is unnamed");
    check(Element(drawer()).ariaName == "drawer", "a titleless drawer is unnamed");
    // An explicit name always wins over the default.
    check(Element(button({ label: "B", ariaName: "Custom" })).ariaName == "Custom",
          "an explicit ariaName was overwritten by the default");
    // textField/textArea assign "" ON PURPOSE: their content is the VALUE, so naming
    // the control after it would make the name and the value the same string.
    check(Element(textField({ value: "hello" })).ariaName == "", "a text field named itself after its content");
    check(Element(textArea({ value: "hello" })).ariaName == "", "a text area named itself after its content");

    // ---- I. the text contracts are present EXACTLY where they belong ------
    // AIR's reference: the subclass "does not have to formally declare that it
    // implements this interface; you can simply declare getters for these two
    // properties" -- so the PRESENCE OF THE GETTER IS THE DECLARATION, and a host
    // discovers text support by probing for it. A node with no text must therefore
    // carry none of them, which is why this is three classes and not one flag.
    check(!(ri is ISearchableText), "a textless box must not carry searchText");
    check(!(ri is ISimpleTextSelection), "a textless box must not carry a text selection");
    check(!(hi is ISearchableText), "a hidden textless box must not carry searchText");

    // A button owns a LABEL TextField: searchable text, but nothing selectable.
    check(bi is ISearchableText, "a labelled button is not searchable text");
    check(!(bi is ISimpleTextSelection), "a button must not claim a text selection");
    var bt:UiTextAccImpl = bi as UiTextAccImpl;
    check(bt != null && bt.searchText == "Save", "the button's searchable text is not its label");

    // An editable field carries both, and the indices are the LIVE field's.
    check(ti is ISearchableText, "an editable field is not searchable text");
    check(ti is ISimpleTextSelection, "an editable field has no selection contract");
    var te:UiEditableAccImpl = ti as UiEditableAccImpl;
    check(te != null && te.searchText == "hello", "the field's searchable text is not its content");
    check(te != null && te.selectionAnchorIndex == 0 && te.selectionActiveIndex == 0,
          "an unselected field must report a caret, not a range");
    // The indices must FOLLOW the field: the caret moves without anything in the
    // kit being told, so a cached index would be stale on the next keystroke.
    app.focusNode(tfn);
    tfn.tf.setSelection(1, 3);
    check(te.selectionAnchorIndex == 1, "selectionAnchorIndex did not follow setSelection");
    check(te.selectionActiveIndex == 3, "selectionActiveIndex did not follow setSelection");

    // A password is masked on screen, so it has no searchable text at all.
    var pi:UiAccImpl = implOf(pw);
    check(pi is ISearchableText, "a password field dropped the text contract");
    var pt:UiTextAccImpl = pi as UiTextAccImpl;
    check(pt != null && pt.searchText == null, "a password field exposed its content as searchable text");

    // The contract is READ-ONLY: AIR makes a dynamic write a ReferenceError #1074
    // naming the receiver's class, which is how a host can be sure it is reading
    // the implementation rather than a slot it could corrupt.
    var dyn:Object = te;
    var refused:Boolean = false;
    try { dyn.selectionAnchorIndex = 5; } catch (e2:Error) { refused = true; }
    check(refused, "a dynamic write to a read-only accessibility accessor was allowed");

    say("btn id=" + idBtn + " role=" + bi.get_accRole(0) + " name=" + nBtn
        + " state=" + bi.get_accState(0) + " clicks=" + clicks
        + " ariaName=" + btn.ariaName + " propsName=" + bp.name);
    finish();
}

function finish():void
{
    var bd:BitmapData = new BitmapData(W, H, true, 0xFF000000);
    bd.draw(stage);
    var keys:Array = ["root", "btn", "cb", "tf"];
    var lines:String = "";
    for (var i:int = 0; i < keys.length; i++)
    {
        var n:UiNode = app.findByKey(String(keys[i]));
        if (n == null) { lines = lines + keys[i] + " MISSING" + String.fromCharCode(10); continue; }
        lines = lines + keys[i] + " " + n.absX + "," + n.absY + "," + n.absW + "," + n.absH + String.fromCharCode(10);
    }
    writeText(OUT + ".rects.txt", lines);
    writeText(OUT + ".samples.txt", log);
    writeBmp(OUT + ".bmp", bd);
    writeText(OUT + ".done", problems == "" ? "PASS" : "FAIL " + problems);
}

function writeText(path:String, t:String):void
{
    var f:File = File.applicationDirectory.resolvePath(path);
    var fs:FileStream = new FileStream();
    fs.open(f, FileMode.WRITE);
    fs.writeUTFBytes(t);
    fs.close();
}

function writeBmp(path:String, bd:BitmapData):void
{
    var w:int = bd.width;
    var h:int = bd.height;
    var px:ByteArray = bd.getPixels(new Rectangle(0, 0, w, h));
    var imgSize:int = w * h * 4;
    var ba:ByteArray = new ByteArray();
    ba.writeByte(0x42); ba.writeByte(0x4D);
    ba.writeByte(54 + imgSize & 255); ba.writeByte((54 + imgSize) >> 8 & 255);
    ba.writeByte((54 + imgSize) >> 16 & 255); ba.writeByte((54 + imgSize) >> 24 & 255);
    ba.writeByte(0); ba.writeByte(0); ba.writeByte(0); ba.writeByte(0);
    ba.writeByte(54); ba.writeByte(0); ba.writeByte(0); ba.writeByte(0);
    ba.writeByte(40); ba.writeByte(0); ba.writeByte(0); ba.writeByte(0);
    ba.writeByte(w & 255); ba.writeByte(w >> 8 & 255); ba.writeByte(0); ba.writeByte(0);
    ba.writeByte(h & 255); ba.writeByte(h >> 8 & 255); ba.writeByte(0); ba.writeByte(0);
    ba.writeByte(1); ba.writeByte(0);
    ba.writeByte(32); ba.writeByte(0);
    ba.writeByte(0); ba.writeByte(0); ba.writeByte(0); ba.writeByte(0);
    ba.writeByte(imgSize & 255); ba.writeByte(imgSize >> 8 & 255);
    ba.writeByte(imgSize >> 16 & 255); ba.writeByte(imgSize >> 24 & 255);
    ba.writeByte(0); ba.writeByte(0); ba.writeByte(0); ba.writeByte(0);
    ba.writeByte(0); ba.writeByte(0); ba.writeByte(0); ba.writeByte(0);
    ba.writeByte(0); ba.writeByte(0); ba.writeByte(0); ba.writeByte(0);
    ba.writeByte(0); ba.writeByte(0); ba.writeByte(0); ba.writeByte(0);
    for (var y:int = h - 1; y >= 0; y--)
    {
        for (var x:int = 0; x < w; x++)
        {
            var o:int = (y * w + x) * 4;
            ba.writeByte(px[o + 3]);
            ba.writeByte(px[o + 2]);
            ba.writeByte(px[o + 1]);
            ba.writeByte(px[o]);
        }
    }
    var f:File = File.applicationDirectory.resolvePath(path);
    var fs:FileStream = new FileStream();
    fs.open(f, FileMode.WRITE);
    fs.writeBytes(ba);
    fs.close();
}
