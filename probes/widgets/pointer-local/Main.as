// probes/widgets/pointer-local/Main.as -- a SYNTHESIZED pointer whose TARGET IS A CHILD
// must still map onto the widget's OWN geometry.
//
// Output prefix MUST equal the directory name (`pointer-local`).
//
// WHY THIS PROBE EXISTS
// ---------------------
// 2026-12-22, ui-demo/ios-touch-demo (the phone demo): on a touch device the slider
// jumped to 0 on every tap and the list selected row 0 whatever row was touched. Both
// are one root cause seen from two sides, and neither shows up on a desktop probe:
//
//   * a widget that maps a press onto its own geometry read `e.stageX` / `e.stageY`.
//     `MouseEvent`'s stage coordinates are READ-ONLY and the constructor leaves them at
//     0, so every event `UiApp.dispatchPointerMouse` builds -- i.e. EVERY touch --
//     reported the stage point as (0,0): the slider clamped to 0, the range slider
//     grabbed whichever thumb sits nearer x=0, and the scrollbar / colour wheel
//     computed from the origin;
//   * `e.localX` / `e.localY` are TARGET-relative (AS3 semantics), and a touch is
//     picked on the DEEPEST drawn node -- a row's label, a row's badge. `ListWidget`
//     compared that child-relative y against its own rows' y, so the first row always
//     won.
//
// The fix is one rule, `UiNode.localPointOf(e)`: take the target-relative pair (always
// populated), lift it through `target.localToGlobal` and drop it into this node's own
// backing space. This probe pins that rule on the widgets whose behaviour changed under
// a synthetic pointer, and keeps a REAL-mouse arm so the desktop path cannot regress
// behind the fix.
//
// WHAT IS AND IS NOT COVERED
//   * COVERED: slider (press + drag), range slider (press), list (two taps -- one on a
//     LABEL and one on a BADGE, i.e. two different child kinds), and one real-mouse
//     press as the control arm.
//   * NOT COVERED, ON PURPOSE: the scrollbar and the colour wheel under touch. A touch
//     inside a viewport is a scroll gesture unless the finger stays inside the slop
//     until the delay expires, so the bar-drag path is mouse-only -- `widgets/scrollbar`
//     pins it with real mouse events, and `widgets/colorwheel` / `widgets/table2` pin
//     the two other widgets that now share `localPointOf`.
import asaot.ui.*;
import asaot.ui.style.*;
import flash.display.BitmapData;
import flash.display.Stage;
import flash.display.StageAlign;
import flash.display.StageScaleMode;
import flash.events.TouchEvent;
import flash.filesystem.File;
import flash.filesystem.FileMode;
import flash.filesystem.FileStream;
import flash.geom.Rectangle;
import flash.utils.ByteArray;
import flash.utils.setTimeout;

var W:int = 240;
var H:int = 300;
var OUT:String = 'pointer-local';

var checks:int = 0;
var failures:String = "";

// The model. Values, not counters: every assertion is about WHERE the widget believed
// the finger was, which is exactly what a coordinate conversion gets wrong.
var st:Object = { sl: 0.4, lo: 0.2, hi: 0.8, row: -1,
                  slReports: 0, rsReports: 0, rowReports: 0 };

var ITEMS:Array = ["Alpha", "Beta", "Gamma"];

class LocalProbe extends View
{
    private static const ROOT:StyleRefinement = StyleRefinement.from({
        flexDirection: "column", alignItems: "flex-start",
        padding: 10, gap: 8, size: [240, 300],
        background: 0xFFFFFF, text: { fontSize: 12, color: 0x111827 }
    });
    private static const SL:StyleRefinement = StyleRefinement.from({ size: [220, 40] });
    private static const RS:StyleRefinement = StyleRefinement.from({ size: [220, 40] });
    // The list paints its own box AND the selection band into its shape, which sits
    // BEHIND every row backing -- so the rows are transparent on purpose (an opaque row
    // would hide the very thing that says which row is selected).
    private static const LIST:StyleRefinement = StyleRefinement.from({
        size: [220, 90], background: 0xFFFFFF
    });
    private static const ROW:StyleRefinement = StyleRefinement.from({
        size: [220, 30], padding: [8, 0], gap: 8, alignItems: "center",
        justifyContent: "space-between"
    });
    private static const TXT:StyleRefinement = StyleRefinement.from({
        text: { fontSize: 12, color: 0x111827 }
    });

