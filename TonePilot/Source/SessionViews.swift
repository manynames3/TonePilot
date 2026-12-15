import SwiftUI

// Review, apply, verify and restore one session. Lightroom stays the place to LOOK at
// photos; this screen explains what TonePilot intends, did, verified and can undo.
struct SessionDetailView: View {
    @EnvironmentObject var model: AppModel
    let session: SessionView
    // View-local state lives in a StateObject: the Command Line Tools SDK lacks the
    // SwiftUI macro plugin that @State now requires.
    @StateObject private var ui: SessionUIState

    init(session: SessionView) {
        self.session = session
        // After a pass, lead with exceptions only when no more edits can be selected.
        _ui = StateObject(wrappedValue: SessionUIState(reviewOnly: session.status == "applied"
            && session.running == nil && !session.actions.apply && session.photos.contains(where: \.needsReview)))
    }

    private var approved: Set<String> { model.approvals[session.id] ?? [] }
    private var approvedApplicable: [PhotoView] { session.photos.filter { $0.isApplicable && approved.contains($0.id) } }
    private var review: [PhotoView] { session.photos.filter(\.needsReview) }
    // A warning every analyzed photo shares (e.g. "white balance not adjustable for HEIC")
    // is said once in the header instead of on every card.
    private var commonWarnings: Set<String> {
        let analyzed = session.photos.filter { $0.state != "unsupported" }
        guard analyzed.count > 1, let first = analyzed.first else { return [] }
        return Set(first.warnings.filter { w in analyzed.allSatisfy { $0.warnings.contains(w) } })
    }

    private var summary: ReviewSummary { ReviewSummary(session.photos) }
    private var afterPass: Bool { session.status == "applied" && session.running == nil }
    private var complete: Bool { afterPass && !session.attention && summary.settled && session.present == summary.verified }
    private var locked: Bool { model.busy || session.running != nil }
    private var loose: [PhotoView] { session.photos.filter { $0.scene == nil && (!ui.reviewOnly || $0.needsReview) } }
    private var groups: [ReviewGroup] {
        session.scenes.enumerated().compactMap { index, scene in
            let members = scene.photos.compactMap { id in session.photos.first { $0.id == id } }
            let visible = members.filter { !ui.reviewOnly || $0.needsReview }
            guard !visible.isEmpty else { return nil }
            let totals = ReviewSummary(members)
            let autoCollapse = afterPass && totals.settled && members.count == scene.photos.count
            return ReviewGroup(scene: scene, number: index + 1, members: members, visible: visible,
                               totals: totals, expanded: ui.reviewOnly || (ui.expanded[scene.id] ?? !autoCollapse))
        }
    }

    private var selectedOutsideView: Int {
        let visible = Set((groups.filter(\.expanded).flatMap(\.visible) + loose).map(\.id))
        return approvedApplicable.filter { !visible.contains($0.id) }.count
    }

    var body: some View {
        VStack(spacing: 0) {
            Page(maxWidth: 900, scrollPhoto: ui.focus) {
                header
                ForEach(groups) { group in sceneSection(group) }
                if !loose.isEmpty {
                    SectionLabel(step: nil, title: "Not analyzed", trailing: Format.plural(loose.count, "photo"))
                        .padding(.top, 24).padding(.bottom, 10)
                    cards(loose, scene: nil)
                }
            }
            actionBar
        }
        .modifier(Confirmations(model: model, session: session, ui: ui, approvedCount: approvedApplicable.count,
                                hiddenCount: selectedOutsideView))
    }

    // Follow the same order as the filmstrip, including filtered and ungrouped photos.
    private var navigation: some View {
        let order = groups.flatMap(\.visible) + loose
        let current = order.first { $0.id == ui.focus }
        return HStack(spacing: 12) {
            Button { move(-1, in: order) } label: { Label("Previous photo", systemImage: "chevron.up").frame(width: 24, height: 24).contentShape(Rectangle()) }
                .keyboardShortcut(.upArrow, modifiers: .command).help("Previous photo (⌘↑)")
            Button { move(1, in: order) } label: { Label("Next photo", systemImage: "chevron.down").frame(width: 24, height: 24).contentShape(Rectangle()) }
                .keyboardShortcut(.downArrow, modifiers: .command).help("Next photo (⌘↓)")
            if session.actions.apply {
                Button {
                    if let current, current.isApplicable { model.toggleApproval(current, in: session) }
                } label: {
                    Text("Toggle edit  ⌘K").font(Theme.secondary)
                }
                .keyboardShortcut("k", modifiers: .command)
                .disabled(current?.isApplicable != true)
                .help("Select or deselect the highlighted proposal (⌘K)")
            }
        }
        .labelStyle(.iconOnly).buttonStyle(.plain).foregroundStyle(Theme.muted)
        .disabled(order.isEmpty || locked || ui.confirmApply || ui.confirmRestore || ui.confirmDiscard || model.notice != nil)
    }

