// The "why slow" page (docs/specs/v0.1.2-why-slow/mockups/main-*.html): the conclusion,
// two bars, what to do first and what it adds up to. A thin view: every number and
// sentence comes from Diagnosis or WhyPage, and its state lives in AppModel (no @State
// under Command Line Tools). whoate never runs a suggestion for you.
import SwiftUI
import WhoateKit

struct WhySlowView: View {
    @Bindable var model: AppModel
    private var language: Language { model.language }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                Text(WhyPage.eyebrow(model.report, interval: model.profile.visible, language: language))
                    .font(.subheadline).foregroundStyle(.secondary)
                if model.engineFailed && model.report == nil {
                    conclusion(L10n.text(.engineFailed, language), L10n.text(.engineRetrying, language))
                } else if let diagnosis = model.diagnosis {
                    page(diagnosis)
                } else {
                    conclusion(L10n.text(.whyJudging, language), L10n.text(.whyJudgingDetail, language))
                }
            }
            .padding(24)
            .frame(maxWidth: .infinity, alignment: .leading)
        }
    }

    @ViewBuilder private func conclusion(_ headline: String, _ detail: String) -> some View {
        Text(headline).font(.title)
        Text(detail).font(.body).fixedSize(horizontal: false, vertical: true)
    }

    @ViewBuilder private func page(_ diagnosis: Diagnosis) -> some View {
        conclusion(diagnosis.headline, diagnosis.explanation)
        let rows = model.rows(limit: .max)
        ForEach(Array(WhyPage.meters(model.report, rows: rows, diagnosis: diagnosis, language: language).enumerated()), id: \.offset) { _, meter in
            WhyMeterView(meter: meter)
        }
        if let heading = WhyPage.heading(count: diagnosis.suggestions.count, state: diagnosis.state, language: language) {
            HStack(alignment: .firstTextBaseline, spacing: 8) {
                Text(heading.title).font(.title3.weight(.semibold))
                if let note = heading.note { Text(note).font(.callout).foregroundStyle(.secondary) }
            }
        }
        ForEach(Array(diagnosis.suggestions.enumerated()), id: \.element.id) { index, s in
            suggestion(s, number: index + 1)
        }
        if let tail = diagnosis.tail {
            Text(tail).font(.body.weight(.medium)).fixedSize(horizontal: false, vertical: true)
        }
        if case .calm = diagnosis.state {
            Text(L10n.text(.whyStillSlow, language)).font(.title3.weight(.semibold))
        }
        ForEach(diagnosis.notes, id: \.self) { note in
            Text(note).font(.callout).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
        }
    }

    private func suggestion(_ s: Suggestion, number: Int) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(alignment: .firstTextBaseline, spacing: 12) {
                Text("\(number)").font(.headline).monospacedDigit().foregroundStyle(.secondary)
                VStack(alignment: .leading, spacing: 2) {
                    Text(s.title).font(.headline).fixedSize(horizontal: false, vertical: true)
                    Text(s.cost).font(.callout).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                }
                Spacer(minLength: 12)
                VStack(alignment: .trailing, spacing: 2) {
                    Text(s.amount).font(.headline).monospacedDigit()
                    if let secondary = s.secondary {
                        Text(secondary).font(.caption).monospacedDigit().foregroundStyle(.secondary)
                    }
                }
                .fixedSize()
                action(s).fixedSize()
            }
            .contentShape(Rectangle())
            .onTapGesture { if expands(s) { model.toggleSuggestion(s.id) } }
            if expands(s), model.whyExpanded.contains(s.id) { expansion(s) }
            if let notice = model.whyJumpNotice, notice.id == s.id {
                Text(notice.text).font(.callout).foregroundStyle(.orange).fixedSize(horizontal: false, vertical: true)
            }
        }
        .padding(12)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(.quinary, in: RoundedRectangle(cornerRadius: 8))
    }

    private func expands(_ s: Suggestion) -> Bool {
        switch s.kind {
        case .restart, .browserTabs, .idleSessions: true
        case .closeOwner, .cpu: false
        }
    }

    @ViewBuilder private func action(_ s: Suggestion) -> some View {
        let title = WhyPage.buttonTitle(s.kind, language)
        switch s.kind {
        case .closeOwner:
            // A bordered button ignores tint on macOS: the title itself is red, and never the default (R2).
            Button(role: .destructive) {
                if let id = s.ownerIDs.first { model.requestClose(id, from: .main) }
            } label: {
                Text(title).foregroundStyle(.red)
            }
            .tint(.red)
        case .cpu(let pane?):
            Button(title) {
                Task { model.finishWhyJump(await TmuxJump.perform(pane: pane, language: language), for: s.id) }
            }
        case .cpu(nil):
            Button(title) { if let id = s.ownerIDs.first { model.select(id) } }
        case .restart, .browserTabs, .idleSessions:
            Button(title) { model.toggleSuggestion(s.id) }
        }
    }

    @ViewBuilder private func expansion(_ s: Suggestion) -> some View {
        switch s.kind {
        case .restart(let command):
            Text(L10n.text(.whyRestartNote, language)).font(.callout).foregroundStyle(.secondary)
            Text(command).font(.body.monospaced()).textSelection(.enabled)
        case .browserTabs:
            detailRows(WhyPage.browserParts(s, report: model.report, language: language))
            Text(L10n.text(.whyTabsNote, language)).font(.callout).foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
        case .idleSessions:
            idleList()
        case .closeOwner, .cpu:
            EmptyView()
        }
    }

    @ViewBuilder private func idleList() -> some View {
        let candidates = model.idleSessions?.candidates ?? []
        Text(L10n.text(.whyListCaption, language)).font(.caption).foregroundStyle(.secondary)
        ForEach(WhyPage.idleRows(candidates, language: language)) { row in
            HStack(alignment: .firstTextBaseline, spacing: 12) {
                Toggle(isOn: Binding(get: { !model.idleDeselected.contains(row.id) },
                                     set: { model.setIdleSession(row.id, selected: $0) })) {
                    Text(row.name).lineLimit(1).truncationMode(.middle)
                }
                .toggleStyle(.checkbox)
                Spacer(minLength: 8)
                if let detail = row.detail { Text(detail).font(.callout).monospacedDigit().foregroundStyle(.secondary) }
                Text(row.value).font(.callout).monospacedDigit()
            }
        }
        if let notice = model.unknownIdleNotice {
            Text(notice).font(.callout).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
        }
        Button(role: .destructive) {
            model.requestSelectedBatchClose()
        } label: {
            Text(L10n.text(.whyCloseSelected, language)).foregroundStyle(.red)
        }
        .tint(.red)
        .disabled(model.selectedIdleIDs.isEmpty)
    }

    private func detailRows(_ rows: [WhyDetailRow]) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(L10n.text(.whyListCaption, language)).font(.caption).foregroundStyle(.secondary)
            ForEach(rows) { row in
                HStack(alignment: .firstTextBaseline) {
                    Text(row.name).font(.callout)
                    Spacer(minLength: 8)
                    Text(row.value).font(.callout).monospacedDigit()
                }
            }
        }
    }
}

