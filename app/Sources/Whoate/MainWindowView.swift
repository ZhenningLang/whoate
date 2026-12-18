// Three-column main window (app/DESIGN.md): sidebar of kinds and filters,
// the panel's own rows in the middle, details on the right; two columns on the
// "why slow" page. Selection, sort and the window/activation plumbing
// (MainWindows) are shared with the panel.
import AppKit
import SwiftUI
import WhoateKit

struct MainWindowView: View {
    @Bindable var model: AppModel
    let mainWindows: MainWindows

    private var language: Language { model.language }
    private var closing: Bool { (model.close != .idle || model.batchClose != .idle) && model.closeOrigin == .main }
    /// While a signal is out the sheet stays up: the answer comes back to it.
    private var busy: Bool {
        switch model.batchClose {
        case .validating, .running, .forcing: return true
        default: break
        }
        return switch model.close {
        case .running, .forcing: true
        default: false
        }
    }
    private var closeSheet: Binding<Bool> {
        Binding(get: { closing }, set: { if !$0 && closing { model.dismissClose() } })
    }

    var body: some View {
        columns
        // R16: the close confirmation over the whole window, the three columns dimmed behind it,
        // and the toolbar too (AppKit's, outside SwiftUI's overlay).
        .overlay { if closing { CloseDim().rowFrame("close", "dim") } }
        .onChange(of: closing) { TitlebarDim.set(mainWindows.all.first, on: closing) }
        .sheet(isPresented: closeSheet) {
            CloseCard(model: model).frame(width: 440).interactiveDismissDisabled(busy)
                .coordinateSpace(.named(RowFrames.space))
                .onPreferenceChange(RowFrames.self) { if WhoateApp.automation.stateFile != nil { RowFrames.sheet = $0 } }
        }
        .toolbar {
            ToolbarItemGroup(placement: .primaryAction) {
                HostToolbar(model: model)
            }
        }
        .safeAreaInset(edge: .top, spacing: 0) { if model.firstLaunchBanner { FirstLaunchBanner(model: model) } }
        .frame(minWidth: 960, minHeight: 600)
        .environment(\.curveGapLimit, model.profile.gapLimit)
        .coordinateSpace(.named(RowFrames.space))
        .onPreferenceChange(RowFrames.self) { frames in
            // Its own file: the panel window writes WHOATE_UI_LAYOUT_FILE itself.
            if let path = WhoateApp.automation.layoutFile { RowFrames.write(frames, to: path + ".main") }
            if WhoateApp.automation.stateFile != nil { RowFrames.main = frames }
        }
        .background(RefreshVisibility { model.setVisible(main: $0) }.frame(width: 0, height: 0))
        .background(WindowReporter { window in
            mainWindows.register(window)
            automationMainWindow(window)
        }.frame(width: 0, height: 0))
        // The landing may be decided before the window appears, or only after it (U-BEH-2).
        .onAppear { model.applyDefaultTarget() }
        .onChange(of: model.pendingDefaultTarget) { model.applyDefaultTarget() }
    }

    /// The one place that decides the columns (U-SPK-7): if switching loses the list's
    /// width or selection, only this changes, to three columns with the middle one collapsed.
    @ViewBuilder private var columns: some View {
        if model.category == .why {
            NavigationSplitView {
                sidebar
            } detail: {
                WhySlowView(model: model)
            }
        } else {
            NavigationSplitView {
                sidebar
            } content: {
                OwnerListView(model: model)
                    .navigationSplitViewColumnWidth(min: 320, ideal: 360, max: 480)
            } detail: {
                DetailView(model: model)
            }
        }
    }

    private var sidebar: some View {
        SidebarView(model: model, mainWindows: mainWindows)
            .navigationSplitViewColumnWidth(min: 180, ideal: 200, max: 260)
    }
}

/// R16 (review round 7): the toolbar lives in AppKit's titlebar container, which a
/// SwiftUI overlay never reaches; the same dim goes over it while the close sheet is up.
enum TitlebarDim {
    static let id = NSUserInterfaceItemIdentifier("whoate.titlebarDim")

    static func container(_ window: NSWindow?) -> NSView? {
        var view = window?.standardWindowButton(.closeButton)?.superview
        while let current = view, !String(describing: type(of: current)).contains("TitlebarContainer") {
            view = current.superview
        }
        return view
    }

    @MainActor static func set(_ window: NSWindow?, on: Bool) {
        guard let titlebar = container(window) else { return }
        titlebar.subviews.first { $0.identifier == id }?.removeFromSuperview()
        guard on else { return }
        let dim = NSView(frame: titlebar.bounds)
        dim.identifier = id
        dim.wantsLayer = true
        dim.layer?.backgroundColor = NSColor.black.withAlphaComponent(0.4).cgColor
        dim.autoresizingMask = [.width, .height]
        titlebar.addSubview(dim, positioned: .above, relativeTo: nil)
    }