    private func move(_ step: Int, in order: [PhotoView]) {
        guard !order.isEmpty else { return }
        let index = order.firstIndex { $0.id == ui.focus }
        let next = index.map { ($0 + step + order.count) % order.count } ?? (step > 0 ? 0 : order.count - 1)
        let photo = order[next]
        if let scene = photo.scene { ui.expanded[scene] = true }
        ui.focus = photo.id
    }

    private func cards(_ photos: [PhotoView], scene: SceneInfo?) -> some View {
        VStack(spacing: 8) {
            ForEach(photos) { photo in
                PhotoCard(photo: photo, session: session, isReference: scene?.reference == photo.id,
                          isApprovedReference: scene?.referenceApproved == true && scene?.reference == photo.id,
                          hidden: commonWarnings, focus: $ui.focus)
                    .id("photo-" + photo.id)
            }
        }
    }

    private func sceneSection(_ group: ReviewGroup) -> some View {
        let scene = group.scene
        let totals = group.totals
        let photos = group.visible
        return VStack(alignment: .leading, spacing: 9) {
            HStack(spacing: 12) {
                let heading = HStack(spacing: 8) {
                    if !ui.reviewOnly {
                        Image(systemName: group.expanded ? "chevron.down" : "chevron.right")
                            .font(.system(size: 11, weight: .bold)).frame(width: 12)
                    }
                    Text("SCENE \(group.number)").font(Theme.label).tracking(1.2)
                    Text("·").foregroundStyle(Theme.muted)
                    Text(Format.plural(group.members.count, "photo")).font(Theme.secondaryStrong)
                }
                if ui.reviewOnly {
                    heading
                } else {
                    Button {
                        ui.expanded[scene.id] = !group.expanded
                        if photos.contains(where: { $0.id == ui.focus }) { ui.focus = nil }
                    } label: { heading.frame(minHeight: 26).contentShape(Rectangle()) }
                    .buttonStyle(.plain)
                    .accessibilityValue(group.expanded ? "Expanded" : "Collapsed")
                    .help(group.expanded ? "Collapse scene" : "Expand scene")
                }
                if let light = scene.lighting(group.members) {
                    Text(light).font(Theme.secondary).foregroundStyle(Theme.muted)
                }
                if group.number > 1, let why = scene.startedBecause, !why.isEmpty {
                    Button { ui.showBoundary = ui.showBoundary == scene.id ? nil : scene.id } label: {
                        Image(systemName: "info.circle")
                    }
                    .buttonStyle(.plain).foregroundStyle(Theme.muted)
                    .help(why.joined(separator: ", ")).accessibilityLabel("Why this scene started")
                }
                Spacer(minLength: 2)
                if totals.review > 0 && !ui.reviewOnly {
                    StatusPill(label: "\(totals.review) for review", tone: .attention)
                } else if totals.settled && totals.verified > 0 {
                    StatusPill(label: "\(totals.verified) verified", tone: .verified)
                }
                Button { Task { await model.showInLightroom(photos) } } label: {
                    Label(ui.reviewOnly ? "Show \(photos.count) in Lightroom" : "Show in Lightroom", systemImage: "arrow.up.forward.app")
                }
                .buttonStyle(QuietButtonStyle()).fixedSize().disabled(locked)
                .help("Show \(Format.plural(photos.count, "photo")) from this scene in Lightroom")
                if scene.referenceApproved == true, session.actions.setReference == true {
                    Menu {
                        Button("Use automatic reference") { Task { await model.setReference(nil, scene: scene, in: session) } }
                    } label: { Label("Scene options", systemImage: "ellipsis.circle").labelStyle(.iconOnly) }
                    .menuStyle(.borderlessButton).fixedSize().disabled(locked)
                }
            }
            if ui.showBoundary == scene.id, let reasons = scene.startedBecause {
                Text(reasons.joined(separator: " · ").capitalizedFirst).font(Theme.secondary).foregroundStyle(Theme.muted)
            }
            let details = sceneSummary(group)
            if !details.isEmpty {
                Text(details).font(Theme.secondary.monospacedDigit()).foregroundStyle(Theme.muted)
                    .fixedSize(horizontal: false, vertical: true)
            }
            if group.expanded {
                if photos.contains(where: { $0.thumb != nil }), photos.count > 1 {
                    ScrollView(.horizontal, showsIndicators: false) {
                        HStack(spacing: 6) {
                            ForEach(photos) { photo in
                                Button { ui.focus = photo.id } label: {
                                    Thumbnail(path: photo.thumb, width: 46, height: 31, radius: 5)
                                        .overlay(RoundedRectangle(cornerRadius: 5).strokeBorder(
                                            ui.focus == photo.id ? Theme.ink : photo.needsReview ? Theme.attention : .clear, lineWidth: 2))
                                }
                                .buttonStyle(.plain).help(photo.filename + " · " + photo.stateLabel)
                                .accessibilityLabel("Go to \(photo.filename)")
                            }
                        }
                        .padding(.vertical, 2).padding(.horizontal, 1)
                    }
                }
                cards(photos, scene: scene)
            }
        }
        .padding(.top, 20)
        .overlay(alignment: .top) { Rule() }
        .padding(.top, 20)
    }

