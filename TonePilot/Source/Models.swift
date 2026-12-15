import Foundation

// Decoded views produced by the engine. The app holds no recovery state of its own:
// every session's status and available actions come from the engine's journal fold,
// so a relaunch, crash or second window always sees the same truth.

struct DoctorReport: Decodable {
    let ready: Bool
    let checks: [Check]
    var connection: Check? { checks.first { $0.id == "live-bridge" } }
    var compatibilityNotice: Check? { checks.first { $0.id == "plugin-version" && !$0.ok } }

    // A completed setup can still carry a compatibility notice. Only fold passes.
    func visibleChecks(showPassed: Bool) -> [Check] {
        let issues = checks.filter { !$0.ok }
        return ready && !showPassed ? issues : issues + checks.filter(\.ok)
    }
}
struct Check: Decodable, Identifiable, Hashable {
    let id: String; let ok: Bool; let severity: String; let title: String
    let detail: String?; let fix: String?
    var required: Bool { severity == "required" }
}

struct SelectionReport: Decodable {
    let count: Int; let limit: Int; let truncated: Bool
    let bridge: String?; let testedBridge: String?
    let photos: [SelectedPhoto]
    var overLimit: Bool { count > limit }
}
struct SelectedPhoto: Decodable, Identifiable, Hashable {
    let id: String; let filename: String; let captureTime: String?; let format: String
    var isRaw: Bool { !["JPG", "JPEG", "HEIC", "HEIF", "TIF", "TIFF", "PNG", "PSD", "MOV", "MP4", "AVIF"].contains(format) }
}

struct Actions: Decodable, Equatable, Hashable {
    let setReference: Bool?
    let resumeAnalysis: Bool; let apply: Bool; let restore: Bool; let reconcile: Bool; let discard: Bool
}

struct SessionsReport: Decodable { let sessions: [SessionSummary]; let running: RunningEngine? }
struct RunningEngine: Decodable, Equatable { let mode: String; let session: String? }

struct SessionSummary: Decodable, Identifiable, Hashable {
    let id: String; let dir: String; let title: String?
    let createdAt: String?; let updatedAt: String?
    let look: String?; let strength: String?; let photoCount: Int?
    let status: String; let label: String; let explanation: String?
    let counts: [String: Int]?; let actions: Actions?; let attention: Bool?; let running: String?
    var created: Date? { (createdAt ?? updatedAt).flatMap(ISO8601.parse) }
    var isLegacy: Bool { status == "legacy" }
}

struct SessionView: Decodable, Identifiable {
    let id: String; let dir: String; let title: String?
    let createdAt: String?; let updatedAt: String?
    let look: String?; let strength: String?
    let enabled: [String: Bool]?
    let policy: Policy?
    let status: String; let label: String; let explanation: String
    let counts: [String: Int]; let actions: Actions; let attention: Bool
    let present: Int; let restored: Int; let unresolved: [String]; let candidates: Int
    let scenes: [SceneInfo]; let errors: [SessionError]; let analysisError: String?
    let photos: [PhotoView]
    let running: String?
    var created: Date? { createdAt.flatMap(ISO8601.parse) }
    func count(_ state: String) -> Int { counts[state] ?? 0 }
}

struct Policy: Decodable { let look: String; let strength: String; let fraction: Double; let minConfidence: Double; let caps: [String: Double] }
struct SessionError: Decodable, Hashable { let at: String?; let phase: String?; let message: String }
struct SceneInfo: Decodable, Identifiable, Hashable {
    let id: String; let photos: [String]; let reference: String?; let referenceApproved: Bool?
    let startedBecause: [String]?; let span: Span?; let flash: Bool?
    struct Span: Decodable, Hashable { let from: String; let to: String }
    let consistency: Consistency?
    struct Consistency: Decodable, Hashable {
        struct Range: Decodable, Hashable { let frames: Int; let brightnessEV: Double? }
        let line: String?
        let before, planned, measured: Range?

        func summary(showPlan: Bool) -> String? {
            guard let before, let start = before.brightnessEV else { return showPlan ? line : nil }
            let prefix = "Skin brightness range · \(before.frames) frames · " + String(format: "%.2f", start)
            if let end = measured?.brightnessEV {
                return prefix + String(format: " → %.2f EV measured", end)
            }
            guard showPlan, let end = planned?.brightnessEV else { return prefix + " EV before" }
            return prefix + String(format: " → %.2f EV planned", end)
                + (end > start + 0.05 ? " · Wider spread" : "")
        }
    }

    func lighting(_ members: [PhotoView]) -> String? {
        let lights = Set(members.compactMap { $0.ai?.illuminant }.filter { $0 != "unknown" })
        if lights.contains("mixed") || members.contains(where: { $0.ai?.mixedLighting == true }) {
            return flash == true ? "Flash · Mixed light" : "Mixed light"
        }
        if flash == true { return "Flash" }
        if lights.count == 1, let light = lights.first {
            if light == "window" { return "Window light" }
            if light == "led" { return "LED" }
            return light.replacingOccurrences(of: "-", with: " ").capitalized
        }
        return flash == false ? "Ambient light" : nil
    }
}

// A verified write counts once per photo, even when both WB sliders moved.
// Never infer success from the session label, which can cover a subset of the plan.
struct ReviewSummary {
    let verified, unchanged, review, proposed: Int
    let appliedWB, appliedExposure, plannedWB: Int
    let settled: Bool