    /// Automation only: the dim's height over the titlebar, 0 when it is not there.
    @MainActor static func height(_ window: NSWindow) -> Int {
        Int(container(window)?.subviews.first { $0.identifier == id }?.frame.height ?? 0)
    }
}

/// Toolbar: the diagnosis's conclusion or the pressure pill, and used/total/swap; in CPU
/// mode the panel's CPU header.
struct HostToolbar: View {
    let model: AppModel
    var body: some View {
        let language = model.language
        let header = WhyPage.header(model.report?.host, sort: model.sort, diagnosis: model.diagnosis, language)
        let level = WhyPage.headerLevel(model.diagnosis) ?? Self.level(model.report?.host?.pressure, sort: model.sort)
        HStack(spacing: 12) {
            // A diagnosis can name a long session: the pill stops here, and the hover has it whole.
            Pill(text: header.headline, level: level, symbol: Self.symbol(level))
                .frame(maxWidth: Self.pillWidth)
                .help(header.help ?? "")
            if model.sort == .cpu, let detail = header.detail {
                Text(detail).font(.callout).monospacedDigit().foregroundStyle(.secondary)
            } else if let host = model.report?.host {
                // R21: physical memory used / total · %, the compressor's share of it, swap used / total · %,
                // in two short lines so the Memory/CPU control always keeps its place (review round 8 A:B1).
                VStack(alignment: .trailing, spacing: 0) {
                    Text(MemoryWording.physical(host, language) + " · " + MemoryWording.compressed(host, language))
                    Text(MemoryWording.swap(host, language))
                }
                .font(.caption).monospacedDigit().foregroundStyle(.secondary).lineLimit(1)
                .help(MemoryWording.hostHelp(language))
            }
        }
        .fixedSize()
    }

    static func level(_ pressure: Pressure?, sort: SortKey) -> Level {
        guard sort == .memory else { return .ok }
        switch pressure {
        case .critical: return .act
        case .warn: return .watch
        default: return .ok
        }
    }
    static func symbol(_ level: Level) -> String? {
        switch level {
        case .act: return "exclamationmark.triangle.fill"
        case .watch: return "exclamationmark.circle.fill"
        default: return nil
        }
    }
    /// The longest fixed conclusion (English, whyMemory) measures 308 wide offscreen; this
    /// leaves room for the symbol. Change it with that sentence.
    static let pillWidth: CGFloat = 340
}

struct SidebarView: View {
    @Bindable var model: AppModel
    let mainWindows: MainWindows
    var body: some View {
        let language = model.language
        let rows = model.rows(limit: .max)
        let selection = Binding<MainCategory?>(get: { model.category }, set: { if let c = $0 { model.selectCategory(c) } })
        List(selection: selection) {
            whyItem
            // R23: the kinds' totals are their rows' footprints, as in the list.
            // Owner 2026-11-06: the Memory/CPU switch heads the owner groups, in place of their
            // title, and left the toolbar (where English collapsed it into the overflow menu).
            // A row without a tag, not a section header: a header grows a collapse chevron beside it.
            Section {
                SortPicker(model: model).padding(.vertical, 4)
                ForEach([MainCategory.all, .tmux, .agents, .apps, .orphans, .system], id: \.self) { item($0, rows) }
            }
            Section(L10n.text(.sectionFilters, language)) {
                ForEach([MainCategory.needsAction, .growing], id: \.self) { item($0, rows) }
            }
        }
        .listStyle(.sidebar)
        // Owner 2026-10-28: the version at the bottom left, settings at the bottom right.
        .safeAreaInset(edge: .bottom) {
            HStack {
                VersionLink(language: language)
                Spacer(minLength: 8)
                Button { mainWindows.openSettings() } label: { Image(systemName: "gearshape") }
                    .buttonStyle(.borderless).foregroundStyle(.secondary)
                    .help(L10n.text(.settingsTitle, language)).accessibilityLabel(L10n.text(.settingsTitle, language))
            }
            .padding(.horizontal, 16).padding(.vertical, 10)
        }
    }

    /// U-BEH-2: above the groups and without a total, with a dot when there is a problem.
    private var whyItem: some View {
        let category = MainCategory.why
        let language = model.language
        return HStack(spacing: 6) {
            Label(WhyPage.name(model.diagnosis?.state, language: language), systemImage: category.symbol)
            Spacer(minLength: 4)
            if model.diagnosis?.state.isProblem == true {
                Circle().fill(.orange).frame(width: 8, height: 8)
                    .accessibilityLabel(L10n.text(.whyDotLabel, language))
            }
        }
        .tag(category)
    }