    private func sceneSummary(_ group: ReviewGroup) -> String {
        let totals = group.totals
        let showPlan = session.actions.apply && session.present == 0 && session.restored == 0
        var parts: [String] = []
        if let line = group.scene.consistency?.summary(showPlan: showPlan) { parts.append(line) }
        if totals.appliedWB > 0 { parts.append("White balance adjusted · \(totals.appliedWB)") }
        if totals.plannedWB > 0 && session.actions.apply { parts.append("White balance proposed · \(totals.plannedWB)") }
        if totals.settled && totals.verified == 0 { parts.append("All unchanged") }
        return parts.joined(separator: "    •    ")
    }

    @ViewBuilder private var metrics: some View {
        let totals = summary
        VStack(spacing: 12) {
            HStack(spacing: 0) {
                Metric(value: session.photos.count, label: "Photos", tone: .neutral)
                if totals.proposed > 0 && session.actions.apply {
                    Metric(value: totals.proposed, label: "To apply", tone: .neutral)
                }
                if session.present > 0 {
                    Metric(value: session.present, label: "Edited", tone: complete ? .verified : .neutral)
                }
                if session.restored > 0 {
                    Metric(value: session.restored, label: "Restored", tone: .neutral)
                }
                Metric(value: totals.unchanged, label: "Unchanged", tone: .neutral)
                Metric(value: totals.review, label: "For review", tone: .attention)
            }
            if afterPass && session.present > 0 {
                Rule()
                HStack(spacing: 20) {
                    Label("\(totals.verified)/\(session.present) edits verified", systemImage: totals.verified == session.present ? "checkmark.circle" : "exclamationmark.circle")
                    Spacer(minLength: 0)
                    Text("Exposure · \(totals.appliedExposure)")
                    Text("White balance · \(totals.appliedWB)")
                }
                .font(Theme.secondary).foregroundStyle(Theme.muted)
                .padding(.horizontal, 12)
            }
        }
        .padding(.vertical, 14).padding(.horizontal, 6)
        .background(Theme.card, in: RoundedRectangle(cornerRadius: 12))
        .overlay(RoundedRectangle(cornerRadius: 12).strokeBorder(Theme.line, lineWidth: 0.7))
    }