    public function LocalProbe():void { super(); }

    override public function render():Node
    {
        return column({ key: "root", style: ROOT }, [
            slider("Vol", {
                key: "sl", style: SL, value: st.sl,
                onChange: function (v:Number):void {
                    st.sl = v;
                    st.slReports = st.slReports + 1;
                }
            }),
            rangeSlider("Price", {
                key: "rs", style: RS, value: st.lo, value2: st.hi, step: 0.05,
                onRange: function (lo:Number, hi:Number):void {
                    st.lo = lo;
                    st.hi = hi;
                    st.rsReports = st.rsReports + 1;
                }
            }),
            list(ITEMS, function (item:Object, i:int):Node {
                return row({ key: "r" + i, style: ROW }, [
                    text(String(item), { key: "t" + i, style: TXT }),
                    badge(String(i + 1), { key: "b" + i })
                ]);
            }, {
                key: "list", style: LIST, itemHeight: 30, selectedIndex: st.row,
                onSelect: function (i:int):void {
                    st.row = i;
                    st.rowReports = st.rowReports + 1;
                }
            })
        ]);
    }
}

var view:LocalProbe = new LocalProbe();
var stage:Stage = new Stage();
stage.scaleMode = StageScaleMode.NO_SCALE;
stage.align = StageAlign.TOP_LEFT;
var app:UiApp = new UiApp(view);
app.mount(stage);
app.attachRoot();

// Declared before showWindow: a file-scope initializer is emitted in source order, and
// showWindow blocks for the life of the window.
setTimeout(phaseSlider, 900);
stage.showWindow(W, H, "probe pointer-local");

// ---- phase 1: a touch at 75% of the slider's track -------------------------
//
// The whole defect in one line: before `localPointOf`, a synthetic MouseEvent reported
// `stageX == 0`, so this press clamped the value to 0 instead of 0.75.
function phaseSlider():void
{
    stageMark("slider press");
    app.setHasHover(false);   // a touch-first device: no hover from here on
    var sl:UiNode = app.findByKey("sl");
    expect(sl != null, "the slider is missing");
    if (sl != null)
    {
        var p:Array = trackPoint(sl, 0.75);
        touchAt(TouchEvent.TOUCH_BEGIN, 1, p[0], p[1]);
        touchAt(TouchEvent.TOUCH_END, 1, p[0], p[1]);
        expect(near(st.sl, 0.75),
            "a touch at 75% of the track left the slider at " + st.sl);
        expect(st.slReports == 1,
            "the press reported " + st.slReports + " value changes, not 1");
    }
    setTimeout(phaseSliderDrag, 250);
}

// ---- phase 2: a drag along the track ---------------------------------------
//
// The drag path is a different one: `onPress` hangs MOUSE_MOVE/MOUSE_UP on the STAGE,
// and the router dispatches those on the node under the finger -- so the event that
// reaches the slider's listener was built for another node's backing.
function phaseSliderDrag():void
{
    stageMark("slider drag");
    var sl:UiNode = app.findByKey("sl");
    expect(sl != null, "the slider is missing");
    if (sl != null)
    {
        var a:Array = trackPoint(sl, 0.25);
        var b:Array = trackPoint(sl, 0.60);
        var reports:int = st.slReports;
        touchAt(TouchEvent.TOUCH_BEGIN, 2, a[0], a[1]);
        touchAt(TouchEvent.TOUCH_MOVE, 2, b[0], b[1]);
        touchAt(TouchEvent.TOUCH_END, 2, b[0], b[1]);
        expect(near(st.sl, 0.60),
            "a drag from 25% to 60% left the slider at " + st.sl);
        expect(st.slReports > reports, "the drag reported no value change");
    }
    setTimeout(phaseRange, 250);
}

