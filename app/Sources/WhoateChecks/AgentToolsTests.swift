// Owner 2026-11-15 (0.1.2, before the first launch): Kimi Code, Open Design and Hermes
// count as AI tools. The core splits Kimi and Hermes sessions out; here Open Design and
// Hermes join the AI apps, and the Hermes gateway (a launchd service) is listed with them.
import Foundation
@testable import WhoateKit

enum AgentToolsTests {
    typealias R10 = Phase10Round10Tests

    static func openDesignHermesAndTheGatewayAreUnderAIAndAgent() throws {
        let job = { (label: String, pid: Int32) -> [String: Any] in
            ownerJSON("service:\(pid)", mem: 600 << 20, kind: "service", pids: [pid], overrides: [
                "label": label, "evidence": [["kind": "launchd_job", "detail": label, "confidence": "certain"]]])
        }
        let kimi = try R10.session("agent:kimi:s1", tool: "kimi", mem: 300 << 20, pid: 5, origin: R10.origin("app", name: "Open Design"))
        let report = try decodeValue(Report.self, reportJSON(owners: [
            ownerJSON("app:io.open-design.desktop", mem: 2 << 30, pids: [1]),
            ownerJSON("app:com.nousresearch.hermes", mem: 800 << 20, pids: [2]),
            job("ai.hermes.gateway", 3),
            job("com.example.sync", 4),
            kimi,
            try R10.session("agent:hermes:pid:6", tool: "hermes", mem: 200 << 20, pid: 6, origin: R10.origin("terminal", name: "Ghostty")),
            ownerJSON("app:com.example.editor", mem: 1 << 30, pids: [7]),
        ]))
        let rows = Phase10Tests.rows(report)
        let home = { (id: String) -> MainCategory? in
            guard let row = rows.first(where: { $0.id == id }) else { return nil }
            return MainWindowModel.category(of: row)
        }
        for id in ["app:io.open-design.desktop", "app:com.nousresearch.hermes", "service:3", "agent:kimi:s1", "agent:hermes:pid:6"] {
            expect(home(id) == .agents, "\(id): \(String(describing: home(id)))")
        }
        expect(home("service:4") == .system && home("app:com.example.editor") == .apps)
        // One home each: the gateway leaves "System" when it joins AI & Agent.
        for r in rows {
            let kinds = [MainCategory.agents, .apps, .orphans, .system].filter { MainWindowModel.matches(r, $0) }
            expect(kinds.count == 1, "\(r.id): \(kinds)")
        }
        expect(MainWindowModel.total(rows, .agents, .zh).text == "3.9G", MainWindowModel.total(rows, .agents, .zh).text)
        expect(MainWindowModel.total(rows, .system, .zh).text == "600M", MainWindowModel.total(rows, .system, .zh).text)
        // It still reads as a background service, under its job label.
        let gateway = try require(rows.first { $0.id == "service:3" })
        expect(gateway.title == "ai.hermes.gateway", gateway.title)
        expect(MainWindowModel.aiServices == ["ai.hermes.gateway"])
    }

    static func kimiAndHermesHaveDisplayNames() throws {
        expect(RowNames.tool("kimi") == "Kimi Code" && RowNames.tool("hermes") == "Hermes")
        expect(RowNames.tool("claude") == "Claude Code" && RowNames.tool("opencode") == "opencode")
        // A session without a title is named by its tool and folder (R25), never by the raw id.
        for (tool, name) in [("kimi", "Kimi Code"), ("hermes", "Hermes")] {
            let session = try decodeValue(Owner.self, try R10.session("agent:\(tool):pid:5", tool: tool, mem: 1 << 20, pid: 5,
                                                                      origin: R10.origin("app", name: "Open Design")))
            expect(RowNames.title(session, .zh) == "\(name) · oss-atlas", RowNames.title(session, .zh))
        }
    }
}
