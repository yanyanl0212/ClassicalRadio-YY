import Foundation

/// The angle of a record that turns only while it plays. A pause keeps the angle.
struct RecordSpin: Equatable {
    static let secondsPerTurn = 12.0

    private var degreesBefore = 0.0
    private var turningSince: Date?

    mutating func setTurning(_ isTurning: Bool, at now: Date) {
        guard isTurning != (turningSince != nil) else { return }
        degreesBefore = degrees(at: now)
        turningSince = isTurning ? now : nil
    }

    func degrees(at now: Date) -> Double {
        guard let turningSince else { return degreesBefore }
        let turned = now.timeIntervalSince(turningSince) / Self.secondsPerTurn * 360
        return (degreesBefore + turned).truncatingRemainder(dividingBy: 360)
    }
}