    private var header: some View {
        VStack(alignment: .leading, spacing: 12) {
            SectionLabel(step: nil, title: session.title == nil ? "First pass" : "First pass · " + Format.date(session.created),
                         trailing: [session.look, session.strength].compactMap { $0 }.joined(separator: " · "))
            HStack(alignment: .firstTextBaseline, spacing: 12) {
                Text(session.title ?? Format.date(session.created)).font(Theme.display).tracking(-1.4).lineLimit(1).minimumScaleFactor(0.75)
                Spacer(minLength: 4)
                if complete {
                    StatusPill(label: "First pass complete", tone: .verified)
                } else if afterPass {
                    StatusPill(label: review.isEmpty ? "Edits remaining" : "Needs review", tone: .attention)
                } else {
                    StatusPill(label: session.running.map { _ in "Working…" } ?? session.label, tone: sessionTone(session.status))
                }
            }
            if ["planned", "not-applied", "partially-applied", "restored", "discarded"].contains(session.status) && session.running == nil {
                Text(session.explanation).font(Theme.secondary).foregroundStyle(Theme.muted).fixedSize(horizontal: false, vertical: true)
            }
            metrics
            attentionCallout
            HStack(spacing: 18) {
                if !review.isEmpty {
                    Picker("Photos", selection: $ui.reviewOnly) {
                        Text("All \(session.photos.count)").tag(false)
                        Text("Needs review (\(review.count))").tag(true)
                    }
                    .pickerStyle(.segmented).labelsHidden().fixedSize()
                    .onChange(of: ui.reviewOnly) { _, _ in ui.focus = nil }
                }
                if afterPass && !ui.reviewOnly && groups.contains(where: { $0.totals.settled }) {
                    let folded = groups.contains { $0.totals.settled && !$0.expanded }
                    Button(folded ? "Review changes" : "Collapse verified") {
                        for group in groups where group.totals.settled { ui.expanded[group.id] = folded }
                        ui.focus = nil
                    }
                    .buttonStyle(QuietButtonStyle())
                }
                if session.count("applied") > 0 && !session.actions.reconcile {
                    Button { Task { await model.compare(session) } } label: {
                        Label("Compare my edits", systemImage: "slider.horizontal.3")
                    }
                    .buttonStyle(QuietButtonStyle(color: Theme.ink))
                    .disabled(locked)
                    .help("Check how exposure and white balance have changed since this pass. Read only.")
                }
                Spacer(minLength: 0)
                navigation
            }
            if session.actions.apply && review.contains(where: { $0.state == "proposed" && !approved.contains($0.id) }) {
                Text("Review suggested edits before selecting them.").font(Theme.secondary).foregroundStyle(Theme.muted)
            }
            ForEach(Array(commonWarnings).sorted(), id: \.self) { w in
                Label(w, systemImage: "info.circle").font(Theme.secondary).foregroundStyle(Theme.muted).fixedSize(horizontal: false, vertical: true)
            }
            if let error = session.analysisError ?? session.errors.last?.message {
                Label("Last problem: " + error, systemImage: "exclamationmark.bubble").font(Theme.secondary).foregroundStyle(Theme.muted).textSelection(.enabled)
            }
        }
    }

    @ViewBuilder private var attentionCallout: some View {
        switch session.status {
        case "interrupted":
            Callout(tone: .danger, systemImage: "bolt.trianglebadge.exclamationmark.fill", title: "A Lightroom write was in flight when TonePilot stopped",
                    message: "TonePilot doesn't know yet whether \(Format.plural(session.unresolved.count, "photo")) changed. Check Lightroom to settle it from the actual values before doing anything else.")
        case "partially-restored":
            Callout(tone: .attention, systemImage: "arrow.uturn.backward.circle", title: "Some TonePilot changes are still in Lightroom",
                    message: "Photos you edited after TonePilot were not restored, so your later work is safe. Restore them by hand or with Lightroom's History panel.")
        case "damaged":
            Callout(tone: .danger, systemImage: "doc.badge.ellipsis", title: "This session record is damaged",
                    message: "TonePilot won't write to these photos. Check each one in Lightroom's History panel; TonePilot's steps are labelled “Set Develop Settings”.")
        case "analysis-incomplete", "analysis-failed":
            Callout(tone: .attention, systemImage: "pause.circle", title: "The analysis didn't finish",
                    message: "Nothing was written to Lightroom. Resume to analyze the remaining photos, or discard this plan.")
        default:
            if session.photos.contains(where: { $0.state == "apply-mismatch" }) {
                Callout(tone: .attention, systemImage: "exclamationmark.triangle.fill", title: "Some photos read back differently than planned",
                        message: "Lightroom stored a slightly different value or another setting changed at the same moment. Check the flagged photos.")
            }
        }
    }

    // MARK: Actions

    private var actionBar: some View {
        HStack(spacing: 12) {
            Button { Task { await model.showInLightroom(ui.reviewOnly ? review : session.photos) } } label: {
                ViewThatFits(in: .horizontal) {
                    Label(ui.reviewOnly ? "Show \(review.count) in Lightroom" : "Show in Lightroom", systemImage: "arrow.up.forward.app").fixedSize()
                    Label("Lightroom", systemImage: "arrow.up.forward.app").fixedSize()
                    Image(systemName: "arrow.up.forward.app")
                }
            }
            .buttonStyle(QuietButtonStyle()).disabled(session.photos.isEmpty)
            .accessibilityLabel(ui.reviewOnly ? "Show review photos in Lightroom" : "Show all photos in Lightroom")
            .help(ui.reviewOnly ? "Select the photos needing review" : "Select every photo in this pass")
            Menu {
                Button("Open report") { model.revealSession(session) }
                Divider()
                Button("Show all photos") { Task { await model.showInLightroom(session.photos) } }
                if !review.isEmpty {
                    Button("Show photos needing review") { Task { await model.showInLightroom(review) } }
                    Button("Copy review filenames") { model.copyFilenames(review) }
                }
            } label: { Label("Report and Lightroom options", systemImage: "ellipsis.circle").labelStyle(.iconOnly) }
            .menuStyle(.borderlessButton).fixedSize()
            Spacer()
            if session.actions.discard && session.status != "restored" && session.status != "discarded" {
                Button("Discard plan") { ui.confirmDiscard = true }.buttonStyle(SecondaryButtonStyle())
            }
            if session.actions.restore {
                Button("Restore originals") { ui.confirmRestore = true }.buttonStyle(SecondaryButtonStyle())
            }
            primary.fixedSize()
        }
        .padding(.horizontal, 40).padding(.vertical, 14)
        .background(Theme.paper)
        .overlay(alignment: .top) { Rule() }
        .disabled(model.busy || session.running != nil)
    }

