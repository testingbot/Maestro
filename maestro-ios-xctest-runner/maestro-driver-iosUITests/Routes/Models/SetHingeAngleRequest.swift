import Foundation

/// The hinge angle of a foldable iPhone, in degrees: 0 is folded (cover display), 180 is flat.
struct SetHingeAngleRequest: Codable {
    let angle: Double
}
