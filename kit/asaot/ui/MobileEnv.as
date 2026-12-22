// asaot.ui.MobileEnv -- the Env a PHONE shell declares (MOBILE.md 6.3 "移动端实现").
//
// WHY THIS EXISTS
// ---------------
// DesktopEnv is the honest floor for a window with a mouse: no notch, hover always.
// A phone is the opposite of every one of those answers, and the kit's rule is that
// platform facts arrive through ONE interface and are consumed in ONE place -- so a
// phone build needs a second implementation rather than `if (isPhone)` scattered
// through the kinds. `Env.as` said this class had to exist ("an iOS/Android shell
// overrides the VALUES and leaves the shape alone"); this is it.
//
// WHAT IS A DECLARATION AND WHAT IS A MEASUREMENT
// -----------------------------------------------
// The split matters, because the tempting mistake here is to answer a number the
// runtime cannot actually produce and let the layout believe it:
//
//   * `hasTouch`  -> TRUE, and this is a DECLARATION by the shell, not a reading.
//                    `Capabilities.touchscreenType` is a hardcoded string in this
//                    runtime (see DesktopEnv's note), so it cannot be consulted for
//                    the truth -- the shell says so because it is the shell that
//                    wired the touch source. A build whose backend dispatches no
//                    touch must NOT construct this class.
//   * `hasHover`  -> FALSE. A finger cannot hover, and this is the value with teeth:
//                    `UiApp.setHasHover` is the single verdict behind every `hover`
//                    branch in the kit, so one false here retires all of them.
//   * `locale`    -> Capabilities.language. Real, same as DesktopEnv.
//   * `pixelRatio`-> the CONSTRUCTOR ARGUMENT, exactly as on DesktopEnv. The
//                    runtime now exposes a real scale -- `Screen.contentsScaleFactor`
//                    (AIR 50.0: `UIScreen.scale` on iOS, `NSScreen.backingScaleFactor`
//                    on macOS, `window.devicePixelRatio` on web) -- so a shell that
//                    wants the truth passes what it read, and one that does not
//                    measure still gets 1. Never derived from screenDPI (a
//                    fabricated number).
//   * `safeArea`  -> the CONSTRUCTOR ARGUMENTS, defaulting to ALL ZEROS. This is the
//                    one that is easy to get wrong in the other direction. The
//                    runtime now bridges the real insets -- `Screen.safeArea`
//                    (AIR 50.0: UIKit `safeAreaInsets` on iOS, `NSScreen.
//                    safeAreaInsets` on macOS) -- so a shell that measures passes
//                    what it read; the phone demo folds `Screen.mainScreen.safeArea`
//                    against `bounds` and hands the four insets in. The DEFAULT
//                    stays ZERO because the default is what a shell that has NOT
//                    measured must answer, and a modern iPhone's (47, 0, 34, 0)
//                    copied in as a plausible guess is worse than none: a layout
//                    that believes a fabricated inset pads for a notch that is not
//                    there, on every device, silently.
//   * `keyboardRect` / `reduceMotion` / `appState` / `isDark` -> EnvBase defaults
//                    (no soft keyboard wired, no system preference exposed).
//
// So this class is a declaration of what a phone shell KNOWS, with the values it
// cannot know left at the neutral answer rather than guessed. The writers stay on
// EnvBase: a shell that learns an inset later (a rotation, a keyboard) calls
// `setSafeArea` and the kit reflows at the next frame boundary.
package asaot.ui
{
    import flash.system.Capabilities;

    public class MobileEnv extends EnvBase
    {
        // `pixelRatio` defaults to 1 and the insets to 0 for the reason above: the
        // neutral answer is the honest one until a shell measures. Pass real numbers
        // only from a shell that actually has them.
        public function MobileEnv(pixelRatio:Number = 1,
                                  safeTop:Number = 0, safeRight:Number = 0,
                                  safeBottom:Number = 0, safeLeft:Number = 0)
        {
            super();
            this._pixelRatio = pixelRatio;
            // Through the writer, not a direct field write, so there is one place
            // that folds insets (and the compare-before-notify is a no-op here --
            // nothing has subscribed yet at construction time).
            this.setSafeArea(safeTop, safeRight, safeBottom, safeLeft);
            this._hasTouch = true;
            this._hasHover = false;
            this._locale = Capabilities.language;
        }
    }
}