    @ViewBuilder private var primary: some View {
        if session.actions.reconcile {
            Button { Task { await model.reconcile(session) } } label: { Label("Check Lightroom now", systemImage: "arrow.right") }
                .buttonStyle(PrimaryButtonStyle()).labelStyle(TrailingIconLabelStyle()).keyboardShortcut(.return, modifiers: .command)
        } else if session.actions.resumeAnalysis {
            Button { Task { await model.resumeAnalysis(session) } } label: { Label("Resume analysis", systemImage: "arrow.right") }
                .buttonStyle(PrimaryButtonStyle()).labelStyle(TrailingIconLabelStyle()).keyboardShortcut(.return, modifiers: .command)
        } else if session.actions.apply {
            Menu {
                Button("Select all \(session.candidates) edits in this pass") { model.setAllApprovals(true, in: session) }
                Button("Clear all selections") { model.setAllApprovals(false, in: session) }
            } label: {
                VStack(alignment: .trailing, spacing: 2) {
                    Text(Format.plural(approvedApplicable.count, "edit") + " selected").font(Theme.secondaryStrong).foregroundStyle(Theme.ink)
                    if selectedOutsideView > 0 {
                        Text("\(selectedOutsideView) outside view").font(Theme.secondary).foregroundStyle(Theme.muted)
                    }
                }
            }
            .menuStyle(.borderlessButton).fixedSize()
            Button { ui.confirmApply = true } label: {
                Label(approvedApplicable.isEmpty ? "Apply edits" : "Apply \(Format.plural(approvedApplicable.count, "edit"))", systemImage: "arrow.right")
            }
            .buttonStyle(PrimaryButtonStyle()).labelStyle(TrailingIconLabelStyle())
            .disabled(approvedApplicable.isEmpty)
            .keyboardShortcut(.return, modifiers: .command)
        }
    }
}

private struct ReviewGroup: Identifiable {
    let scene: SceneInfo
    let number: Int
    let members, visible: [PhotoView]
    let totals: ReviewSummary
    let expanded: Bool
    var id: String { scene.id }
}

final class SessionUIState: ObservableObject {
    init(reviewOnly: Bool) { self.reviewOnly = reviewOnly }
    @Published var focus: String?
    @Published var expanded: [String: Bool] = [:]
    @Published var showBoundary: String?
    @Published var reviewOnly: Bool
    @Published var confirmApply = false
    @Published var confirmRestore = false
    @Published var confirmDiscard = false
}

final class Disclosure: ObservableObject { @Published var open = false }

private struct Confirmations: ViewModifier {
    @ObservedObject var model: AppModel
    let session: SessionView
    @ObservedObject var ui: SessionUIState
    let approvedCount: Int
    let hiddenCount: Int
    func body(content: Content) -> some View {
        content
            .confirmationDialog("Apply \(Format.plural(approvedCount, "edit")) in Lightroom?", isPresented: $ui.confirmApply) {
                Button("Apply \(Format.plural(approvedCount, "edit"))") { Task { await model.apply(session) } }
                Button("Cancel", role: .cancel) {}
            } message: {
                Text((hiddenCount > 0 ? "\(Format.plural(hiddenCount, "selected edit")) outside your current view will also be applied. " : "") + "TonePilot skips photos changed since analysis and verifies settings after each write. You can restore originals from this session.")
            }
            .confirmationDialog("Restore original settings?", isPresented: $ui.confirmRestore) {
                Button("Restore \(Format.plural(session.present, "photo"))") { Task { await model.restore(session) } }
                Button("Cancel", role: .cancel) {}
            } message: {
                Text("Only the values TonePilot wrote are restored, and only on photos you haven't changed since. Your later edits are kept.")
            }
            .confirmationDialog("Discard this plan?", isPresented: $ui.confirmDiscard) {
                Button("Discard plan", role: .destructive) { Task { await model.discard(session) } }
                Button("Cancel", role: .cancel) {}
            } message: { Text("Nothing in Lightroom changes. The record is kept but hidden from your active work.") }
    }
}

