package iostouch {
  import asaot.ui.*;
  import asaot.ui.style.*;

  // The two showcase pages the phone demo gained: a CONTROLS page (form controls,
  // status widgets, pickers, disclosure, text input) and a CONTACTS page (a list of
  // people with avatars and badges). Both are laid out for a phone: one column of
  // cards, and a scroller for whatever does not fit between the two bars.
  //
  // STYLE KEYS ARE THE REAL ONES. `StyleRefinement.from` DROPS a key it does not
  // know, so the `borderRadius` / `borderBottom` this demo used to write were silently
  // ignored -- the corners are `cornerRadii`, and a single edge is
  // `borderWidths: [top, right, bottom, left]`. Everything below uses the real
  // spellings, which is why the cards and rows actually get their radius and hairlines.
  //
  // WHAT THE TOUR TOUCHES: the checkbox, the radio group and the slider live in the
  // top card, OUTSIDE the scroller, so a tap is a plain press (inside a scroller the
  // router delays the press to tell a tap from a scroll). Everything below the fold is
  // shown but not touched by the tour -- see README.
  public class Widgets {
    private static const CARD:StyleRefinement = StyleRefinement.from({
      width: pct(1), padding: 12, gap: 10, background: 0xFFFFFF,
      cornerRadii: 12, border: 1, borderColor: 0xE5E7EB
    });
    private static const ROWGAP:StyleRefinement = StyleRefinement.from({
      width: pct(1), gap: 12, alignItems: "center"
    });
    private static const CAPTION:StyleRefinement = StyleRefinement.from({
      width: pct(1), text: { fontSize: 12, color: 0x6B7280 }
    });
    // A card's own `title` is painted by hand at the content box's top-left, which is
    // exactly where the engine starts the FIRST CHILD -- so a titled card with children
    // draws the title on top of them (CardWidget's header says a top padding clears it;
    // it does not, because the padding moves the title and the children together). That
    // is a KNOWN boundary, registered as such in STATUS.md §3.3 ("已知边界（登记，不修）"),
    // whose documented workaround is exactly this: a real text child for the header.
    private static const HEAD:StyleRefinement = StyleRefinement.from({
      width: pct(1), text: { fontSize: 13, fontWeight: "bold", color: 0x6B7280 }
    });
    private static const SV:StyleRefinement = StyleRefinement.from({
      width: pct(1), flexGrow: 1, gap: 10, background: 0xF9FAFB, cornerRadii: 10
    });
    // A list row paints NO background on purpose: the selection highlight is drawn
    // into the LIST's own shape, which sits BEHIND every row backing, so an opaque row
    // would hide the very thing that says which row is selected.
    private static const PROW:StyleRefinement = StyleRefinement.from({
      width: pct(1), height: 56, padding: [12, 0], gap: 12, alignItems: "center",
      borderWidths: [0, 0, 1, 0], borderColor: 0xE5E7EB
    });
    private static const PNAME:StyleRefinement = StyleRefinement.from({
      text: { fontSize: 14, color: 0x111827 }
    });
    private static const PROLE:StyleRefinement = StyleRefinement.from({
      text: { fontSize: 12, color: 0x6B7280 }
    });
    private static const AVATAR:StyleRefinement = StyleRefinement.from({ size: [36, 36] });
    // The measured height of the three cards inside the Controls scroller (Status +
    // Pickers + Input + two 10pt gaps). A scrollView child needs an explicit height;
    // this one was measured from the laid-out cards, and every card in there is
    // static, so it stays exact.
    private static const CTL_COL_H:Number = 459;
    private static const STACK:StyleRefinement = StyleRefinement.from({ flexGrow: 1, gap: 2 });
    private static const FIELD:StyleRefinement = StyleRefinement.from({
      width: pct(1), height: 40, cornerRadii: 8, border: 1, borderColor: 0xD1D5DB,
      background: 0xFFFFFF
    });

    // ---- the controls page ---------------------------------------------------
    public static function controls(host:Main):Node {
      var st:Object = host.state;

      var form:Node = card({ key: "formCard", style: CARD }, [
        text("Form", { key: "formHead", style: HEAD }),
        checkbox({ key: "cbA", label: "Email me", checked: st.cbA,
          onChange: function (v:Boolean):void { host.setField("cbA", v); } }),
        checkbox({ key: "cbB", label: "Push notifications", checked: st.cbB,
          onChange: function (v:Boolean):void { host.setField("cbB", v); } }),
        row({ key: "planRow", style: ROWGAP }, [
          radio("Monthly", { key: "rA", group: "plan", value: "m",
            selected: st.plan == "m",
            onChange: function (v:Boolean):void { host.setField("plan", "m"); } }),
          radio("Yearly", { key: "rB", group: "plan", value: "y",
            selected: st.plan == "y",
            onChange: function (v:Boolean):void { host.setField("plan", "y"); } }),
          radio("Lifetime", { key: "rC", group: "plan", value: "l",
            selected: st.plan == "l",
            onChange: function (v:Boolean):void { host.setField("plan", "l"); } })
        ]),
        slider("Volume " + int(Number(st.vol) * 100) + "%", { key: "slVol",
          value: st.vol,
          onChange: function (n:Number):void { host.setField("vol", n); } })
      ]);

      var status:Node = card({ key: "statusCard", style: CARD }, [
        text("Status", { key: "statusHead", style: HEAD }),
        progress("Uploading " + int(Number(st.prog) * 100) + "%", { key: "prA",
          value: st.prog }),
        progress("Indexing", { key: "prB", value: 0.9 }),
        row({ key: "badgeRow", style: ROWGAP }, [
          spinner({ key: "sp", diameter: 20 }),
          badge("3", { key: "bgA", tone: "info" }),
          badge("99+", { key: "bgB", tone: "danger" }),
          badge("new", { key: "bgC" })
        ]),
        row({ key: "avatarRow", style: ROWGAP }, [
          avatar("Ada Lovelace", { key: "avA", style: AVATAR }),
          avatar("Grace Hopper", { key: "avB", style: AVATAR, tone: "info" }),
          text("2 people", { key: "avText", style: PROLE })
        ])
      ]);

      var pickers:Node = card({ key: "pickerCard", style: CARD }, [
        text("Pickers", { key: "pickerHead", style: HEAD }),
        row({ key: "chipRow", style: ROWGAP }, [
          chip("design", { key: "chA" }),
          chip("motion", { key: "chB" }),
          chip("i18n", { key: "chC" })
        ]),
        tabs(["Day", "Week", "Month"], { key: "seg", selectedIndex: st.seg,
          style: StyleRefinement.from({ width: pct(1) }),
          onChange: function (i:int):void { host.setField("seg", i); } })
      ]);

      var disclosure:Node = card({ key: "discCard", style: CARD }, [
        text("Disclosure", { key: "discHead", style: HEAD }),
        accordion([
          { title: "General", content: column({ key: "accA" }, [
              text("Stage is the app's space; window is the screen.", {
                key: "accAText", style: CAPTION })
            ]) },
          { title: "Advanced", content: column({ key: "accB" }, [
              text("Safe-area insets are measured.", {
                key: "accBText", style: CAPTION })
            ]) }
        ], { key: "acc", activeIndex: st.acc,
          onToggle: function (i:int):void { host.setField("acc", i); } })
      ]);

      var input:Node = card({ key: "inputCard", style: CARD }, [
        text("Input", { key: "inputHead", style: HEAD }),
        textField({ key: "tf", placeholder: "Search", style: FIELD }),
        numberInput("Quantity", { key: "ni", value: st.qty, min: 0, max: 99, step: 1,
          onChange: function (n:Number):void { host.setField("qty", n); } })
      ]);

      return column({ key: "controls", style: StyleRefinement.from({
        flexDirection: "column", flexGrow: 1, padding: 12, gap: 10,
        background: 0xFFFFFF
      }) }, [
        form,
        // The accordion is the one card whose height CHANGES (a section opens), so it
        // sits OUTSIDE the scroller: a scrollView child must carry an explicit height
        // (a container does not measure itself -- ScrollViewWidget throws otherwise),
        // and a fixed height could not follow a section opening. Everything in the
        // scroller below has a static height, so one measured number is exact.
        disclosure,
        scrollView({ key: "svCtl", style: SV }, [
          column({ key: "ctlCol", style: StyleRefinement.from({
            size: [pct(1), CTL_COL_H], gap: 10
          }) }, [status, pickers, input])
        ])
      ]);
    }

    // ---- the contacts page ---------------------------------------------------
    public static function people(host:Main):Node {
      var st:Object = host.state;
      var data:Array = host.peopleData;
      return column({ key: "peoplePage", style: StyleRefinement.from({
        flexDirection: "column", flexGrow: 1, padding: 12, gap: 10,
        background: 0xFFFFFF
      }) }, [
        text("Contacts", { key: "pTitle", style: StyleRefinement.from({
          width: pct(1), text: { fontSize: 20, fontWeight: "bold" } }) }),
        text("A tap anywhere in a row selects it: the list maps y to a row.", {
          key: "pHint", style: CAPTION }),
        list(data, function (item:Object, i:int):Node {
          return personRow(item, i);
        }, { key: "people", itemHeight: 56, selectedIndex: st.row,
          onSelect: function (i:int):void { host.setField("row", i); },
          style: StyleRefinement.from({
            width: pct(1), cornerRadii: 12, border: 1, borderColor: 0xE5E7EB,
            background: 0xFFFFFF
          }) })
      ]);
    }

    // ---- a profile card the Detail page reuses -------------------------------
    public static function profile():Node {
      return card({ key: "profile", style: CARD }, [
        text("Profile", { key: "profHead", style: HEAD }),
        row({ key: "profRow", style: ROWGAP }, [
          avatar("Ada Lovelace", { key: "dav", style: AVATAR }),
          column({ key: "dcol", style: STACK }, [
            text("Ada Lovelace", { key: "dname", style: PNAME }),
            text("Analytical Engine", { key: "drole", style: PROLE })
          ]),
          badge("12", { key: "dbadge", tone: "info" })
        ]),
        divider({ key: "ddiv" }),
        text("A card is a container: the engine lays its children out, the widget "
          + "only paints the frame and the title.", { key: "dnote", style: CAPTION })
      ]);
    }

    private static function personRow(item:Object, i:int):Node {
      return row({ key: "p" + i, style: PROW }, [
        avatar(String(item.name), { key: "pav" + i, style: AVATAR }),
        column({ key: "pcol" + i, style: STACK }, [
          text(String(item.name), { key: "pname" + i, style: PNAME }),
          text(String(item.role), { key: "prole" + i, style: PROLE })
        ]),
        badge(String(item.tag), { key: "ptag" + i, tone: (i % 2 == 0) ? "info" : "danger" })
      ]);
    }
  }
}
