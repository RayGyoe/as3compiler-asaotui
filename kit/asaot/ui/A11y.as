// asaot.ui.A11y -- the MSAA vocabulary and the semantics every UiNode exposes.
//
// WHY A SEPARATE CLASS
// --------------------
// `flash.accessibility.AccessibilityImplementation` is, by AIR's own reference,
// "a subset of the IAccessible interface": its twelve methods answer in MSAA's
// vocabulary (a role is an Object Role Constant, a state is a bitfield of Object
// State Constants, a selection is SELFLAG_*). Those numbers are WINDOWS API
// constants, not AS3 ones -- AS3 has no class for them -- so the table has to
// live somewhere, and it has to be the one place both the implementation and any
// future platform bridge read.
//
// THE CONSTANTS ARE NOT GUESSED
// -----------------------------
// Every value below is transcribed from the Windows SDK header `oleacc.h`
// (10.0.22621.0, um/oleacc.h). AIR's own "AccessibilityImplementation Constants"
// appendix on airsdk.dev is a dead link (404), so the SDK is the authority; the
// values are ABI constants and cannot drift.
//
// TWO STATES ARE DELIBERATELY NEVER REPORTED
// ------------------------------------------
// AIR's reference says of get_accState: "You should not need to track or report
// the STATE_SYSTEM_FOCUSABLE or STATE_SYSTEM_FOCUSED states. Flash Player handles
// these states automatically." A host that also reported them would make a screen
// reader see two sources of truth for focus, so `stateOf` omits both even though
// this kit DOES know which node is focused (UiApp.focusedNode) -- that knowledge
// is what `get_accFocus` and `accSelect` are for.
//
// UNKNOWN ROLES ARE NEVER SILENT
// ------------------------------
// A role string with no MSAA counterpart is recorded in `unknownRoles()` and
// answered as ROLE_SYSTEM_CLIENT -- the same contract I18n uses for a missing
// catalog key (`[[key]]` + a list a probe asserts is empty). A screen reader
// reading a wrong role is worse than one reading a generic one, and a probe that
// can fail on it is what keeps the mapping table honest as kinds are added.
package asaot.ui
{
    import flash.geom.Rectangle;

    public final class A11y
    {
        // ---- Object Role Constants (oleacc.h) ----------------------------
        public static const ROLE_SYSTEM_TITLEBAR:uint = 1;
        public static const ROLE_SYSTEM_MENUBAR:uint = 2;
        public static const ROLE_SYSTEM_SCROLLBAR:uint = 3;
        public static const ROLE_SYSTEM_GRIP:uint = 4;
        public static const ROLE_SYSTEM_SOUND:uint = 5;
        public static const ROLE_SYSTEM_CURSOR:uint = 6;
        public static const ROLE_SYSTEM_CARET:uint = 7;
        public static const ROLE_SYSTEM_ALERT:uint = 8;
        public static const ROLE_SYSTEM_WINDOW:uint = 9;
        public static const ROLE_SYSTEM_CLIENT:uint = 10;
        public static const ROLE_SYSTEM_MENUPOPUP:uint = 11;
        public static const ROLE_SYSTEM_MENUITEM:uint = 12;
        public static const ROLE_SYSTEM_TOOLTIP:uint = 13;
        public static const ROLE_SYSTEM_APPLICATION:uint = 14;
        public static const ROLE_SYSTEM_DOCUMENT:uint = 15;
        public static const ROLE_SYSTEM_PANE:uint = 16;
        public static const ROLE_SYSTEM_CHART:uint = 17;
        public static const ROLE_SYSTEM_DIALOG:uint = 18;
        public static const ROLE_SYSTEM_BORDER:uint = 19;
        public static const ROLE_SYSTEM_GROUPING:uint = 20;
        public static const ROLE_SYSTEM_SEPARATOR:uint = 21;
        public static const ROLE_SYSTEM_TOOLBAR:uint = 22;
        public static const ROLE_SYSTEM_STATUSBAR:uint = 23;
        public static const ROLE_SYSTEM_TABLE:uint = 24;
        public static const ROLE_SYSTEM_COLUMNHEADER:uint = 25;
        public static const ROLE_SYSTEM_ROWHEADER:uint = 26;
        public static const ROLE_SYSTEM_COLUMN:uint = 27;
        public static const ROLE_SYSTEM_ROW:uint = 28;
        public static const ROLE_SYSTEM_CELL:uint = 29;
        public static const ROLE_SYSTEM_LINK:uint = 30;
        public static const ROLE_SYSTEM_HELPBALLOON:uint = 31;
        public static const ROLE_SYSTEM_CHARACTER:uint = 32;
        public static const ROLE_SYSTEM_LIST:uint = 33;
        public static const ROLE_SYSTEM_LISTITEM:uint = 34;
        public static const ROLE_SYSTEM_OUTLINE:uint = 35;
        public static const ROLE_SYSTEM_OUTLINEITEM:uint = 36;
        public static const ROLE_SYSTEM_PAGETAB:uint = 37;
        public static const ROLE_SYSTEM_PROPERTYPAGE:uint = 38;
        public static const ROLE_SYSTEM_INDICATOR:uint = 39;
        public static const ROLE_SYSTEM_GRAPHIC:uint = 40;
        public static const ROLE_SYSTEM_STATICTEXT:uint = 41;
        public static const ROLE_SYSTEM_TEXT:uint = 42;
        public static const ROLE_SYSTEM_PUSHBUTTON:uint = 43;
        public static const ROLE_SYSTEM_CHECKBUTTON:uint = 44;
        public static const ROLE_SYSTEM_RADIOBUTTON:uint = 45;
        public static const ROLE_SYSTEM_COMBOBOX:uint = 46;
        public static const ROLE_SYSTEM_DROPLIST:uint = 47;
        public static const ROLE_SYSTEM_PROGRESSBAR:uint = 48;
        public static const ROLE_SYSTEM_DIAL:uint = 49;
        public static const ROLE_SYSTEM_HOTKEYFIELD:uint = 50;
        public static const ROLE_SYSTEM_SLIDER:uint = 51;
        public static const ROLE_SYSTEM_SPINBUTTON:uint = 52;
        public static const ROLE_SYSTEM_DIAGRAM:uint = 53;
        public static const ROLE_SYSTEM_ANIMATION:uint = 54;
        public static const ROLE_SYSTEM_EQUATION:uint = 55;
        public static const ROLE_SYSTEM_BUTTONDROPDOWN:uint = 56;
        public static const ROLE_SYSTEM_BUTTONMENU:uint = 57;
        public static const ROLE_SYSTEM_BUTTONDROPDOWNGRID:uint = 58;
        public static const ROLE_SYSTEM_WHITESPACE:uint = 59;
        public static const ROLE_SYSTEM_PAGETABLIST:uint = 60;
        public static const ROLE_SYSTEM_CLOCK:uint = 61;
        public static const ROLE_SYSTEM_SPLITBUTTON:uint = 62;
        public static const ROLE_SYSTEM_IPADDRESS:uint = 63;
        public static const ROLE_SYSTEM_OUTLINEBUTTON:uint = 64;

        // ---- Object State Constants (oleacc.h) ---------------------------
        public static const STATE_SYSTEM_NORMAL:uint = 0;
        public static const STATE_SYSTEM_UNAVAILABLE:uint = 0x1;
        public static const STATE_SYSTEM_SELECTED:uint = 0x2;
        public static const STATE_SYSTEM_FOCUSED:uint = 0x4;
        public static const STATE_SYSTEM_PRESSED:uint = 0x8;
        public static const STATE_SYSTEM_CHECKED:uint = 0x10;
        public static const STATE_SYSTEM_MIXED:uint = 0x20;
        public static const STATE_SYSTEM_READONLY:uint = 0x40;
        public static const STATE_SYSTEM_HOTTRACKED:uint = 0x80;
        public static const STATE_SYSTEM_DEFAULT:uint = 0x100;
        public static const STATE_SYSTEM_EXPANDED:uint = 0x200;
        public static const STATE_SYSTEM_COLLAPSED:uint = 0x400;
        public static const STATE_SYSTEM_BUSY:uint = 0x800;
        public static const STATE_SYSTEM_FLOATING:uint = 0x1000;
        public static const STATE_SYSTEM_MARQUEED:uint = 0x2000;
        public static const STATE_SYSTEM_ANIMATED:uint = 0x4000;
        public static const STATE_SYSTEM_INVISIBLE:uint = 0x8000;
        public static const STATE_SYSTEM_OFFSCREEN:uint = 0x10000;
        public static const STATE_SYSTEM_SIZEABLE:uint = 0x20000;
        public static const STATE_SYSTEM_MOVEABLE:uint = 0x40000;
        public static const STATE_SYSTEM_SELFVOICING:uint = 0x80000;
        public static const STATE_SYSTEM_FOCUSABLE:uint = 0x100000;
        public static const STATE_SYSTEM_SELECTABLE:uint = 0x200000;
        public static const STATE_SYSTEM_LINKED:uint = 0x400000;
        public static const STATE_SYSTEM_TRAVERSED:uint = 0x800000;
        public static const STATE_SYSTEM_MULTISELECTABLE:uint = 0x1000000;
        public static const STATE_SYSTEM_EXTSELECTABLE:uint = 0x2000000;
        public static const STATE_SYSTEM_ALERT_LOW:uint = 0x4000000;
        public static const STATE_SYSTEM_ALERT_MEDIUM:uint = 0x8000000;
        public static const STATE_SYSTEM_ALERT_HIGH:uint = 0x10000000;
        public static const STATE_SYSTEM_PROTECTED:uint = 0x20000000;
        public static const STATE_SYSTEM_HASPOPUP:uint = 0x40000000;

        // ---- Selection Flags (oleacc.h) ----------------------------------
        // Read the SDK, not memory: TAKEFOCUS is 0x1 and TAKESELECTION is 0x2.
        // The order is easy to invert from recollection and a screen reader's
        // "take focus" would then silently become "select".
        public static const SELFLAG_NONE:uint = 0;
        public static const SELFLAG_TAKEFOCUS:uint = 0x1;
        public static const SELFLAG_TAKESELECTION:uint = 0x2;
        public static const SELFLAG_EXTENDSELECTION:uint = 0x4;
        public static const SELFLAG_ADDSELECTION:uint = 0x8;
        public static const SELFLAG_REMOVESELECTION:uint = 0x10;

        // role string -> MSAA role. Built once; a lookup is one hash probe and
        // allocates nothing.
        private static var _roles:Object;
        private static var _unknown:Object;
        private static var _unknownList:Array;

        private static function ensure():void
        {
            if (_roles != null) return;
            _roles = {};
            _unknown = {};
            _unknownList = [];
            // 1:1 counterparts -- MSAA has an exact role for each of these.
            _roles["button"] = ROLE_SYSTEM_PUSHBUTTON;
            _roles["checkBox"] = ROLE_SYSTEM_CHECKBUTTON;
            _roles["radio"] = ROLE_SYSTEM_RADIOBUTTON;
            _roles["combobox"] = ROLE_SYSTEM_COMBOBOX;
            _roles["slider"] = ROLE_SYSTEM_SLIDER;
            _roles["spinButton"] = ROLE_SYSTEM_SPINBUTTON;
            _roles["progressbar"] = ROLE_SYSTEM_PROGRESSBAR;
            _roles["textField"] = ROLE_SYSTEM_TEXT;
            _roles["textArea"] = ROLE_SYSTEM_TEXT;
            _roles["text"] = ROLE_SYSTEM_STATICTEXT;
            _roles["img"] = ROLE_SYSTEM_GRAPHIC;
            _roles["link"] = ROLE_SYSTEM_LINK;
            _roles["separator"] = ROLE_SYSTEM_SEPARATOR;
            _roles["group"] = ROLE_SYSTEM_GROUPING;
            _roles["dialog"] = ROLE_SYSTEM_DIALOG;
            _roles["status"] = ROLE_SYSTEM_STATUSBAR;
            _roles["list"] = ROLE_SYSTEM_LIST;
            _roles["tablist"] = ROLE_SYSTEM_PAGETABLIST;
            _roles["tab"] = ROLE_SYSTEM_PAGETAB;
            _roles["table"] = ROLE_SYSTEM_TABLE;
            _roles["tree"] = ROLE_SYSTEM_OUTLINE;
            _roles["menu"] = ROLE_SYSTEM_MENUPOPUP;
            _roles["tooltip"] = ROLE_SYSTEM_TOOLTIP;
            // NO MSAA COUNTERPART. Three ARIA roles this kit uses have none:
            //   switch     -> CHECKBUTTON. A switch is a two-state toggle and
            //                 MSAA's only two-state role is the check button;
            //                 the on/off reading comes from STATE_SYSTEM_CHECKED.
            //   banner     -> PANE. A landmark with no MSAA role; PANE is the
            //                 generic container role, which is what a banner is
            //                 to a screen reader.
            //   navigation -> PANE, same reasoning.
            // These are deliberate choices, not omissions -- see unknownRoles(),
            // which stays EMPTY because they are mapped, not fallen through.
            _roles["switch"] = ROLE_SYSTEM_CHECKBUTTON;
            _roles["banner"] = ROLE_SYSTEM_PANE;
            _roles["navigation"] = ROLE_SYSTEM_PANE;
        }

        // The MSAA role for a kit role string. An unmapped role is recorded (so a
        // probe can fail on it) and answered as ROLE_SYSTEM_CLIENT.
        public static function roleOf(role:String):uint
        {
            ensure();
            if (role == null) return ROLE_SYSTEM_CLIENT;
            var r:uint = _roles[role];
            if (r != 0) return r;
            if (_unknown[role] == null)
            {
                _unknown[role] = true;
                _unknownList.push(role);
            }
            return ROLE_SYSTEM_CLIENT;
        }

        // Role strings that reached roleOf with no mapping. A probe asserts this
        // is empty after exercising the whole widget set.
        public static function unknownRoles():Array
        {
            ensure();
            return _unknownList;
        }

        public static function resetUnknownRoles():void
        {
            ensure();
            _unknown = {};
            _unknownList = [];
        }

        // The MSAA state bitfield. Only bits this kit has EVIDENCE for are set:
        // a state invented to fill a gap is a lie a screen reader repeats.
        //   UNAVAILABLE -- inert() walks the parent chain, so a disabled card
        //                  disables everything inside it (Element.disabled).
        //   CHECKED     -- UiNode.checked is the checkbox/radio/switch payload.
        //   PRESSED     -- the transient press state every control already has.
        //   INVISIBLE   -- `visible` is the Element flag (CSS visibility:hidden),
        //                  so a hidden node still OCCUPIES its layout box and is
        //                  reported rather than dropped from the tree.
        // FOCUSABLE / FOCUSED are omitted on purpose (see the class comment).
        public static function stateOf(n:UiNode):uint
        {
            if (n == null) return STATE_SYSTEM_NORMAL;
            var s:uint = STATE_SYSTEM_NORMAL;
            if (n.inert()) s |= STATE_SYSTEM_UNAVAILABLE;
            if (n.checked) s |= STATE_SYSTEM_CHECKED;
            if (n.state != null && n.state.pressed != 0) s |= STATE_SYSTEM_PRESSED;
            if (!n.visible) s |= STATE_SYSTEM_INVISIBLE;
            return s;
        }

        // The author-assigned name. AIR's reference splits this into three cases
        // and the one that applies here is "author-assigned name within
        // component": a control's own label IS its name. null means "no name",
        // which lets the host fall back to AccessibilityProperties.name -- the
        // same string UiNode.applyPayload writes there, so the two cannot
        // disagree.
        public static function nameOf(n:UiNode):String
        {
            if (n == null) return null;
            if (n.ariaName != null && n.ariaName != "") return n.ariaName;
            if (n.label != null && n.label != "") return n.label;
            if (n.textContent != null && n.textContent != "") return n.textContent;
            return null;
        }

        // The runtime value, or null where the control has no value concept.
        // AIR is explicit that "some UI elements that have an apparent 'value'
        // actually expose this value by different means" (a check box's state,
        // a list box's selection), so returning null is a real answer.
        public static function valueOf(n:UiNode):String
        {
            if (n == null) return null;
            if (n.ariaValue != null) return String(n.ariaValue);
            if (n.value != null && n.value != "") return n.value;
            return null;
        }

        // MSAA's default-action string. AIR's reference names exactly one: "the
        // default action string for a Button component is 'Press.'" Everything
        // that behaves like a button therefore answers "Press"; a role whose
        // string MSAA does not fix (a link's "Jump", say) answers null rather
        // than a guess -- returning null is what tells the host there is no
        // default action to offer.
        public static function defaultActionOf(n:UiNode):String
        {
            if (n == null || n.role == null) return null;
            var r:String = n.role;
            if (r == "button" || r == "checkBox" || r == "radio" || r == "switch"
                || r == "tab" || r == "menu") return "Press";
            return null;
        }

        // A node's rectangle in the coordinate space of `origin` -- the component
        // whose AccessibilityImplementation is answering. AIR's accLocation wants
        // Stage pixels RELATIVE TO THAT COMPONENT, so the subtraction is the
        // contract, not a convenience.
        //
        // VISUAL, not layout: visualX/visualY subtract the accumulated scrollRect
        // slide of the ancestors (UiNode's own comment explains why a scrolled
        // pane's children keep their layout box while the pixels move). A screen
        // reader highlights where the user SEES the control, so the layout rect
        // would point at the wrong place for anything inside a scroll view.
        public static function rectOf(n:UiNode, origin:UiNode):Rectangle
        {
            if (n == null) return null;
            var ox:Number = origin == null ? 0 : origin.visualX();
            var oy:Number = origin == null ? 0 : origin.visualY();
            return new Rectangle(n.visualX() - ox, n.visualY() - oy, n.absW, n.absH);
        }
    }
}
