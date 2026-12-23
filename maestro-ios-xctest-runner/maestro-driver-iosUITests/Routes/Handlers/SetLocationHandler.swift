import CoreLocation
import FlyingFox
import Foundation
import os
import XCTest

/// Simulates the device's GPS position through `XCUIDevice.location` (iOS 16.4+).
///
/// Used for physical devices; simulators go through simctl on the host. The position is
/// device-wide and can outlive the runner on a physical device, so whoever owns the device has to
/// clear it between sessions.
///
/// XCUILocation is looked up at run time. It carries no availability annotation, so naming it in
/// Swift links it strongly even behind `#available`, and a runtime without the class could then not
/// load the runner at all.
@MainActor
struct SetLocationHandler: HTTPHandler {
    private let logger = Logger(
        subsystem: Bundle.main.bundleIdentifier!,
        category: String(describing: Self.self)
    )

    func handleRequest(_ request: HTTPRequest) async throws -> HTTPResponse {
        guard let requestBody = try? await JSONDecoder().decode(SetLocationRequest.self, from: request.bodyData) else {
            return AppError(type: .precondition, message: "incorrect request body provided for set location").httpResponse
        }
        let coordinate = CLLocationCoordinate2D(latitude: requestBody.latitude, longitude: requestBody.longitude)
        guard CLLocationCoordinate2DIsValid(coordinate) else {
            return AppError(type: .precondition, message: "Invalid location: latitude must be -90 to 90 and longitude -180 to 180, got \(requestBody.latitude), \(requestBody.longitude)").httpResponse
        }

        let device = XCUIDevice.shared
        guard #available(iOS 16.4, *),
              device.responds(to: NSSelectorFromString("setLocation:")),
              let location = Self.makeLocation(coordinate) else {
            return AppError(type: .precondition, message: "setLocation requires iOS 16.4 or newer on a real device, this device runs iOS \(UIDevice.current.systemVersion)").httpResponse
        }

        device.setValue(location, forKey: "location")
        guard device.value(forKey: "location") != nil else {
            return AppError(message: "The device did not accept the simulated location").httpResponse
        }
        logger.info("Simulated location set")
        return HTTPResponse(statusCode: .ok)
    }

    /// `[[XCUILocation alloc] initWithLocation:]`, without a link-time reference to the class.
    private static func makeLocation(_ coordinate: CLLocationCoordinate2D) -> NSObject? {
        guard let locationClass = NSClassFromString("XCUILocation") as? NSObject.Type else { return nil }
        let initializer = NSSelectorFromString("initWithLocation:")
        guard locationClass.instancesRespond(to: initializer) else { return nil }
        let allocated = (locationClass as AnyObject).perform(NSSelectorFromString("alloc"))
        let object = allocated?.takeUnretainedValue()
        // init consumes alloc's +1 and hands it back, so the result is the one owned reference.
        let value = CLLocation(latitude: coordinate.latitude, longitude: coordinate.longitude)
        return object?.perform(initializer, with: value)?.takeRetainedValue() as? NSObject
    }
}