// ---- phase 3: the range slider picks the NEARER thumb ----------------------
//
// With x reported as 0 both thumbs are at distance 0 from the press and the LOW one
// wins by the tie-break -- which happens to be right here, so the assertion that
// actually pins the conversion is the VALUE: 0.10, not 0.
function phaseRange():void
{
    stageMark("range press");
    var rs:UiNode = app.findByKey("rs");
    expect(rs != null, "the range slider is missing");
    if (rs != null)
    {
        var p:Array = trackPoint(rs, 0.10);
        touchAt(TouchEvent.TOUCH_BEGIN, 3, p[0], p[1]);
        touchAt(TouchEvent.TOUCH_END, 3, p[0], p[1]);
        expect(near(st.lo, 0.10),
            "a touch at 10% left the low thumb at " + st.lo);
        expect(near(st.hi, 0.80),
            "the high thumb moved to " + st.hi + " on a press at 10%");
        expect(st.rsReports == 1,
            "the press reported " + st.rsReports + " range changes, not 1");
    }
    setTimeout(phaseListLabel, 250);
}

// ---- phase 4: a tap on a row's LABEL selects that row ----------------------
//
// The pick is asserted FIRST: if the label were not the target, the rest of the phase
// would be measuring the list's own backing and would pass without `localPointOf`.
function phaseListLabel():void
{
    stageMark("list label");
    var t1:UiNode = app.findByKey("t1");
    expect(t1 != null, "row 1's label is missing");
    if (t1 != null)
    {
        var p:Array = centerOf(t1);
        var picked:UiNode = app.pickAt(p[0], p[1]);
        expect(picked == t1,
            "the pick over row 1's label is " + nameOf(picked)
            + " -- the probe would not be testing a CHILD target");
        touchAt(TouchEvent.TOUCH_BEGIN, 4, p[0], p[1]);
        touchAt(TouchEvent.TOUCH_END, 4, p[0], p[1]);
        expect(st.row == 1, "a tap on row 1's LABEL selected row " + st.row);
    }
    setTimeout(phaseListBadge, 250);
}

// ---- phase 5: a tap on a row's BADGE selects that row ----------------------
//
// A second child kind (a painted shape, not a text field) at the other end of the row,
// so the conversion cannot be right for one child geometry by luck.
function phaseListBadge():void
{
    stageMark("list badge");
    var b0:UiNode = app.findByKey("b0");
    expect(b0 != null, "row 0's badge is missing");
    if (b0 != null)
    {
        var p:Array = centerOf(b0);
        var picked:UiNode = app.pickAt(p[0], p[1]);
        expect(picked == b0,
            "the pick over row 0's badge is " + nameOf(picked)
            + " -- the probe would not be testing a CHILD target");
        touchAt(TouchEvent.TOUCH_BEGIN, 5, p[0], p[1]);
        touchAt(TouchEvent.TOUCH_END, 5, p[0], p[1]);
        expect(st.row == 0, "a tap on row 0's BADGE selected row " + st.row);
        expect(st.rowReports == 2,
            "the two taps reported " + st.rowReports + " selections, not 2");
    }
    setTimeout(phaseMouse, 250);
}

// ---- phase 6: the REAL mouse arm -------------------------------------------
//
// A real engine press carries stageX/stageY AND a target-relative pair, so the same
// helper must land on the same value through a completely different event. The press
// is repeated to leave the slider where the hand-computed pixels expect it (60%).
function phaseMouse():void
{
    stageMark("real mouse");
    app.setHasHover(true);   // a desktop: hover exists again
    var sl:UiNode = app.findByKey("sl");
    expect(sl != null, "the slider is missing");
    if (sl != null)
    {
        var p:Array = trackPoint(sl, 0.25);
        stage.dispatchMouse(p[0], p[1], "mouseMove");
        stage.dispatchMouse(p[0], p[1], "mouseDown");
        stage.dispatchMouse(p[0], p[1], "mouseUp");
        expect(near(st.sl, 0.25),
            "a REAL mouse press at 25% left the slider at " + st.sl);

        var q:Array = trackPoint(sl, 0.60);
        stage.dispatchMouse(q[0], q[1], "mouseDown");
        stage.dispatchMouse(q[0], q[1], "mouseUp");
        expect(near(st.sl, 0.60),
            "the slider did not return to 60% for the screenshot (" + st.sl + ")");
    }
    // Park the pointer off the control: a hovered slider tints its groove, and the
    // pixel expectations below are written for the resting colour.
    stage.dispatchMouse(5, 290, "mouseMove");
    setTimeout(finish, 300);
}

