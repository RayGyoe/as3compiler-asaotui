package iostouch {
  import asaot.ui.*;
  import asaot.ui.style.*;

  // The phone skeleton: appBar on top, a navStack of pages in the middle, a tabBar
  // at the bottom -- the three pieces MOBILE.md C1/C2/C3 landed, which no desktop
  // demo composes together because a desktop window has no back stack.
  //
  // The bar's `safeArea: "top"` is what a real phone needs (the notch). The compiler
  // now bridges the real insets (Screen.safeArea), so on a notched device the opt
  // PADS: the bar grows by the inset and the middle column has to shrink to match --
  // hence navHeight() below. With honest zeros (a device with no notch) it folds to
  // nothing and the row starts at the top, exactly as before.
  public class TouchView extends View {
    private var host:Main;

    // The root's size is DERIVED, not remembered: on iOS the stage IS the screen
    // (compiler G57), so a 440x956 phone must lay out for 440x956. The hardcoded
    // 402x874 this used to carry left the right 38pt and the bottom 82pt of such a
    // phone empty even after the compiler started sizing the stage from the screen.
    // Built per render because a `static const` cannot read the host.
    private function rootStyle():StyleRefinement {
      return StyleRefinement.from({
        flexDirection: "column", size: [host.stageW, host.stageH],
        background: 0xF5F5F7, text: { fontSize: 14, color: 0x111827 }
      });
    }
    private static const PAGE:StyleRefinement = StyleRefinement.from({
      flexDirection: "column", flexGrow: 1, padding: 12, gap: 10,
      background: 0xFFFFFF
    });
    // `cornerRadii`, NOT `borderRadius`: `StyleRefinement.from` DROPS a key it does
    // not know, so the radius this demo used to ask for was silently ignored and
    // every box came out square. Same for `borderBottom` below -- a single edge is
    // `borderWidths: [top, right, bottom, left]`.
    private static const BTN:StyleRefinement = StyleRefinement.from({
      size: [pct(1), 44], background: 0x2563EB, cornerRadii: 10
    });
    private static const SW:StyleRefinement = StyleRefinement.from({
      size: [pct(1), 44], background: 0xE5E7EB, cornerRadii: 10
    });
    // `width: pct(1)` is NOT optional here. ScrollViewWidget.measure pins an
    // auto-width scroll view to DEFAULT_W (200pt) with `setPointSize`, so it never
    // takes the column's stretch -- measured on both hosts before this line: the
    // list rendered 200pt wide inside a 378pt column, with its scrollbar parked in
    // the middle of the screen (bar x = viewportX 12 + 200 - thickness 10 = 202).
    // Every existing scrollView probe passes an explicit `size`, so nothing in the
    // kit's own suite covers the auto-width case.
    private static const SV:StyleRefinement = StyleRefinement.from({
      width: pct(1), flexGrow: 1, background: 0xF9FAFB, cornerRadii: 10
    });
    private static const ROW:StyleRefinement = StyleRefinement.from({
      size: [pct(1), 44], background: 0xFFFFFF, borderWidths: [0, 0, 1, 0],
      borderColor: 0xE5E7EB
    });
    private static const STATUS:StyleRefinement = StyleRefinement.from({
      size: [pct(1), auto()], padding: [8, 6], background: 0xEEF2FF, cornerRadii: 8,
      text: { fontSize: 12, color: 0x3730A3 }
    });

    public function TouchView(host:Main) {
      super();
      this.host = host;
    }

    // The stage's height minus both bars at their default barHeight (56) minus
    // whatever `safeArea: "top"` / `"bottom"` fold into them as PADDING. A
    // hardcoded 762 would push the tab bar off the bottom of the screen on a
    // notched device: measured on the iPhone 16 Pro simulator the insets are 62
    // top / 34 bottom, so the column is 874 - (56+62) - (56+34) = 666.
    private function navHeight():Number {
      return host.stageH - (56 + host.safeTop) - (56 + host.safeBottom);
    }

    override public function render():Node {
      var st:Object = host.state;

      var rowNodes:Array = [];
      var data:Array = host.rowsData;
      var i:int = 0;
      while (i < data.length) {
        // A key per row, so the reconciler keeps node identity across a scroll and
        // a re-render (the tour reads row0's position after a drag).
        rowNodes.push(text(String(data[i]), {
          key: "row" + i, style: ROW }));
        i = i + 1;
      }

      var home:Node = column({ key: "home", style: PAGE }, [
        text("phase: " + st.phase + (st.verdict == "" ? "" : ("  |  " + st.verdict)), {
          key: "status", style: STATUS }),
        button({
          key: "btn", label: "Tap me (" + st.clicks + ")", style: BTN,
          onClick: function ():void { host.bump("click"); }
        }),
        toggle("Switch (" + st.toggles + ")", {
          key: "sw", style: SW,
          onChange: function (v:Boolean):void { host.bump("toggle"); }
        }),
        scrollView({ key: "sv", style: SV }, rowNodes)
      ]);

      var detail:Node = column({ key: "detail", style: PAGE }, [
        text("Detail page", { key: "dtitle", style: StyleRefinement.from({
          text: { fontSize: 20, fontWeight: "bold" } }) }),
        text("A second page of the nav stack. Hidden pages stay mounted, so the "
          + "scroller on the first page keeps its offset while this one is shown.", {
          key: "dbody", style: StyleRefinement.from({
            size: [pct(1), auto()], text: { fontSize: 14, color: 0x4B5563 } }) }),
        Widgets.profile()
      ]);

      // The two showcase pages (form controls / status / pickers / disclosure /
      // input, and a contacts list) live in Widgets.as so this file stays the phone
      // SKELETON: appBar + navStack + tabBar, plus the touch-basics page the tour
      // drives.
      var controls:Node = Widgets.controls(host);
      var people:Node = Widgets.people(host);

      return column({ key: "root", style: rootStyle() }, [
        appBar({ key: "bar", safeArea: "top", title: "asaot.ui touch" }),
        // The stack needs a size OF ITS OWN (NavStackNode's header says so, and the
        // navstack probe passes an explicit one): a page is an absolute inset-0
        // wrapper, so a stack with no height collapses every page to zero and the
        // bar below slides up over them. The height is DERIVED (navHeight) because
        // the bars' safe-area padding is real on a notched device.
        navStack([home, detail, controls, people], { key: "nav", activeIndex: st.tab,
          style: StyleRefinement.from({ size: [pct(1), navHeight()] }) }),
        tabBar({
          key: "tabs", selectedIndex: st.tab,
          items: [
            { key: "tab0", label: "Home" },
            { key: "tab1", label: "Detail" },
            { key: "tab2", label: "Controls" },
            { key: "tab3", label: "Contacts" }
          ],
          onSelect: function (idx:int):void { host.setTab(idx); }
        })
      ]);
    }
  }
}
