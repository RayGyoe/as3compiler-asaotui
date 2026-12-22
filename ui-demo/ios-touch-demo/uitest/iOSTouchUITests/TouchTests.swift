import Foundation
import XCTest

// Drives REAL UIKit touches into ui-demo/ios-touch-demo (XCUITest -- a real finger
// path, not `Stage.dispatchTouch`, which pushes synthetic SDL_FINGER events into the
// same SDL queue).
//
// The plan comes from `Plan.swift`, which `run-ios.cjs --xcuitest` GENERATES from the
// app's own aim points (the app writes them to its Documents once its layout has
// settled, and the host pulls them back). Hardcoding coordinates here would pin one
// device's layout; passing them through the environment does not work, because
// xcodebuild does not hand the caller's environment to the UI-test process.
//
// The steps are ORDERED because the app has tabs: a drag aimed at the Home page's
// scroller only means anything while Home is the active page.
//
// WHY launch() AND NOT activate(): a process started by `devicectl device process
// launch` has no accessibility server for XCTest ("Error getting main window
// kAXErrorServerNotFound"), so the runner has to be the one that starts the app.
// The price is that launch() detaches the console -- which is why the app records
// what it received into its own Documents instead of relying on stdout.
final class TouchTests: XCTestCase {

    private struct Step {
        let kind: String
        let a: (Double, Double)?
        let b: (Double, Double)?
    }

    private func parsePlan(_ raw: [String]) -> [Step] {
        func point(_ s: Substring) -> (Double, Double)? {
            let xy = s.split(separator: ",")
            guard xy.count == 2,
                  let x = Double(xy[0].trimmingCharacters(in: .whitespaces)),
                  let y = Double(xy[1].trimmingCharacters(in: .whitespaces)) else { return nil }
            return (x, y)
        }
        return raw.compactMap { item in
            let parts = item.split(separator: ":", maxSplits: 1, omittingEmptySubsequences: false)
            let kind = String(parts[0]).trimmingCharacters(in: .whitespaces)
            let arg = parts.count > 1 ? parts[1] : ""
            if kind == "tap" {
                guard let p = point(arg) else { return nil }
                return Step(kind: "tap", a: p, b: nil)
            }
            if kind == "drag" {
                let xy = arg.split(separator: ",")
                guard xy.count == 4,
                      let x1 = Double(xy[0]), let y1 = Double(xy[1]),
                      let x2 = Double(xy[2]), let y2 = Double(xy[3]) else { return nil }
                return Step(kind: "drag", a: (x1, y1), b: (x2, y2))
            }
            if kind == "twofinger" { return Step(kind: "twofinger", a: nil, b: nil) }
            print("UITEST: unknown step '\(item)' -- SKIPPED")
            return nil
        }
    }

    @MainActor
    func testRealTouches() throws {
        let bundleId = TouchPlan.bundleId
        let settleMs = TouchPlan.settleMs
        let plan = parsePlan(TouchPlan.steps)

        let app = XCUIApplication(bundleIdentifier: bundleId)
        app.launch()
        XCTAssertTrue(app.wait(for: .runningForeground, timeout: 30),
                      "app \(bundleId) never reached the foreground")
        // The AS3 program starts from -sceneDidBecomeActive: and boots Skia and the
        // stage afterwards; a gesture sent before its listeners exist is dispatched to
        // nobody and would read as a dropped event.
        usleep(useconds_t(settleMs) * 1000)

        let f = app.frame
        print("UITEST: app frame = \(f.width)x\(f.height) bundle=\(bundleId) steps=\(plan.count)")
        for (i, w) in app.windows.allElementsBoundByIndex.enumerated() {
            print("UITEST: window[\(i)] frame=(\(w.frame.origin.x),\(w.frame.origin.y),\(w.frame.width),\(w.frame.height)) hittable=\(w.isHittable)")
        }

        func coord(_ x: Double, _ y: Double) -> XCUICoordinate {
            app.coordinate(withNormalizedOffset: CGVector(dx: x / f.width, dy: y / f.height))
        }

        for (i, step) in plan.enumerated() {
            switch step.kind {
            case "tap":
                let p = step.a!
                print("UITEST: step\(i + 1) tap (\(p.0),\(p.1))")
                coord(p.0, p.1).tap()
                usleep(700_000)
            case "drag":
                let a = step.a!, b = step.b!
                print("UITEST: step\(i + 1) drag (\(a.0),\(a.1)) -> (\(b.0),\(b.1))")
                coord(a.0, a.1).press(forDuration: 0.3, thenDragTo: coord(b.0, b.1))
                usleep(900_000)
            default:
                // Multi-touch lives on XCUIElement, not on XCUICoordinate: tap the
                // window that can actually be hit (the app owns a second, hidden one).
                let hittable = app.windows.allElementsBoundByIndex.first { $0.isHittable }
                if let w = hittable {
                    print("UITEST: step\(i + 1) two-finger tap on window (\(w.frame.width),\(w.frame.height))")
                    w.twoFingerTap()
                    usleep(900_000)
                } else {
                    print("UITEST: step\(i + 1) NO hittable window -- two-finger tap SKIPPED")
                }
            }
        }

        print("UITEST: gestures done (steps=\(plan.count))")
    }
}
