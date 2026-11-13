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
}
