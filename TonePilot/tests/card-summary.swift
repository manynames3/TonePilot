import Foundation

@main
struct CardSummaryCheck {
    static func main() throws {
        func card(_ state: String, _ verdict: String, _ shifts: [String: Double], applied: Double? = nil,
                  review: Bool = false, restore: String? = nil) throws -> PhotoView {
            let values: [[String: Any]] = shifts.map { key, delta in
                let base = key == "Temperature" ? 3000.0 : 0.0
                var row: [String: Any] = ["key": key, "label": key, "original": base, "proposed": base + delta]
                row["applied"] = applied
                return row
            }
            let fixture: [String: Any] = ["id": "1", "filename": "demo", "format": "RAW",
                "state": state, "stateLabel": state, "approved": false, "changes": values,
                "reason": "Model confidence is below the threshold", "rationale": ["Model confidence 79% is below 82%"],
                "warnings": [], "staleFields": [], "ai": ["skinTone": ["verdict": verdict]],
                "reviewRecommended": review, "restore": ["outcome": restore]]
            return try JSONDecoder().decode(PhotoView.self, from: JSONSerialization.data(withJSONObject: fixture))
        }
        let both = try card("applied", "too-warm-and-magenta", ["Temperature": -117, "Tint": -5])
        precondition(both.editSummary == "Less warmth and magenta in skin")
        let tint = try card("proposed", "too-warm-and-magenta", ["Tint": -5])
        precondition(tint.editSummary == "Less magenta in skin")
        let rounded = try card("applied", "too-magenta", ["Tint": -0.1], applied: 0)
        precondition(rounded.editSummary == nil)
        let skipped = try card("skipped", "correct", [:])
        precondition(skipped.editSummary == nil && !skipped.showReasonInline)
        let unsupported = try card("unsupported", "correct", [:])
        precondition(unsupported.showReasonInline)
        let scene = try card("applied", "correct", ["Temperature": -117])
        precondition(scene.editSummary == "Cooler white balance")
        let portrait = try card("proposed", "too-cool", ["IncrementalTemperature": 7, "Exposure2012": 0.25])
        precondition(portrait.editSummary == "Brighter exposure · Warmer skin")
        let done = ReviewSummary([both, skipped, rounded])
        precondition(done.verified == 2 && done.appliedWB == 1 && done.appliedExposure == 0)
        precondition(done.settled && done.unchanged == 1)
        let plan = ReviewSummary([tint, portrait, both])
        precondition(!plan.settled && plan.plannedWB == 2 && plan.appliedWB == 1)
        let relative = try card("applied", "correct", ["IncrementalTint": 4, "Exposure2012": -0.1])
        let flagged = try card("applied", "correct", ["Tint": 2], review: true)
        let failedRestore = try card("applied", "correct", ["Tint": 3], restore: "not-restored")
        let mixed = ReviewSummary([relative, flagged, failedRestore])
        precondition(mixed.appliedExposure == 1 && mixed.appliedWB == 3 && mixed.review == 2 && !mixed.settled)
        precondition(!ReviewSummary([]).settled && !ReviewSummary([unsupported]).settled)
        let before = SceneInfo.Consistency.Range(frames: 3, brightnessEV: 0.65)
        let after = SceneInfo.Consistency.Range(frames: 3, brightnessEV: 0.18)
        let predicted = SceneInfo.Consistency(line: nil, before: before, planned: after, measured: nil)
        precondition(predicted.summary(showPlan: true)?.contains("0.18 EV planned") == true)
        precondition(predicted.summary(showPlan: false)?.contains("0.18") == false)
        let actual = SceneInfo.Consistency(line: nil, before: before, planned: before, measured: after)
        precondition(actual.summary(showPlan: false)?.contains("0.18 EV measured") == true)
        for state in ["apply-mismatch", "restored", "stale", "writing", "flagged", "apply-failed"] {
            let other = try card(state, "too-magenta", ["Tint": -5])
            precondition(other.editSummary == nil)
            let summary = ReviewSummary([other])
            precondition(!summary.settled && summary.verified == 0 && summary.appliedWB == 0)
        }
    }
}
