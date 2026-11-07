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
                Text(WhyPage.eyebrow(model.report, state: model.diagnosis?.state, interval: model.profile.visible, language: language))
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
        .background(Style.pageBackground)
    }

    @ViewBuilder private func conclusion(_ headline: String, _ detail: String) -> some View {
        Text(headline).font(.largeTitle.weight(.bold)).fixedSize(horizontal: false, vertical: true)
        Text(detail).font(.body).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
    }

    @ViewBuilder private func page(_ diagnosis: Diagnosis) -> some View {
        conclusion(diagnosis.headline, diagnosis.explanation)
        let rows = model.rows(limit: .max)
        let meters = WhyPage.meters(model.report, rows: rows, diagnosis: diagnosis, language: language)
        if !meters.isEmpty {
            VStack(alignment: .leading, spacing: 12) {
                ForEach(Array(meters.enumerated()), id: \.offset) { _, meter in
                    WhyMeterView(meter: meter)
                }
            }
            .styleCard()
        }
        if let heading = WhyPage.heading(count: diagnosis.suggestions.count, state: diagnosis.state, language: language) {
            HStack(alignment: .firstTextBaseline, spacing: 16) {
                Text(heading.title).font(.title3.weight(.semibold)).fixedSize()
                Spacer(minLength: 0)
                if let note = heading.note {
                    Text(note).font(.callout).foregroundStyle(.secondary).multilineTextAlignment(.trailing)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
        }
        ForEach(Array(diagnosis.suggestions.enumerated()), id: \.element.id) { index, s in
            suggestion(s, number: index + 1, rows: rows)
        }
        if let tail = diagnosis.tail {
            Text(tail).font(.body.weight(.medium)).fixedSize(horizontal: false, vertical: true)
        }
        if case .calm = diagnosis.state {
            Text(L10n.text(.whyStillSlow, language)).font(.title3.weight(.semibold))
        }
        ForEach(diagnosis.notes, id: \.self) { note in
            Text(WhyPage.linked(note, language: language)).font(.callout).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
        }
    }

    private func suggestion(_ s: Suggestion, number: Int, rows: [PanelRow]) -> some View {
        let look = WhyPage.look(s, report: model.report, rows: rows, language: language)
        return VStack(alignment: .leading, spacing: 12) {
            HStack(alignment: .top, spacing: 16) {
                RankCircle(number: number, size: 40, font: .title3.weight(.bold))
                VStack(alignment: .leading, spacing: 4) {
                    if let category = look.category, let name = look.name {
                        CategoryPill(category: category, name: name, language: language).padding(.bottom, 4)
                    }
                    Text(s.title).font(.title2.weight(.semibold)).fixedSize(horizontal: false, vertical: true)
                    Text(s.cost).font(.callout).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                    if !look.tags.isEmpty {
                        HStack(spacing: 8) {
                            ForEach(Array(look.tags.enumerated()), id: \.offset) { _, tag in SmallTag(tag: tag) }
                        }
                        .padding(.top, 4)
                    }
                }
                Spacer(minLength: 12)
                VStack(alignment: .trailing, spacing: 4) {
                    Text(s.amount).font(.title.weight(.semibold)).monospacedDigit()
                    if let note = look.amountNote {
                        Text(note).font(.caption).monospacedDigit().foregroundStyle(.secondary)
                    }
                    action(s).padding(.top, 4)
                }
                .fixedSize()
            }
            .contentShape(Rectangle())
            .onTapGesture { if expands(s) { model.toggleSuggestion(s.id) } }
            if expands(s), model.whyExpanded.contains(s.id) { expansion(s) }
            if let notice = model.whyJumpNotice, notice.id == s.id {
                Text(notice.text).font(.callout).foregroundStyle(.orange).fixedSize(horizontal: false, vertical: true)
            }
        }
        .styleCard()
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
            // Red and filled like the details' close, and never the default (R2).
            Button(role: .destructive) {
                if let id = s.ownerIDs.first { model.requestClose(id, from: .main) }
            } label: {
                Text(title)
            }
            .buttonStyle(.borderedProminent).tint(.red)
        case .cpu(let pane?):
            Button(title) {
                Task { model.finishWhyJump(await TmuxJump.perform(pane: pane, language: language), for: s.id) }
            }
            .stylePrimaryButton()
        case .cpu(nil):
            Button(title) { if let id = s.ownerIDs.first { model.select(id) } }
                .stylePrimaryButton()
        case .restart, .browserTabs, .idleSessions:
            Button(title) { model.toggleSuggestion(s.id) }
                .stylePrimaryButton()
        }
    }

    @ViewBuilder private func expansion(_ s: Suggestion) -> some View {
        switch s.kind {
        case .restart(let command):
            Text(L10n.text(.whyRestartNote, language)).font(.callout).foregroundStyle(.secondary)
            Text(command).font(.body.monospaced()).textSelection(.enabled).styleCommand()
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
            HStack(alignment: .firstTextBaseline, spacing: 8) {
                // The label is for VoiceOver: a click on the words opens the session, it does not check it.
                Toggle(isOn: Binding(get: { !model.idleDeselected.contains(row.id) },
                                     set: { model.setIdleSession(row.id, selected: $0) })) {
                    Text(row.name)
                }
                .toggleStyle(.checkbox).labelsHidden()
                ownerLink(row)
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

    /// A line's title (U-BEH-14): its owner's details in "all", inside whoate; never a tmux jump.
    private func ownerLink(_ row: WhyDetailRow) -> some View {
        Button { model.showOwner(row.id) } label: {
            Text(row.name).font(.callout).lineLimit(1).truncationMode(.middle)
        }
        .buttonStyle(.link)
    }

    private func detailRows(_ rows: [WhyDetailRow]) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(L10n.text(.whyListCaption, language)).font(.caption).foregroundStyle(.secondary)
            ForEach(rows) { row in
                HStack(alignment: .firstTextBaseline) {
                    ownerLink(row)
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
            if !meter.segments.isEmpty {
                WhyBar(meter: meter, height: 26)
                WhyLegend(meter: meter)
            }
            if let note = meter.note {
                Text(note).font(.caption).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            }
        }
    }
}

/// A bar of the page. No words on it: WhyLegend names the segments (U-BEH-14).
struct WhyBar: View {
    let meter: WhyMeter
    let height: CGFloat

    var body: some View {
        GeometryReader { geo in
            HStack(spacing: 0) {
                ForEach(Array(meter.segments.enumerated()), id: \.offset) { _, segment in
                    Rectangle()
                        .fill(meter.fill(segment))
                        .opacity(meter.opacity(segment))
                        .frame(width: geo.size.width * segment.fraction)
                        .help(segment.text)
                }
                Spacer(minLength: 0)
            }
        }
        .frame(height: height)
        .background(.quaternary)
        .clipShape(RoundedRectangle(cornerRadius: min(height / 2, 8)))
    }
}

/// Each segment's name and value under the bar, in the bar's colours; a narrow segment is listed too.
struct WhyLegend: View {
    let meter: WhyMeter
    var body: some View {
        WhyLegendFlow {
            ForEach(Array(meter.segments.enumerated()), id: \.offset) { _, segment in
                HStack(spacing: 4) {
                    RoundedRectangle(cornerRadius: 1.5)
                        .fill(meter.fill(segment))
                        .opacity(meter.opacity(segment))
                        .frame(width: 8, height: 8)
                    Text(segment.text).font(.caption.weight(segment.focused ? .semibold : .regular)).monospacedDigit()
                        .lineLimit(1).truncationMode(.middle).foregroundStyle(.secondary)
                }
            }
        }
    }
}

/// Left to right, then the next line: SwiftUI has no wrapping stack. An item wider than a line is
/// offered the line's width, and its text shortens itself.
struct WhyLegendFlow: Layout {
    private static let spacing: CGFloat = 12
    private static let lineSpacing: CGFloat = 2

    private func arrange(_ subviews: Subviews, width: CGFloat) -> (size: CGSize, items: [(origin: CGPoint, width: CGFloat)]) {
        var x: CGFloat = 0, y: CGFloat = 0, lineHeight: CGFloat = 0, right: CGFloat = 0
        var items: [(origin: CGPoint, width: CGFloat)] = []
        for subview in subviews {
            let size = subview.sizeThatFits(.unspecified)
            let itemWidth = min(size.width, width)
            if x > 0 && x + itemWidth > width {
                x = 0; y += lineHeight + Self.lineSpacing; lineHeight = 0
            }
            items.append((CGPoint(x: x, y: y), itemWidth))
            right = max(right, x + itemWidth)
            x += itemWidth + Self.spacing
            lineHeight = max(lineHeight, size.height)
        }
        return (CGSize(width: right, height: y + lineHeight), items)
    }

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        arrange(subviews, width: proposal.width ?? .infinity).size
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        let items = arrange(subviews, width: bounds.width).items
        for (subview, item) in zip(subviews, items) {
            subview.place(at: CGPoint(x: bounds.minX + item.origin.x, y: bounds.minY + item.origin.y),
                          proposal: ProposedViewSize(width: item.width, height: nil))
        }
    }
}

private extension WhyMeter {
    /// A kind's colour (Style.tint), memory's two grays (the panel header's), or quiet for the
    /// CPU bar's "other" and "unattributed".
    func fill(_ segment: Segment) -> AnyShapeStyle {
        switch segment.gray {
        case .used: AnyShapeStyle(Palette.used)
        case .compressed: AnyShapeStyle(Palette.compressed)
        case nil: segment.category == nil ? AnyShapeStyle(.quaternary) : AnyShapeStyle(Style.tint(segment.category))
        }
    }
    /// A focused segment stands out from its neighbours, which may share its colour.
    func opacity(_ segment: Segment) -> Double {
        !segment.focused && segments.contains(where: \.focused) ? 0.55 : 1
    }
}
