import Foundation
import FlyingFox
import os
import XCTest

/// Sets the hinge of a foldable iPhone (iPhone Duo) through `XCUIDevice.hinge` (XCUIHinge).
///
/// XCUIHinge ships with the iOS 27.1+ simulator runtime and, on a physical device, with the
/// iOS 27.3 Developer Disk Image (27C47). It is looked up at run time, so the runner still builds
/// with older Xcodes and answers a clear error on a device without a hinge.
///
/// Which display is lit depends on where the hinge comes from (measured on an iPhone19,4 / 27.3):
/// coming from 0, up to 80 degrees keeps the cover display; coming from 180, down to 90 keeps the
/// inner one; a move of up to ~60 degrees keeps whichever display was lit. So a target is reached
/// through its matching end when the hinge starts on the other side, and 1-9 and 171-179 are
/// refused, since the device snaps to the end there.
@MainActor
struct SetHingeAngleHandler: HTTPHandler {
    private let logger = Logger(
        subsystem: Bundle.main.bundleIdentifier!,
        category: String(describing: Self.self)
    )

    func handleRequest(_ request: HTTPRequest) async throws -> HTTPResponse {
        guard let requestBody = try? await JSONDecoder().decode(SetHingeAngleRequest.self, from: request.bodyData) else {
            return AppError(type: .precondition, message: "incorrect request body provided for set hinge angle").httpResponse
        }
        let target = requestBody.angle
        guard target.isFinite, target >= 0, target <= 180 else {
            return AppError(type: .precondition, message: "The hinge angle must be 0 (folded) to 180 (flat), got \(target)").httpResponse
        }
        if (target > 0 && target < 10) || (target > 170 && target < 180) {
            return AppError(type: .precondition, message: "The hinge does not hold \(target) degrees: use 0, 10 to 170, or 180").httpResponse
        }
        guard let hinge = Self.hinge() else {
            return AppError(type: .precondition, message: "This device has no hinge, or its iOS runtime / Developer Disk Image has no XCUIHinge (iOS 27.1+ simulator, iOS 27.3+ device)").httpResponse
        }

        let current = Self.degrees(hinge)
        let coverRange = target <= 80
        if target > 0 && target < 180 {
            if coverRange && current > 80 {
                Self.move(hinge, to: 0)
            } else if !coverRange && current < 90 {
                Self.move(hinge, to: 180)
            }
        }
        let reached = Self.move(hinge, to: target)
        guard abs(reached - target) <= 1 else {
            return AppError(message: "The hinge did not reach \(target) degrees (it is at \(reached))").httpResponse
        }
        logger.info("Hinge set to \(reached) degrees (was \(current))")
        NSLog("Hinge at %.0f degrees: %@", reached, Self.screenGeometry())
        return HTTPResponse(statusCode: .ok)
    }

    /// The screens XCTest sees and SpringBoard's frame, for the log: on an iPhone Duo the main
    /// screen moves to the lit display while the apps' frames stay the cover display's.
    static func screenGeometry() -> String {
        func describe(_ screen: XCUIScreen) -> String {
            let id = (screen.value(forKey: "displayID") as? NSNumber)?.stringValue ?? "?"
            // No screenshot here: XCUIScreen.screenshot() records a test failure, which ends the
            // runner, when the display is off.
            let isMain = (screen.value(forKey: "isMainScreen") as? NSNumber)?.boolValue ?? false
            return "\(id)\(isMain ? " (main)" : "")"
        }
        let screens = XCUIScreen.screens.map(describe).joined(separator: ", ")
        let springboard = XCUIApplication(bundleIdentifier: "com.apple.springboard").frame
        return "main \(describe(XCUIScreen.main)); screens [\(screens)]; springboard \(Int(springboard.width))x\(Int(springboard.height))"
    }

    /// The screen of the lit display: XCUIScreen.main, looked up among XCUIScreen.screens on a
    /// device with a hinge in case the main instance keeps the display it was created for.
    static func litScreen() -> XCUIScreen {
        let main = XCUIScreen.main
        guard hinge() != nil, let id = main.value(forKey: "displayID") as? NSNumber else { return main }
        return XCUIScreen.screens.first { ($0.value(forKey: "displayID") as? NSNumber) == id } ?? main
    }

    nonisolated static func hinge() -> NSObject? {
        let device = XCUIDevice.shared
        guard device.responds(to: NSSelectorFromString("hinge")) else { return nil }
        return device.value(forKey: "hinge") as? NSObject
    }

    static func degrees(_ hinge: NSObject) -> Double {
        return ((hinge.value(forKey: "angle") as? NSNumber)?.doubleValue ?? 0) * 180 / .pi
    }

    /// Sets the angle (radians on the wire), waits up to 3 s for it, then gives iOS time to switch
    /// the lit display (0.5-1.6 s after the hinge moves). Answers the angle reached.
    @discardableResult
    static func move(_ hinge: NSObject, to target: Double) -> Double {
        hinge.setValue(NSNumber(value: target * .pi / 180), forKey: "angle")
        let deadline = Date().addingTimeInterval(3)
        while abs(degrees(hinge) - target) > 1, Date() < deadline {
            Thread.sleep(forTimeInterval: 0.05)
        }
        Thread.sleep(forTimeInterval: 2)
        return degrees(hinge)
    }
}
