/// What a ring and a feel are called in the app. Steps are counted from 1 here.
extension Ring {
    /// "4 hits, shape"
    public var summary: String {
        let count = hits.isEmpty ? "no hits" : hits.count == 1 ? "1 hit" : "\(hits.count) hits"
        return "\(count), \(style.rawValue)"
    }

    /// For VoiceOver: "16 steps, hits on 5 and 13"
    public var spokenHits: String {
        var text = "\(stepCount) steps, "
        let steps = hits.map { String($0.step + 1) }
        if let last = steps.last {
            let others = steps.dropLast().joined(separator: ", ")
            text += "hits on " + (others.isEmpty ? last : "\(others) and \(last)")
        } else {
            text += "no hits"
        }
        if isMuted { text += ", muted" }
        if isSoloed { text += ", solo" }
        return text
    }

    /// For VoiceOver: "Step 5, hit, 100 percent"
    public func spokenStep(_ step: Int) -> String {
        let content = hit(at: step).map { "hit, \(Int(($0.velocity * 100).rounded())) percent" } ?? "empty"
        return "Step \(step + 1), \(content)"
    }
}

extension Feel {
    /// "Straight", "Swing 58%" or "Humanized"
    public var summary: String {
        if swing > Limits.swing.lowerBound { return "Swing \(Int((swing * 100).rounded()))%" }
        return humanizeTiming > 0 || humanizeVelocity > 0 ? "Humanized" : "Straight"
    }
}