    init(_ photos: [PhotoView]) {
        let applied = photos.filter { $0.state == "applied" }
        let pending = photos.filter(\.isApplicable)
        verified = applied.count
        proposed = pending.count
        unchanged = photos.filter { $0.state == "skipped" }.count
        review = photos.filter(\.needsReview).count
        settled = !photos.isEmpty && verified + unchanged == photos.count && review == 0
        appliedWB = applied.filter(\.changesWB).count
        appliedExposure = applied.filter { $0.move("Exposure2012") != 0 }.count
        plannedWB = pending.filter(\.changesWB).count
    }
}

struct PhotoView: Decodable, Identifiable, Hashable {
    let id: String; let filename: String; let state: String; let stateLabel: String
    let format: String; let scene: String?; let approved: Bool
    let changes: [ChangeRow]
    let reason: String; let rationale: [String]; let warnings: [String]
    let reviewRecommended: Bool?
    let confidence: Double?; let confidenceNote: String?
    let ai: AIJudgment?; let aiError: String?
    let measurement: Measurement?; let after: After?
    let prior: Prior?; let staleFields: [String]; let restoreConflict: Conflict?
    let write: Outcome?; let restore: Outcome?
    let thumb: String?

    var isApplicable: Bool { state == "proposed" || state == "apply-failed" }
    var showReasonInline: Bool { state != "skipped" && changes.isEmpty && !reason.isEmpty }
    fileprivate func move(_ keys: String...) -> Double {
        guard let row = changes.first(where: { keys.contains($0.key) }),
              let start = row.original,
              let end = state == "applied" ? (row.applied ?? row.proposed) : row.proposed else { return 0 }
        return end - start
    }
    fileprivate var changesWB: Bool {
        move("Temperature", "IncrementalTemperature") != 0 || move("Tint", "IncrementalTint") != 0
    }
    // Describe the final sliders, never an AI request that was withheld.
    var editSummary: String? {
        guard state == "proposed" || state == "applied" else { return nil }
        let exposure = move("Exposure2012")
        let temperature = move("Temperature", "IncrementalTemperature")
        let tint = move("Tint", "IncrementalTint")
        let verdict = ai?.skinTone?.verdict ?? ""
        let skinTemp = temperature < 0 && verdict.contains("warm") || temperature > 0 && verdict.contains("cool")
        let skinTint = tint < 0 && verdict.contains("magenta") || tint > 0 && verdict.contains("green")
        var parts: [String] = []
        if exposure != 0 { parts.append(exposure > 0 ? "Brighter exposure" : "Darker exposure") }
        let cast = tint < 0 ? "magenta" : "green"
        if skinTemp && skinTint {
            parts.append(temperature < 0 ? "Less warmth and \(cast) in skin" : "Warmer skin with less \(cast)")
        } else {
            if temperature != 0 {
                parts.append((temperature < 0 ? "Cooler " : "Warmer ") + (skinTemp ? "skin" : "white balance"))
            }
            if tint != 0 { parts.append("Less " + cast + (skinTint ? " in skin" : "")) }
        }
        return parts.isEmpty ? nil : parts.joined(separator: " · ")
    }
    var needsReview: Bool {
        ["flagged", "unsupported", "stale", "apply-mismatch", "restore-mismatch", "writing", "restoring", "apply-failed"].contains(state)
            || restoreConflict != nil || restore?.outcome == "not-restored" || reviewRecommended == true
    }
}

struct ChangeRow: Decodable, Identifiable, Hashable {
    let key: String; let label: String
    let original: Double?; let origin: Double?; let proposed: Double?; let applied: Double?; let restored: Double?
    var id: String { key }
}
struct AIJudgment: Decodable, Hashable {
    struct SkinTone: Decodable, Hashable { let verdict: String? }
    let skinTone: SkinTone?
    let scene: String?; let illuminant: String?; let mixedLighting: Bool?; let backlit: Bool?
    let intent: String?; let skinCast: String?; let subjectExposure: String?
}
struct Measurement: Decodable, Hashable {
    let subject: String; let faces: Int; let subjectLuma: Double?; let highlightClip: Double?; let shadowClip: Double?
}
struct After: Decodable, Hashable { let subjectLuma: Double?; let highlightClip: Double? }
struct Prior: Decodable, Hashable { let session: String; let at: String?; let keys: [String]; let sessions: Int? }
struct Conflict: Decodable, Hashable { let at: String?; let reason: String; let fields: [String]? }
struct Outcome: Decodable, Hashable {
    let outcome: String?; let error: String?; let mismatched: [String]?; let unexpected: [String]?
    let wrong: [String]?; let reconciled: Bool?
}

// Progress events streamed while the engine works.
struct EngineEvent: Decodable {
    let type: String
    let step: String?; let phase: String?; let index: Int?; let total: Int?; let filename: String?
    let message: String?; let id: String?; let dir: String?; let stopped: String?
}

enum ISO8601 {
    static let fractional: ISO8601DateFormatter = { let f = ISO8601DateFormatter(); f.formatOptions = [.withInternetDateTime, .withFractionalSeconds]; return f }()
    static let plain = ISO8601DateFormatter()
    static func parse(_ s: String) -> Date? { fractional.date(from: s) ?? plain.date(from: s) }
}
