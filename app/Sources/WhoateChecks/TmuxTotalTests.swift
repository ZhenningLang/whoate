// Owner 2026-11-13 (overturns R24's "one category per row" for tmux only): the tmux kind
// adds what runs in a live pane, agent sessions included, so its sidebar number reads as
// "what tmux holds". A session there still belongs to AI & Agent first (colour, pill,
// double-click target), and the slowdown memory bars, which must add up, fold tmux into
// "other" instead of counting a session twice.
import Foundation
@testable import WhoateKit

enum TmuxTotalTests {
    typealias R10 = Phase10Round10Tests

    static func report() throws -> Report {
        try decodeValue(Report.self, reportJSON(owners: [
            ownerJSON("pane:%1", mem: 12 << 20, kind: "tmux_pane", pids: [1], overrides: [
                "label": "main:1.0", "origin": R10.origin("tmux", pane: "%1", alive: true, target: "main:1.0")]),
            try R10.session("session:a", tool: "claude", mem: 1 << 30, pid: 2,
                            origin: R10.origin("tmux", pane: "%1", alive: true, target: "main:1.0")),
            // A session outside tmux (a terminal tab) and one whose pane closed stay out of tmux.
            try R10.session("session:b", tool: "codex", mem: 512 << 20, pid: 3, origin: R10.origin("terminal", name: "Ghostty")),
            try R10.session("session:c", tool: "kilo", mem: 256 << 20, pid: 4, origin: R10.origin("tmux", pane: "%9", alive: false)),
            ownerJSON("app:com.example.editor", mem: 2 << 30, pids: [5]),
        ]))
    }

    static func tmuxAddsTheSessionsInItsPanes() throws {
        let rows = Phase10Tests.rows(try report())
        let tmux = rows.filter { MainWindowModel.matches($0, .tmux) }.map(\.id).sorted()
        expect(tmux == ["pane:%1", "session:a"], "\(tmux)")
        expect(MainWindowModel.total(rows, .tmux, .zh).text == "1.0G", MainWindowModel.total(rows, .tmux, .zh).text)
        // AI & Agent keeps every session; the two kinds overlap on session:a only.
        let agents = rows.filter { MainWindowModel.matches($0, .agents) }.map(\.id).sorted()
        expect(agents == ["session:a", "session:b", "session:c"], "\(agents)")
        // Each row still has one home: a session in a pane is AI & Agent's.
        for (id, home) in [("pane:%1", MainCategory.tmux), ("session:a", .agents), ("session:b", .agents),
                           ("session:c", .agents), ("app:com.example.editor", .apps)] {
            let row = try require(rows.first { $0.id == id })
            expect(MainWindowModel.category(of: row) == home, "\(id): \(String(describing: MainWindowModel.category(of: row)))")
        }
        expect(MainWindowModel.select("session:a", rows: rows).0 == .agents)
    }

    static func memoryBarsFoldTmuxIntoOther() throws {
        let rows = Phase10Tests.rows(try report())
        let host = try require(try WhySlowTests.report().host)
        for bar in [WhyPage.physicalMeter(host, rows: rows, language: .zh), WhyPage.pagedMeter(host, rows: rows, language: .zh)] {
            let kinds: [MainCategory?] = bar.segments.map { $0.category }
            expect(!kinds.contains(MainCategory.tmux), "\(kinds)")
        }
    }

    // Owner 2026-11-14: the tmux list shows panes only; a pane's number adds its sessions,
    // which sit folded under it until the pane is expanded.
    static func tmuxListNestsSessionsUnderPanes() throws {
        let rows = Phase10Tests.rows(try report())
        let groups = MainWindowModel.tmuxGroups(rows, sort: .memory)
        expect(groups.map(\.head.id) == ["pane:%1"], "\(groups.map(\.head.id))")
        let group = try require(groups.first)
        expect(group.children.map(\.id) == ["session:a"], "\(group.children.map(\.id))")
        expect(group.head.memBytes == (12 << 20) + (1 << 30), "\(group.head.memBytes)")
        expect(group.own?.memBytes == 12 << 20, "own")
        expect(group.head.memory(.zh).text == MainWindowModel.total(rows, .tmux, .zh).text)
        // Collapsed: heads only. Expanded: the pane, then its sessions.
        expect(MainWindowModel.tmuxList(groups, expanded: []).map(\.row.id) == ["pane:%1"])
        let open = MainWindowModel.tmuxList(groups, expanded: ["pane:%1"])
        expect(open.map(\.row.id) == ["pane:%1", "session:a"] && open.map(\.isChild) == [false, true], "\(open.map(\.row.id))")
        expect(open[0].childCount == 1 && open[0].expanded && !MainWindowModel.tmuxList(groups, expanded: [])[0].expanded)
    }

    /// Two panes order by what they hold; a session whose pane has no row of its own stands alone.
    static func tmuxListOrdersByCombinedAndKeepsLoneSessions() throws {
        let report = try decodeValue(Report.self, reportJSON(owners: [
            ownerJSON("pane:%1", mem: 900 << 20, kind: "tmux_pane", pids: [1], overrides: [
                "label": "main:1.0", "origin": R10.origin("tmux", pane: "%1", alive: true, target: "main:1.0")]),
            ownerJSON("pane:%2", mem: 10 << 20, kind: "tmux_pane", pids: [2], overrides: [
                "label": "main:2.0", "origin": R10.origin("tmux", pane: "%2", alive: true, target: "main:2.0")]),
            try R10.session("session:a", tool: "claude", mem: 1 << 30, pid: 3,
                            origin: R10.origin("tmux", pane: "%2", alive: true, target: "main:2.0")),
            try R10.session("session:b", tool: "kilo", mem: 300 << 20, pid: 4,
                            origin: R10.origin("tmux", pane: "%2", alive: true, target: "main:2.0")),
            try R10.session("session:lone", tool: "kilo", mem: 50 << 20, pid: 5,
                            origin: R10.origin("tmux", pane: "%3", alive: true, target: "main:3.0")),
        ]))
        let rows = Phase10Tests.rows(report)
        let groups = MainWindowModel.tmuxGroups(rows, sort: .memory)
        expect(groups.map(\.head.id) == ["pane:%2", "pane:%1", "session:lone"], "\(groups.map(\.head.id))")
        expect(groups[0].children.map(\.id) == ["session:a", "session:b"], "children by size")
        expect(groups[2].children.isEmpty && groups[2].own == nil)
        let sum = groups.reduce(UInt64(0)) { $0 + $1.head.memBytes }
        expect(sum == rows.filter { MainWindowModel.matches($0, .tmux) }.reduce(UInt64(0)) { $0 + $1.memBytes }, "heads add up to the sidebar")
    }
}