    private func item(_ category: MainCategory, _ rows: [PanelRow]) -> some View {
        let total = model.report == nil ? nil : MainWindowModel.total(rows, category, model.language, sort: model.sort)
        return Label(category.title(model.language), systemImage: category.symbol)
            .badge(Text(total?.text ?? "").monospacedDigit())
            .help(total?.help ?? "")
            .tag(category)
    }
}

/// The main window's Memory/CPU switch. Same model.sort as the panel: switching here switches there.
struct SortPicker: View {
    @Bindable var model: AppModel
    var body: some View {
        let language = model.language
        Picker("", selection: $model.sort) {
            Text(L10n.text(.sortMemory, language)).tag(SortKey.memory)
            Text(L10n.text(.sortCPU, language)).tag(SortKey.cpu)
        }
        .pickerStyle(.segmented).labelsHidden()
        .frame(maxWidth: .infinity)
        // What the switch orders: the groups below it and their totals.
        .accessibilityLabel(L10n.text(model.sort == .cpu ? .cpuSectionOwners : .memSectionOwners, language))
    }
}

struct OwnerListView: View {
    @Bindable var model: AppModel
    var body: some View {
        let language = model.language
        let listed = model.report.map { report in
            model.rows(limit: .max).filter { MainWindowModel.matches($0, model.category) }
        } ?? []
        // tmux lists panes; a pane's sessions fold under it.
        let rows = model.category == .tmux
            ? MainWindowModel.tmuxList(MainWindowModel.tmuxGroups(listed, sort: model.sort), expanded: model.expandedPanes)
            : listed.map { MainWindowModel.TmuxItem(row: $0) }
        let count = rows.filter { !$0.isChild }.count
        let metric = L10n.text(model.sort == .memory ? .sortMemory : .sortCPU, language)
        VStack(spacing: 0) {
            HStack {
                // R21: in memory order the number is the footprint, and the header says so.
                Text(model.sort == .memory ? L10n.format(.memListHeader, language, "\(count)")
                     : L10n.format(.ownersCount, language, "\(count)") + " · " + L10n.format(.sortedBy, language, metric))
                Spacer()
                Text(L10n.text(.last30Minutes, language))
            }
            .font(.subheadline).foregroundStyle(.secondary)
            .padding(.horizontal, 16).padding(.top, 8).padding(.bottom, model.sort == .memory ? 2 : 8)
            // R21: what the number is, defined on a line of its own (it does not fit beside the count).
            if model.sort == .memory {
                Text(L10n.text(.memPanelCaption, language)).font(.caption).foregroundStyle(.secondary)
                    .frame(maxWidth: .infinity, alignment: .leading).padding(.horizontal, 16).padding(.bottom, 8)
            }
            Divider()
            ScrollViewReader { proxy in
                List(selection: $model.selectedOwnerID) {
                    ForEach(rows) { item in
                        HStack(alignment: .top, spacing: 4) {
                            if item.childCount > 0 {
                                Button { model.togglePane(item.id) } label: {
                                    Image(systemName: item.expanded ? "chevron.down" : "chevron.right")
                                        .font(.caption.weight(.semibold)).foregroundStyle(.secondary)
                                        .frame(width: 16, height: 24).contentShape(Rectangle())
                                }
                                .buttonStyle(.plain)
                                .help(item.expanded ? L10n.text(.paneCollapse, language)
                                      : L10n.format(.paneExpand, language, "\(item.childCount)"))
                                .accessibilityLabel(item.expanded ? L10n.text(.paneCollapse, language)
                                                    : L10n.format(.paneExpand, language, "\(item.childCount)"))
                            } else if model.category == .tmux {
                                Color.clear.frame(width: item.isChild ? 36 : 16, height: 1)
                            }
                            MainRowView(row: item.row, sort: model.sort, language: language, own: item.own,
                                        physicalTotal: model.report?.host?.memTotalBytes)
                        }
                        .tag(item.id)
                        // Rows on screen get full histories on the next refresh.
                        .onAppear { model.setMainRow(item.id, visible: true) }
                        .onDisappear { model.setMainRow(item.id, visible: false) }
                    }
                }
                .listStyle(.inset)
                .onHover { model.setListHovered($0) }
                .onChange(of: model.scrollRequest) { scroll(proxy) }
                .onAppear { scroll(proxy) }
            }
        }
    }

    /// R9: a selection whoate made (not a click here) is scrolled to the centre once.
    /// The category's rows are laid out first; the second try covers a window still opening.
    private func scroll(_ proxy: ScrollViewProxy) {
        guard let request = model.scrollRequest, request.serial != model.scrolledSerial else { return }
        model.scrolledSerial = request.serial
        for delay in [0.05, 0.4] {
            DispatchQueue.main.asyncAfter(deadline: .now() + delay) { proxy.scrollTo(request.id, anchor: .center) }
        }
    }
}

