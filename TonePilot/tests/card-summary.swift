import Foundation

@main
struct CardSummaryCheck {
    static func main() throws {
        func card(_ state: String, _ verdict: String, _ shifts: [String: Double], applied: Double? = nil) throws -> PhotoView {
            let values: [[String: Any]] = shifts.map { key, delta in
                let base = key == "Temperature" ? 3000.0 : 0.0
                var row: [String: Any] = ["key": key, "label": key, "original": base, "proposed": base + delta]
                row["applied"] = applied
                return row
            }
            let fixture: [String: Any] = ["id": "1", "filename": "demo", "format": "RAW",
                "state": state, "stateLabel": state, "approved": false, "changes": values,
                "reason": "Model confidence is below the threshold", "rationale": ["Model confidence 79% is below 82%"],
                "warnings": [], "staleFields": [], "ai": ["skinTone": ["verdict": verdict]]]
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
        for state in ["apply-mismatch", "restored", "stale", "writing", "flagged", "apply-failed"] {
            let other = try card(state, "too-magenta", ["Tint": -5])
            precondition(other.editSummary == nil)
        }
    }
}