/// A sentence above and below a bar on the page.
struct WhyMeterView: View {
    let meter: WhyMeter
    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack(alignment: .firstTextBaseline) {
                Text(meter.head).font(.callout.weight(.medium)).monospacedDigit()
                Spacer(minLength: 8)
                if let trailing = meter.trailing {
                    Text(trailing).font(.callout).monospacedDigit().foregroundStyle(.secondary)
                }
            }
            if !meter.segments.isEmpty { WhyBar(meter: meter, height: 22, showsLabels: true) }
            if let note = meter.overNote {
                Text(note).font(.caption).monospacedDigit().foregroundStyle(.secondary)
            }
        }
    }
}

/// The bar itself; the panel draws the same one small and without words. System colours
/// only: grays by rank, orange for the one thing to look at, yellow past physical memory.
struct WhyBar: View {
    let meter: WhyMeter
    let height: CGFloat
    let showsLabels: Bool
    private static let ranks = [0.6, 0.42, 0.28, 0.18]

    var body: some View {
        GeometryReader { geo in
            HStack(spacing: 0) {
                ForEach(Array(meter.segments.enumerated()), id: \.offset) { index, segment in
                    let tint = segment.focused ? Color.orange.opacity(0.5)
                        : Color(nsColor: .systemGray).opacity(Self.ranks[min(index, Self.ranks.count - 1)])
                    tint
                        .overlay(alignment: .leading) {
                            if showsLabels && segment.showsLabel {
                                Text(segment.text).font(.caption).monospacedDigit().lineLimit(1).padding(.horizontal, 6)
                            }
                        }
                        .clipped()
                        .frame(width: geo.size.width * segment.fraction)
                        .help(segment.text)
                }
                Spacer(minLength: 0)
            }
            .overlay(alignment: .leading) {
                if let limit = meter.limitFraction {
                    // Past this line programs live on compression and swap (U-DEC-4).
                    Color.yellow.opacity(0.22).frame(width: geo.size.width * (1 - limit)).offset(x: geo.size.width * limit)
                    Color.yellow.frame(width: 2).offset(x: geo.size.width * limit)
                }
            }
        }
        .frame(height: height)
        .background(.quaternary)
        .clipShape(RoundedRectangle(cornerRadius: min(height / 2, 4)))
    }
}