/// Same content as a panel row: title and value, subtitle and the other metric, pill and curve.
struct MainRowView: View {
    let row: PanelRow
    let sort: SortKey
    let language: Language
    /// tmux list: the pane alone, when `row` adds its sessions.
    var own: PanelRow? = nil
    /// The machine's physical memory, for the size next to a suggestion (review 11-25 H1).
    var physicalTotal: UInt64? = nil
    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack(alignment: .firstTextBaseline, spacing: 8) {
                RowName(category: MainWindowModel.category(of: row), title: row.title, language: language)
                Spacer(minLength: 8)
                ValueText(row: row, sort: sort, language: language)
                // Owner 2026-10-28: "total (physical + compressed/swap)", as the list header defines.
                if sort == .memory, let parts = MemoryWording.parts(row) {
                    Text(parts).font(.caption).monospacedDigit().foregroundStyle(.secondary).fixedSize()
                }
            }
            HStack(alignment: .firstTextBaseline, spacing: 8) {
                Text(row.subtitle).font(.callout).foregroundStyle(.secondary).lineLimit(1).truncationMode(row.source == .swarm ? .tail : .middle)
                Spacer(minLength: 8)
                Group {
                    if sort == .memory {
                        HStack(spacing: 4) { Text("CPU"); MemoryText(memory: row.cpu(language)) }
                    } else {
                        // R21: labelled like the CPU number in memory order.
                        HStack(spacing: 4) {
                            Text(L10n.text(.memFootprint, language)); MemoryText(memory: row.memory(language))
                            // Review 10-29: the split follows the memory number, in either order.
                            if let parts = MemoryWording.parts(row) { Text(parts).font(.caption).monospacedDigit() }
                        }
                        .fixedSize()
                    }
                }
                .font(.callout).foregroundStyle(.secondary)
            }
            HStack(spacing: 8) {
                Pill(row: row)
                // Owner 2026-11-25 (review H1): a suggestion says how big its row is next to the machine.
                if row.level == .act || row.level == .watch, let share = MemoryWording.share(row, physicalTotal: physicalTotal, language) {
                    Text(share).font(.caption).monospacedDigit().foregroundStyle(.secondary).lineLimit(1)
                }
                Spacer(minLength: 8)
                if let own {
                    Text(L10n.format(.paneOwn, language, (sort == .memory ? own.memory(language) : own.cpu(language)).text))
                        .font(.caption).monospacedDigit().foregroundStyle(.secondary).fixedSize()
                }
                Sparkline(points: row.history, color: Palette.tint(row.level), language: language, metric: sort,
                          hasHistory: row.source == .owner)
                    .frame(width: 72, height: 16).clipped()
            }
        }
        .padding(.vertical, 4)
    }
}

/// Automation only. main-window mode parks the window in the main screen's
/// bottom-right corner, so the focus switch in the QA12 check (Finder) does
/// not happen to cover it; WHOATE_UI_WINDOW_FILE receives its line.
@MainActor func automationMainWindow(_ window: NSWindow) {
    let automation = WhoateApp.automation
    if automation.mainWindow, let width = automation.mainWidth {
        window.setContentSize(NSSize(width: width, height: window.contentLayoutRect.height))
    }
    if automation.mainWindow, let screen = NSScreen.main?.visibleFrame {
        window.setFrameOrigin(NSPoint(x: screen.maxX - window.frame.width - 8, y: screen.minY + 8))
    }
    guard let path = automation.windowFile else { return }
    let size = window.frame.size
    appendLine("main\t\(window.windowNumber)\t\(Int(size.width))\t\(Int(size.height))\t"
        + "\(window.backingScaleFactor)\t\(ProcessInfo.processInfo.processIdentifier)\t-\n",
        to: path, failure: "window_file_failed")
}

/// Phase 11 first launch, when no menu bar item could be pointed at: where whoate lives.
struct FirstLaunchBanner: View {
    let model: AppModel
    var body: some View {
        HStack(spacing: 12) {
            Image(systemName: "menubar.arrow.up.rectangle").foregroundStyle(.secondary)
            Text(L10n.text(.firstLaunchBanner, model.language)).font(.callout)
            Spacer(minLength: 8)
            Button(L10n.text(.gotIt, model.language)) { model.firstLaunchBanner = false }
        }
        .padding(.horizontal, 16).padding(.vertical, 8)
        .background(.bar)
        .overlay(alignment: .bottom) { Divider() }
    }
}
