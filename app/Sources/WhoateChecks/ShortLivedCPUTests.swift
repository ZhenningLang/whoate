import Foundation
import CWhoate
@testable import WhoateKit

enum ShortLivedCPUTests {
    static func qa10_bothViewsAttachCPUHover() throws {
        for path in ["app/Sources/Whoate/PanelView.swift", "app/Sources/Whoate/MainWindowView.swift"] {
            let source = String(decoding: try repoFile(path), as: UTF8.self)
            expect(source.contains(".help(header.help ?? \"\")"), "CPU hover binding missing: \(path)")
            expect(!source.contains("Text(header.help"), "CPU attribution must not be visible body: \(path)")
        }
    }
    static func qa4c_lightweightHostOmitsAttribution() throws {
        for _ in 0..<2 {
            let object = try require(JSONSerialization.jsonObject(with: take(whoate_host_json())) as? [String: Any])
            let host = try require(object["host"] as? [String: Any])
            let cpu = try require(host["cpu"] as? [String: Any])
            expect(cpu["attributed_pct"] == nil && cpu["unattributed_pct"] == nil)
        }
    }
    @MainActor static func qa8_readableCPUDrivesPlainAndSmoothedOrder() throws {
        var group = swarmJSON("group", mem: 1, count: 20)
        group["cpu_pct_readable"] = 320
        group["unknown_cpu_count"] = 1
        let report = try decodeValue(Report.self, reportJSON(owners: [
            ownerJSON("unknown", mem: 1, cpu: nil),
            ownerJSON("known", mem: 1, cpu: 40),
            ownerJSON("partial", mem: 1, cpu: nil, overrides: ["cpu_pct_readable": 310, "unknown_cpu_count": 1]),
        ], swarms: [group]))
        let rows = Panel.rows(report, sort: .cpu, language: .zh, limit: 10)
        expect(rows.map(\.id) == [report.swarms[0].id, "partial", "known", "unknown"])
        let partial = try require(rows.first { $0.id == "partial" })
        expect(partial.cpu(.zh).text.hasPrefix("≥ "))
        expect(rows.last?.cpu(.zh).text == "—")
        var order = CPUOrder()
        order.record(AppModel.cpuValues(report), at: 0)
        expect(order.order == [report.swarms[0].id, "partial", "known", "unknown"])
        order.record(AppModel.cpuValues(report), at: 2)
        expect(order.average("partial") == 310 && order.average("unknown") == nil)
    }

    static func sample(withNewFields: Bool) throws -> Report {
        var owner = ownerJSON("o", mem: 1, cpu: 300)
        var swarm = swarmJSON("s", mem: 1, count: 20, cpu: 100)
        var cpu: [String: Any] = ["status": "fresh", "usage_pct": 50, "load_1m": 1,
                                  "logical_cores": 10, "reason": NSNull()]
        if withNewFields {
            owner["cpu_children_pct"] = 200
            swarm["cpu_children_pct"] = 100
            cpu["attributed_pct"] = 300
            cpu["unattributed_pct"] = 200
        }
        var report = reportJSON(owners: [owner], swarms: [swarm])
        var host = try require(report["host"] as? [String: Any])
        host["cpu"] = cpu
        report["host"] = host
        return try decodeValue(Report.self, report)
    }

    static func qa10_cpuHoverOnlyShowsAttributionForFullReportData() throws {
        let report = try sample(withNewFields: true)
        expect(report.owners[0].cpuChildrenPct == 200)
        expect(report.swarms[0].cpuChildrenPct == 100)
        expect(report.host?.cpu?.attributedPct == 300 && report.host?.cpu?.unattributedPct == 200)
        let zhHeader = Panel.header(report.host, sort: .cpu, .zh)
        let zh = try require(zhHeader.help)
        expect(zhHeader.detail?.contains("\n") == false)
        expect(zhHeader.detail?.contains("已归属") == false && zhHeader.detail?.contains("未归属") == false)
        expect(zh.components(separatedBy: "\n").contains("已归属 3.0 核"), zh)
        expect(zh.components(separatedBy: "\n").contains("未归属 2.0 核"), zh)
        let en = try require(Panel.header(report.host, sort: .cpu, .en).help)
        expect(en.contains("Attributed 3.0 cores\nUnattributed 2.0 cores"), en)
        let old = try sample(withNewFields: false)
        expect(old.owners[0].cpuChildrenPct == nil && old.swarms[0].cpuChildrenPct == nil)
        expect(old.host?.cpu?.attributedPct == nil && old.host?.cpu?.unattributedPct == nil)
        expect(Panel.header(old.host, sort: .cpu, .zh).help == nil)
        expect(Panel.header(report.host, sort: .memory, .zh).help == nil)
        expect(Panel.header(report.host, sort: .memory, .zh).detail == nil)
    }
}