private struct Metric: View {
    let value: Int; let label: String; let tone: Tone
    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            Text("\(value)").font(Theme.serif(28, .bold)).monospacedDigit()
                .foregroundStyle(value == 0 ? Theme.neutral.opacity(0.7) : tone == .neutral ? Theme.ink : tone.color)
            Text(label.uppercased()).font(.system(size: 11.5, weight: .bold)).tracking(1.1).foregroundStyle(Theme.muted)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.horizontal, 12)
        .accessibilityElement(children: .combine)
    }
}

// MARK: Photo card

struct PhotoCard: View {
    @EnvironmentObject var model: AppModel
    let photo: PhotoView
    let session: SessionView
    let isReference: Bool
    var isApprovedReference: Bool = false
    var hidden: Set<String> = []
    @Binding var focus: String?
    @StateObject private var disclosure = Disclosure()

    private var focused: Bool { focus == photo.id }
    private var locked: Bool { model.busy || session.running != nil }
    private var label: String {
        if photo.restoreConflict != nil { return "Restore conflict" }
        if photo.restore?.outcome == "not-restored" { return "Not restored" }
        if photo.state == "applied" { return photo.needsReview ? "Verified · Check photo" : "Verified" }
        if photo.state == "proposed" && photo.needsReview { return "Review edit" }
        if photo.state == "skipped" { return "Unchanged" }
        if photo.state == "flagged" { return "Needs review" }
        return photo.stateLabel
    }
    private var approvable: Bool { photo.isApplicable && session.actions.apply }
    private var isApproved: Bool { (model.approvals[session.id] ?? []).contains(photo.id) }

