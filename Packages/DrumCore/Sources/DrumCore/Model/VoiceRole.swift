/// How a ring is drawn: hits joined into a polygon, or separate dots.
public enum RingStyle: String, Codable, Hashable, Sendable {
    case shape, dots
}

/// The drum a ring plays. Raw values are stored in song files, so never rename a case.
public enum VoiceRole: String, CaseIterable, Codable, Hashable, Sendable {
    case kick, snare, rim, clap
    case closedHat, openHat, pedalHat
    case tomLow, tomMid, tomHigh
    case ride, crash
    case cowbell, clave, shaker, click

    public var displayName: String {
        switch self {
        case .kick: "Kick"
        case .snare: "Snare"
        case .rim: "Rim"
        case .clap: "Clap"
        case .closedHat: "Closed hat"
        case .openHat: "Open hat"
        case .pedalHat: "Pedal hat"
        case .tomLow: "Low tom"
        case .tomMid: "Mid tom"
        case .tomHigh: "High tom"
        case .ride: "Ride"
        case .crash: "Crash"
        case .cowbell: "Cowbell"
        case .clave: "Clave"
        case .shaker: "Shaker"
        case .click: "Click"
        }
    }

    public var defaultStyle: RingStyle {
        switch self {
        case .closedHat, .openHat, .pedalHat, .ride, .crash, .shaker, .click: .dots
        case .kick, .snare, .rim, .clap, .tomLow, .tomMid, .tomHigh, .cowbell, .clave: .shape
        }
    }
}
