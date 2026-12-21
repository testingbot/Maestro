import Foundation
import UIKit
import XCTest

@objc
final class EventRecord: NSObject {
    let eventRecord: NSObject
    static let defaultTapDuration = 0.1

    enum Style: String {
        case singeFinger = "Single-Finger Touch Action"
        case multiFinger = "Multi-Finger Touch Action"
    }

    init(orientation: UIInterfaceOrientation, style: Style = .singeFinger) {
        if let record = Self.litDisplayRecord(name: style.rawValue, orientation: orientation) {
            eventRecord = record
            return
        }
        eventRecord = objc_lookUpClass("XCSynthesizedEventRecord")?.alloc()
            .perform(
                NSSelectorFromString("initWithName:interfaceOrientation:"),
                with: style.rawValue,
                with: orientation
            )
            .takeUnretainedValue() as! NSObject
    }

    /// A record made without a display goes to the display the device booted with. On a device
    /// with a hinge (iPhone Duo) that is the cover display, also while the inner one is lit, where
    /// the touch does nothing. There the record names XCUIScreen.main's display, which follows the
    /// lit one. nil elsewhere, or when XCTest lacks the initializer.
    private static func litDisplayRecord(name: String, orientation: UIInterfaceOrientation) -> NSObject? {
        guard SetHingeAngleHandler.hinge() != nil,
              let cls = objc_lookUpClass("XCSynthesizedEventRecord"),
              let displayID = (XCUIScreen.main.value(forKey: "displayID") as? NSNumber)?.uint64Value
        else { return nil }
        let selector = NSSelectorFromString("initWithName:displayID:interfaceOrientation:")
        let instance = (cls as AnyObject).perform(NSSelectorFromString("alloc")).takeUnretainedValue() as! NSObject
        guard instance.responds(to: selector) else { return nil }
        typealias Initializer = @convention(c) (NSObject, Selector, NSString, UInt64, Int) -> NSObject
        let initializer = unsafeBitCast(instance.method(for: selector), to: Initializer.self)
        return initializer(instance, selector, name as NSString, displayID, orientation.rawValue)
    }

    /// The screen point of a point in the foreground app's frame space, which the view hierarchy
    /// uses. Elsewhere they are the same. On a device with a hinge (iPhone Duo) the frames stay the
    /// cover display's while the inner display is lit: XCUICoordinate.screenPoint rotates them into
    /// the inner display's portrait space but leaves out that iOS centers a compatibility-sized app
    /// there, so the app's mapped rectangle is centered on the lit display as well.
    private static func screenPoint(_ point: CGPoint) -> CGPoint {
        guard SetHingeAngleHandler.hinge() != nil else { return point }
        let app = RunningApp.getForegroundApp() ?? XCUIApplication(bundleIdentifier: "com.apple.springboard")
        let frame = app.frame
        guard !frame.isEmpty else { return point }
        let origin = app.coordinate(withNormalizedOffset: .zero)
        func map(_ p: CGPoint) -> CGPoint {
            origin.withOffset(CGVector(dx: p.x - frame.minX, dy: p.y - frame.minY)).screenPoint
        }
        var mapped = map(point)
        let springboard = portrait(XCUIApplication(bundleIdentifier: "com.apple.springboard").frame.size)
        if let lit = litPortraitSize(),
           abs(lit.width - springboard.width) > 1 || abs(lit.height - springboard.height) > 1 {
            let a = map(frame.origin), b = map(CGPoint(x: frame.maxX, y: frame.maxY))
            let rect = CGRect(x: min(a.x, b.x), y: min(a.y, b.y), width: abs(a.x - b.x), height: abs(a.y - b.y))
            if rect.width <= lit.width + 1 && rect.height <= lit.height + 1 {
                mapped.x += (lit.width - rect.width) / 2 - rect.minX
                mapped.y += (lit.height - rect.height) / 2 - rect.minY
            }
        }
        if mapped != point {
            NSLog("Hinged device: app point (%.0f, %.0f) is screen point (%.0f, %.0f) (app frame %@)",
                  point.x, point.y, mapped.x, mapped.y, NSCoder.string(for: frame))
        }
        return mapped
    }

    private static func portrait(_ size: CGSize) -> CGSize {
        CGSize(width: min(size.width, size.height), height: max(size.width, size.height))
    }

    nonisolated(unsafe) private static var litSize: (displayID: Int64, size: CGSize)?

    /// The lit display's size in portrait points, from a screenshot of it once per display.
    private static func litPortraitSize() -> CGSize? {
        guard let id = (XCUIScreen.main.value(forKey: "displayID") as? NSNumber)?.int64Value else { return nil }
        if let cached = litSize, cached.displayID == id { return cached.size }
        let size = portrait(XCUIScreen.main.screenshot().image.size)
        guard size.width > 0 else { return nil }
        litSize = (id, size)
        NSLog("Hinged device: display %lld is %.0fx%.0f points", id, size.width, size.height)
        return size
    }

    func addPointerTouchEvent(at point: CGPoint, touchUpAfter: TimeInterval?) -> Self {
        var path = PointerEventPath.pathForTouch(at: Self.screenPoint(point))
        path.offset += touchUpAfter ?? Self.defaultTapDuration
        path.liftUp()
        return add(path)
    }

    func addSwipeEvent(start: CGPoint, end: CGPoint, duration: TimeInterval) -> Self {
        var path = PointerEventPath.pathForTouch(at: Self.screenPoint(start))
        path.offset += Self.defaultTapDuration
        path.moveTo(point: Self.screenPoint(end))
        path.offset += duration
        path.liftUp()
        return add(path)
    }

    func add(_ path: PointerEventPath) -> Self {
        let selector = NSSelectorFromString("addPointerEventPath:")
        let imp = eventRecord.method(for: selector)
        typealias Method = @convention(c) (NSObject, Selector, NSObject) -> ()
        let method = unsafeBitCast(imp, to: Method.self)
        method(eventRecord, selector, path.path)
        return self
    }
}