    var body: some View {
        HStack(alignment: .top, spacing: 14) {
            if session.photos.contains(where: { $0.thumb != nil }) {
                Thumbnail(path: photo.thumb)
                    .overlay(alignment: .bottomLeading) {
                        if !photo.changes.isEmpty {
                            Text(["applied", "apply-mismatch"].contains(photo.state) ? "Before edit" : "Before")
                                .font(.system(size: 10, weight: .semibold)).foregroundStyle(Theme.cream)
                                .padding(.horizontal, 5).padding(.vertical, 2)
                                .background(Theme.ink.opacity(0.78), in: RoundedRectangle(cornerRadius: 4)).padding(5)
                        }
                    }
            }
            if approvable {
                Toggle("Approve edit for \(photo.filename)", isOn: Binding(get: { isApproved }, set: { _ in focus = photo.id; model.toggleApproval(photo, in: session) }))
                    .toggleStyle(CheckboxStyle()).padding(.top, 3).disabled(locked)
                    .accessibilityLabel("Select edit for \(photo.filename)")
            }
            VStack(alignment: .leading, spacing: 7) {
                HStack(spacing: 8) {
                    Text(photo.filename).font(Theme.serif(17)).lineLimit(1).truncationMode(.middle).help(photo.filename).textSelection(.enabled).layoutPriority(1)
                    if !photo.format.isEmpty { Chip(text: photo.format) }
                    if isReference {
                        let name = isApprovedReference ? "Approved reference" : "Scene reference"
                        ViewThatFits(in: .horizontal) {
                            Chip(text: name, systemImage: "scope").fixedSize()
                            Image(systemName: "scope").foregroundStyle(Theme.muted)
                        }
                        .accessibilityLabel(name).help(name)
                    }
                    Spacer(minLength: 8)
                    StatusPill(label: label, tone: photo.needsReview && photoTone(photo.state) != .danger ? .attention : photoTone(photo.state))
                        .fixedSize().help(photo.stateLabel)
                    Menu {
                        Button("Show in Lightroom") { Task { await model.showInLightroom([photo]) } }
                        if session.actions.setReference == true, photo.scene != nil, photo.state != "unsupported",
                           let scene = session.scenes.first(where: { $0.id == photo.scene }) {
                            Button("Keep as scene reference") { Task { await model.setReference(photo, scene: scene, in: session) } }
                                .help("Keep this frame as analyzed. Start a new pass to use a later Lightroom edit. The revised plan needs your approval again.")
                        }
                    } label: { Label("Options for \(photo.filename)", systemImage: "ellipsis.circle").labelStyle(.iconOnly) }
                    .menuStyle(.borderlessButton).fixedSize()
                    .disabled(model.busy || session.running != nil)
                }
                if !photo.changes.isEmpty { ChangeTable(changes: photo.changes, state: photo.state) }
                HStack(alignment: .firstTextBaseline, spacing: 12) {
                    if let summary = photo.editSummary {
                        Text(summary).font(Theme.secondary).foregroundStyle(Theme.ink)
                            .fixedSize(horizontal: false, vertical: true)
                    } else if photo.showReasonInline {
                        Text(thresholdFlag ? reviewPrompt : photo.reason)
                            .font(Theme.secondary).foregroundStyle(Theme.muted)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                    Spacer(minLength: 0)
                    Button { withAnimation(.easeOut(duration: 0.15)) { disclosure.open.toggle() } } label: {
                        HStack(spacing: 5) {
                            Text(disclosure.open ? "Hide details" : "Details")
                            Image(systemName: "chevron.down").font(.system(size: 10, weight: .bold)).rotationEffect(.degrees(disclosure.open ? 180 : 0))
                        }
                    }
                    .buttonStyle(QuietButtonStyle()).fixedSize()
                    .accessibilityLabel((disclosure.open ? "Hide details for " : "Show details for ") + photo.filename)
                }
                if let conflict = photo.restoreConflict {
                    Label(conflict.reason, systemImage: "hand.raised.fill").font(Theme.secondaryStrong).foregroundStyle(Theme.attention)
                }
                if !photo.staleFields.isEmpty {
                    Label("Changed in Lightroom since analysis: " + photo.staleFields.joined(separator: ", "), systemImage: "pencil.circle")
                        .font(Theme.secondaryStrong).foregroundStyle(Theme.attention)
                }
                if let w = photo.write, let outcome = w.outcome, outcome != "verified" {
                    Label(writeSummary(w), systemImage: "exclamationmark.triangle").font(Theme.secondaryStrong).foregroundStyle(Theme.attention)
                }
                if let r = photo.restore, let outcome = r.outcome, outcome != "restored" {
                    Label(r.error ?? "Check the original settings in Lightroom.", systemImage: "arrow.uturn.backward.circle")
                        .font(Theme.secondaryStrong).foregroundStyle(Theme.attention)
                }
                ForEach(visibleWarnings, id: \.self) { warning in
                    Label(warning, systemImage: "exclamationmark.circle").font(Theme.secondaryStrong)
                        .foregroundStyle(photo.needsReview ? Theme.attention : Theme.muted).fixedSize(horizontal: false, vertical: true)
                }
                if disclosure.open { details.padding(.top, 2) }
            }
        }
        .padding(.horizontal, 14).padding(.vertical, 11)
        .background(Theme.card, in: RoundedRectangle(cornerRadius: 12))
        .overlay(RoundedRectangle(cornerRadius: 12)
            .strokeBorder(focused ? Theme.accent : photo.needsReview ? Theme.attention.opacity(0.7) : Theme.line,
                          lineWidth: focused ? 2 : 0.8))
        .contentShape(Rectangle())
        .simultaneousGesture(TapGesture().onEnded { focus = photo.id })
        .accessibilityAddTraits(focused ? .isSelected : [])
        .accessibilityElement(children: .contain)
    }

    private var thresholdFlag: Bool {
        photo.state == "flagged" && photo.reason.hasPrefix("Below the evidence threshold")
    }

    private var reviewPrompt: String {
        if photo.ai?.mixedLighting == true { return "Check skin colour under mixed light." }
        if photo.ai?.backlit == true { return "Check subject brightness against the backlight." }
        if photo.ai?.subjectExposure == "under" { return "Check whether the subject looks too dark." }
        if photo.ai?.subjectExposure == "over" { return "Check whether the subject looks too bright." }
        return "Check exposure and colour in Lightroom."
    }

    private var visibleWarnings: [String] {
        photo.warnings.filter { !hidden.contains($0) && !(photo.showReasonInline && $0 == photo.reason) && (photo.needsReview || !$0.hasPrefix("Mixed light in the frame:")) }
    }

    private func writeSummary(_ w: Outcome) -> String {
        var parts = [String]()
        if let m = w.mismatched, !m.isEmpty { parts.append("Read back differently: " + m.joined(separator: ", ")) }
        if let u = w.unexpected, !u.isEmpty { parts.append("Also changed: " + u.joined(separator: ", ")) }
        if parts.isEmpty, let e = w.error { parts.append(e) }
        return parts.joined(separator: " · ")
    }

    @ViewBuilder private var details: some View {
        VStack(alignment: .leading, spacing: 8) {
            if !photo.reason.isEmpty && (!photo.showReasonInline || thresholdFlag) {
                let source = photo.ai != nil && !thresholdFlag && !isApprovedReference ? "AI assessment · " : ""
                Text(source + photo.reason).font(Theme.secondary).foregroundStyle(Theme.muted).fixedSize(horizontal: false, vertical: true)
            }
            ForEach(photo.rationale, id: \.self) {
                Label($0, systemImage: "arrow.right.circle").font(Theme.secondary).foregroundStyle(Theme.ink)
                    .fixedSize(horizontal: false, vertical: true)
            }
            ForEach(photo.warnings.filter { !hidden.contains($0) && !(photo.showReasonInline && $0 == photo.reason) && !visibleWarnings.contains($0) }, id: \.self) {
                Label($0, systemImage: "info.circle").font(Theme.secondary).foregroundStyle(Theme.muted)
            }
            if let ai = photo.ai {
                HStack(spacing: 6) {
                    ForEach([
                        ai.illuminant.map { "Light: " + Format.words($0) },
                        ai.subjectExposure.map { "Subject: " + Format.words($0) },
                        (ai.skinTone?.verdict ?? ai.skinCast).map { "Skin: " + Format.words($0) },
                        ai.intent.flatMap { $0 == "none" ? nil : "Intent: " + Format.words($0) },
                        (ai.mixedLighting ?? false) ? "Mixed lighting" : nil,
                        (ai.backlit ?? false) ? "Backlit" : nil
                    ].compactMap { $0 }, id: \.self) { Chip(text: $0) }
                }
            }
            if let m = photo.measurement { Text(measurementLine(m)).font(Theme.secondary).foregroundStyle(Theme.muted) }
            if let c = photo.confidence, !thresholdFlag, !photo.rationale.contains(where: { $0.hasPrefix("Model confidence ") }) {
                Text("Model confidence \(Format.percent(c)) · self-reported, uncalibrated")
                    .font(Theme.secondary).foregroundStyle(Theme.muted)
            }
            if let p = photo.prior {
                Text("Already adjusted by an earlier TonePilot session (\(p.keys.joined(separator: ", "))). Limits count from your original values.")
                    .font(Theme.secondary).foregroundStyle(Theme.muted)
            }
            if let e = photo.aiError { Text("AI: " + e).font(Theme.secondary).foregroundStyle(Theme.muted) }
            if let r = photo.restore, let outcome = r.outcome, outcome != "restored" {
                let fields: [String] = (r.wrong ?? []) + (r.unexpected ?? [])
                let value = (["Restore", Format.words(outcome)] + fields).joined(separator: " · ")
                Text(value).font(Theme.secondary).foregroundStyle(Theme.attention)
            }
        }
        .padding(12)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Theme.sunken, in: RoundedRectangle(cornerRadius: 10))
    }