function finish():void
{
    writeText(OUT + ".step", "finish (" + checks + " checks)\n");
    writeText(OUT + ".rects.txt",
        "root " + rectOf(app.findByKey("root")) + "\n"
        + "sl " + rectOf(app.findByKey("sl")) + "\n"
        + "rs " + rectOf(app.findByKey("rs")) + "\n"
        + "list " + rectOf(app.findByKey("list")) + "\n"
        + "r0 " + rectOf(app.findByKey("r0")) + "\n"
        + "r1 " + rectOf(app.findByKey("r1")) + "\n"
        + "r2 " + rectOf(app.findByKey("r2")) + "\n");
    var bd:BitmapData = new BitmapData(W, H, true, 0xFF000000);
    bd.draw(stage);
    writeBmp(OUT + ".bmp", bd);
    writeText(OUT + ".done", failures == "" ? "PASS" : "FAIL " + failures);
}

// ---- helpers ---------------------------------------------------------------

// One synthesized touch event. `localX/localY` are ROOT coordinates here -- the
// convention the router documents, and the only one available while the library has no
// platform that would target the event for us.
function touchAt(type:String, id:int, x:Number, y:Number):void
{
    try
    {
        stage.dispatchEvent(new TouchEvent(type, true, false, id, true, x, y, 1, 1, 0.5));
    }
    catch (err:Error)
    {
        failures = failures + type + " at (" + x + "," + y + ") threw " + err.name + ": " + err.message + "; ";
    }
}

// The point at fraction `f` of a slider / range-slider track. Both widgets paint the
// track across the node's full width with its top at `absH - 12` and a height of 8, so
// `absH - 8` is its middle -- and `f` of the width is the value `f`.
function trackPoint(n:UiNode, f:Number):Array
{
    return [n.absX + n.absW * f, n.absY + n.absH - 8];
}

function centerOf(n:UiNode):Array
{
    return [n.absX + n.absW / 2, n.absY + n.absH / 2];
}

function near(a:Number, b:Number):Boolean
{
    var d:Number = a - b;
    if (d < 0) d = -d;
    return d < 0.001;
}

function nameOf(n:UiNode):String
{
    if (n == null) return "<none>";
    var k:String = (n.key == null) ? "" : String(n.key);
    return n.kind + "[" + k + "]";
}

function expect(ok:Boolean, msg:String):void
{
    checks = checks + 1;
    if (!ok) failures = failures + msg + "; ";
}

function rectOf(n:UiNode):String
{
    if (n == null) return "MISSING";
    return n.absX + "," + n.absY + "," + n.absW + "," + n.absH;
}

// The stage survives in `<name>.step`, never in `.done`: tools/probe.cjs only prints the
// breadcrumb when the verdict never arrived.
function stageMark(label:String):void
{
    writeText(OUT + ".step", label + "\n");
}

function writeText(path:String, t:String):void
{
    var f:File = File.applicationDirectory.resolvePath(path);
    var fs:FileStream = new FileStream();
    fs.open(f, FileMode.WRITE);
    fs.writeUTFBytes(t);
    fs.close();
}

// 32-bit bottom-up BMP written by hand (this runtime has BitmapData but no PNG encoder).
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
    var y:int;
    var x:int;
    for (y = h - 1; y >= 0; y--)
    {
        for (x = 0; x < w; x++)
        {
            var i:int = (y * w + x) * 4;
            ba.writeByte(px[i + 3]);
            ba.writeByte(px[i + 2]);
            ba.writeByte(px[i + 1]);
            ba.writeByte(px[i]);
        }
    }
    var f:File = File.applicationDirectory.resolvePath(path);
    var fs:FileStream = new FileStream();
    fs.open(f, FileMode.WRITE);
    fs.writeBytes(ba, 0, 0);
    fs.close();
}