    private func measurementLine(_ m: Measurement) -> String {
        var s = m.subject == "face" ? "Measured \(Format.plural(m.faces, "face"))" : m.subject == "person" ? "Person found, no measurable face" : "No person found"
        if let clip = m.highlightClip { s += " · clipped highlights \(String(format: "%.1f", clip * 100))%" }
        if let after = photo.after, let a = after.subjectLuma, let b = m.subjectLuma, a > 0, b > 0 {
            s += " · after edit, subject " + String(format: "%+.2f EV", log2(a / b))
        }
        return s
    }
}

private struct ChangeTable: View {
    let changes: [ChangeRow]; let state: String
    var body: some View {
        Grid(alignment: .leading, horizontalSpacing: 16, verticalSpacing: 4) {
            ForEach(changes) { c in
                GridRow {
                    Text(c.label).font(Theme.secondary).foregroundStyle(Theme.muted)
                        .frame(minWidth: 96, alignment: .leading)
                    Text(Format.setting(c.key, c.original)).font(Theme.value).foregroundStyle(Theme.muted)
                    Image(systemName: "arrow.right").font(.system(size: 11, weight: .bold)).foregroundStyle(Theme.muted)
                    Text(Format.setting(c.key, c.proposed)).font(Theme.value.weight(.bold)).foregroundStyle(Theme.ink)
                    Text(Format.delta(c.key, from: c.original, to: c.proposed)).font(Theme.value).foregroundStyle(Theme.muted)
                    status(c)
                }
            }
        }
        .padding(.horizontal, 12).padding(.vertical, 7)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Theme.sunken, in: RoundedRectangle(cornerRadius: 9))
        .accessibilityElement(children: .combine)
    }
    @ViewBuilder private func status(_ c: ChangeRow) -> some View {
        if let r = c.restored, state == "restored" {
            Label("restored to " + Format.setting(c.key, r), systemImage: "arrow.uturn.backward").font(Theme.secondaryStrong).foregroundStyle(Theme.muted)
        } else if let a = c.applied, state == "apply-mismatch" || (state == "applied" && c.proposed != a) {
            Label("Read back " + Format.setting(c.key, a), systemImage: "arrow.turn.down.left")
                .font(Theme.secondaryStrong).foregroundStyle(state == "applied" ? Theme.muted : Theme.attention)
        } else { Text("") }
    }
}
