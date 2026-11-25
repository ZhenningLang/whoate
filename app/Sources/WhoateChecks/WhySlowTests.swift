import Foundation
@testable import WhoateKit

enum WhySlowTests {
    static let gib: UInt64 = 1 << 30
    static let mib: UInt64 = 1 << 20

    static func host(pressure: String = "normal", swapIn: Double? = 0, swapOut: Double? = 0,
                     system: Double? = 10, usage: Double? = 20, cores: Int? = 10) -> [String: Any] {
        ["mem_total_bytes": 24 * gib, "mem_used_bytes": 20 * gib, "compressed_bytes": 10 * gib,
         "wired_bytes": gib, "swap_used_bytes": 12 * gib, "pressure": pressure,
         "swap_in_bytes_per_s": swapIn as Any? ?? NSNull(), "swap_out_bytes_per_s": swapOut as Any? ?? NSNull(),
         "cpu": ["status": "fresh", "usage_pct": usage as Any? ?? NSNull(),
                 "system_pct": system as Any? ?? NSNull(), "logical_cores": cores as Any? ?? NSNull()]]
    }

    static func report(_ owners: [[String: Any]] = [], host: [String: Any]? = host(),
                       swarms: [[String: Any]] = []) throws -> Report {
        var json = reportJSON(owners: owners, swarms: swarms)
        json["host"] = host as Any? ?? NSNull()
        return try decodeValue(Report.self, json)
    }

    static func session(_ id: String, mem: UInt64 = 400 * mib, pids: [Int32] = [101]) -> [String: Any] {
        ownerJSON(id, mem: mem, cpu: 1, level: "act", rule: "idle-agent", kind: "agent_session", pids: pids,
                  overrides: ["agent": ["tool": "claude", "session_id": id, "status": "idle",
                                         "last_activity_at": "2026-10-14T17:40:00+08:00",
                                         "idle_seconds": 7200, "stale": false, "confidence": "certain"]])
    }

    static func part(_ name: String, mem: UInt64, unknown: Int = 0) -> [String: Any] {
        ["name": name, "mem_bytes": mem, "unknown_mem_count": unknown, "process_count": 1, "pids": [201]]
    }

    static func memoryScenario() throws -> Report {
        // Byte arithmetic: 5.4 + 5.1 + 2.0 = 12.5; 51.7 - 12.5 - 24 = 15.2 GiB.
        let service = ownerJSON("system:fseventsd", mem: 5_798_205_850, cpu: 90, level: "act", rule: "system.fseventsd", kind: "system")
        let chrome = ownerJSON("app:com.google.Chrome", mem: 6 * gib, level: "act", overrides: [
            "parts": [part("Tab processes", mem: 3_221_225_472), part("GPU", mem: gib)]])
        let brave = ownerJSON("app:com.brave.Browser", mem: 6 * gib, level: "act", overrides: [
            "parts": [part("标签页进程", mem: 2_254_857_830)]])
        let sessions = (1...5).map { session("s\($0)", mem: 429_496_730, pids: [Int32(100 + $0)]) }
        let small = ownerJSON("orphan:small", mem: 600 * mib, level: "act", kind: "orphan")
        let subtotal = ([service, chrome, brave, small] + sessions).reduce(UInt64(0)) { $0 + ($1["mem_bytes"] as! UInt64) }
        let rest = ownerJSON("app:rest", mem: 55_512_452_301 - subtotal)
        return try report([service, chrome, brave, small, rest] + sessions,
                          host: host(pressure: "warn", swapIn: 240_000_000, swapOut: 240_000_000),
                          swarms: [swarmJSON("overlap", mem: 12 * gib, count: 9)])
    }

    static func qa3_memoryScenario() throws {
        let diagnosis = Diagnosis.make(try memoryScenario(), language: .zh)
        expect(diagnosis.state == .memoryShort)
        expect(diagnosis.suggestions.map(\.id) == ["restart:system:fseventsd", "browser-tabs", "idle-sessions"])
        expect(diagnosis.suggestions.map(\.kind) == [.restart(command: "sudo killall fseventsd"), .browserTabs, .idleSessions])
        expect(diagnosis.suggestions.map(\.ownerIDs) == [["system:fseventsd"], ["app:com.brave.Browser", "app:com.google.Chrome"], ["s1", "s2", "s3", "s4", "s5"]])
        expect(diagnosis.suggestions.map(\.amountBytes) == [5_798_205_850, 5_476_083_302, 2_147_483_650])
        expect(diagnosis.tail?.contains("12.5G") == true)
        expect(diagnosis.tail?.contains("39.2G") == true)
        expect(diagnosis.tail?.contains("仍超出物理内存 15.2G") == true)
        for language in [Language.zh, .en] {
            let d = Diagnosis.make(try memoryScenario(), language: language)
            expect(d.suggestions.map(\.secondary) == (language == .zh
                ? ["还可释放 0.9 核 CPU", "Brave + Chrome", "共 5 个"]
                : ["May also free 0.9 cores", "Brave + Chrome", "5 sessions in total"]))
            expect(d.suggestions[1].cost.contains(language == .zh ? "未保存的网页内容会丢失" : "Unsaved webpage content will be lost"))
            expect(d.suggestions[2].cost.contains(language == .zh ? "方便后续 resume" : "resume it later"))
            var unknownCPU = try memoryScenario()
            unknownCPU.owners[0].cpuPct = nil
            expect(Diagnosis.make(unknownCPU, language: language).suggestions.first?.secondary == nil)
            for pct in [0.0, 1.5, 4.9] {
                unknownCPU.owners[0].cpuPct = pct
                expect(Diagnosis.make(unknownCPU, language: language).suggestions.first?.secondary == nil,
                       "a CPU saving rounded to zero is not a useful secondary figure")
            }
        }
    }

    static func walkthrough_printsEveryPart() throws {
        var scenario = try memoryScenario()
        scenario.owners.append(try decodeValue(Owner.self, ownerJSON("system:kernel_task", mem: gib, cpu: 150, rule: "system.kernel_task", kind: "system")))
        let text = try walkthroughText(scenario, language: .zh)
        let diagnosis = Diagnosis.make(scenario, language: .zh)
        expect(diagnosis.suggestions.count == 3 && !diagnosis.notes.isEmpty && diagnosis.tail != nil)
        expect(text.contains("判断: memoryShort"))
        var parts = [diagnosis.headline, diagnosis.explanation, diagnosis.tail ?? "missing tail"] + diagnosis.notes
        for s in diagnosis.suggestions { parts += [s.title, s.cost, s.amount, s.secondary ?? "missing secondary"] }
        parts.append("sudo killall fseventsd")
        let meters = WhyPage.meters(scenario, rows: Phase10Tests.rows(scenario), diagnosis: diagnosis, language: .zh)
        expect(meters.count == 3)
        for meter in meters { parts += [meter.head] + meter.segments.map(\.text) }
        expect(meters.first?.head.contains("物理内存") == true)
        expect(meters.dropFirst().first?.head.contains("压缩和 SWAP") == true)
        for part in parts { expect(text.contains(part), "missing: \(part)") }

        let line = try require(text.split(separator: "\n").first { $0.hasPrefix("WHY_JSON ") })
        let json = try require(try JSONSerialization.jsonObject(with: Data(line.dropFirst("WHY_JSON ".count).utf8)) as? [String: Any])
        expect(json["state"] as? String == "memoryShort")
        expect(json["unknownCount"] as? Int == 0)
        let host = try require(json["host"] as? [String: Any])
        expect(host["swap_in_bytes_per_s"] as? Double == 240_000_000)
        expect(host["swap_out_bytes_per_s"] as? Double == 240_000_000)
        expect(host["system_pct"] as? Double == 10)
        let items = try require(json["suggestions"] as? [[String: Any]])
        expect(items.compactMap { $0["id"] as? String } == diagnosis.suggestions.map(\.id))
        expect(items.compactMap { $0["kind"] as? String } == ["restart", "browserTabs", "idleSessions"])
        expect(items.compactMap { $0["amountBytes"] as? UInt64 } == diagnosis.suggestions.compactMap(\.amountBytes))
        expect(items.compactMap { $0["ownerIDs"] as? [String] } == diagnosis.suggestions.map(\.ownerIDs))
    }

    static func walkthrough_rejectsBadInput() {
        for bad in ["not json", "{}", "{\"schema\":\"whoate/v1\"}"] {
            do {
                let text = try walkthroughText(Data(bad.utf8), language: .zh)
                fail("accepted \(bad): \(text)")
            } catch {}
        }
    }

    static func qa1_thresholds() throws {
        let cases: [(String, Double, Double, MachineState)] = [
            ("normal", 100_000_000, 20, .calm(tight: false)),
            ("warn", 19_999_999, 20, .calm(tight: true)),
            ("warn", 20_000_000, 20, .memoryShort), ("warn", 20_000_001, 20, .memoryShort),
            ("warn", 20_000_000, 99, .memoryShort), ("critical", 0, 99, .memoryShort),
            ("normal", 0, 79.9, .calm(tight: false)), ("normal", 0, 80, .cpuBusy),
        ]
        for (pressure, io, usage, want) in cases {
            try expect(Diagnosis.make(report(host: host(pressure: pressure, swapIn: io, usage: usage)), language: .zh).state == want,
                   "\(pressure) io=\(io) usage=\(usage)")
        }
        // Owner 2026-11-25 overturned "known zero paging stays tight": kernel CPU with a large
        // swap is memory evidence on its own (UserReviewTests). A small kernel share stays tight.
        let zero = Diagnosis.make(try report(host: host(pressure: "warn", system: 70)), language: .zh)
        expect(zero.state == .memoryShort, "\(zero.state)")
        let quiet = Diagnosis.make(try report(host: host(pressure: "warn", system: 29.9)), language: .zh)
        expect(quiet.state == .calm(tight: true))
        expect(quiet.explanation.contains("内存偏紧"))
    }

    static func qa2_missingEvidence() throws {
        try expect(Diagnosis.make(report(host: host(pressure: "future_pressure")), language: .en).state == .judging)
        try expect(Diagnosis.make(report(host: nil), language: .en).state == .judging)
        for pressure in ["warn", "critical"] {
            let value = Diagnosis.make(try report(host: host(pressure: pressure, swapIn: nil, swapOut: nil, system: nil)), language: .en)
            expect(value.state == .judging, pressure)
            expect(!value.explanation.contains("0B") && !value.explanation.contains("0 cores"))
        }
        for missingInput in [true, false] {
            for system in [29.9, 30.0] {
                for used: UInt64 in [6 * gib - 1, 6 * gib, 6 * gib + 1] {
                    var h = host(pressure: "warn", swapIn: missingInput ? nil : 0, swapOut: missingInput ? 0 : nil, system: system)
                    h["swap_used_bytes"] = used
                    let want: MachineState = system >= 30 && used >= 6 * gib ? .memoryShort : .calm(tight: true)
                    try expect(Diagnosis.make(report(host: h), language: .zh).state == want, "single missing / \(system) / \(used)")
                }
            }
        }
        try expect(Diagnosis.make(report(host: host(pressure: "warn", swapIn: nil, swapOut: nil, system: 30)), language: .en).state == .memoryShort)
        var h = host()
        h["cpu"] = NSNull()
        try expect(Diagnosis.make(report(host: h), language: .en).state == .calm(tight: false))
        h["pressure"] = "warn"
        try expect(Diagnosis.make(report(host: h), language: .en).state == .calm(tight: true), "known zero remains known without CPU")
        h["swap_in_bytes_per_s"] = NSNull()
        try expect(Diagnosis.make(report(host: h), language: .en).state == .judging)
        let missingRate = Diagnosis.make(try report(host: host(pressure: "warn", swapIn: nil, swapOut: nil, system: 10)), language: .en)
        expect(missingRate.explanation == "Memory is tight", missingRate.explanation)
    }

    static func cpuOwner(_ id: String = "session", cpu: Double? = 620, overrides: [String: Any] = [:]) -> [String: Any] {
        var extra: [String: Any] = ["cpu_children_pct": 580,
                                  "origin": ["tmux_pane": "%1581", "pane_alive": true]]
        extra.merge(overrides) { _, new in new }
        return ownerJSON(id, mem: gib, cpu: cpu, kind: "agent_session", overrides: extra)
    }

    static func qa5_cpuUnitsAndRouting() throws {
        let h = host(usage: 96)
        let d = Diagnosis.make(try report([cpuOwner()], host: h), language: .zh)
        expect(d.state == .cpuBusy)
        expect(d.headline == "CPU 已满，主要来自 session")
        try expect(Diagnosis.make(report([cpuOwner()], host: h), language: .en).headline == "CPU is full, mainly from session")
        expect(d.explanation.contains("9.6"))
        let s = try require(d.suggestions.first)
        expect(s.kind == .cpu(pane: "%1581") && s.amountBytes == nil && s.amount == "6.2 核")
        expect(s.secondary?.contains("62%") == true)
        expect(d.notes.contains { $0.contains("5.8") && $0.contains("已计入") })
        for pct in [287.9, 288, 400, 620] {
            let value = Diagnosis.make(try report([cpuOwner(cpu: pct)], host: h), language: .en)
            expect(value.suggestions.count == (pct >= 288 ? 1 : 0), "30% busy threshold \(pct)")
        }
        for pct in [99.9, 100] {
            let value = Diagnosis.make(try report([cpuOwner(cpu: pct)], host: host(usage: 80).merging([
                "cpu": ["status": "fresh", "usage_pct": 80, "system_pct": 0, "logical_cores": 2]]) { _, n in n }), language: .en)
            expect(value.suggestions.count == (pct >= 100 ? 1 : 0), "one core threshold")
        }
        for origin: [String: Any] in [["tmux_pane": "%bad", "pane_alive": true], ["tmux_pane": "%1", "pane_alive": false], [:]] {
            let value = Diagnosis.make(try report([cpuOwner(overrides: ["origin": origin])], host: h), language: .en)
            expect(value.suggestions.first?.kind == .cpu(pane: nil))
        }
        let lower = Diagnosis.make(try report([cpuOwner(cpu: nil, overrides: ["cpu_pct_readable": 620, "unknown_cpu_count": 1])], host: h), language: .en)
        expect(lower.suggestions.first?.amount == "≥ 6.2 cores")
        expect(lower.suggestions.first?.secondary?.contains("≥") == true)
        for system in [47.9, 48.0] {
            let value = Diagnosis.make(try report([cpuOwner()], host: host(system: system, usage: 96)), language: .zh)
            expect(value.headline.contains("主要在系统内核") == (system >= 48))
        }
        let none = Diagnosis.make(try report([cpuOwner(cpu: 100)], host: h), language: .zh)
        expect(none.headline == "CPU 已满")
        try expect(Diagnosis.make(report([cpuOwner(cpu: 100)], host: h), language: .en).headline == "CPU is full")
        expect(none.tail?.contains("无明显 CPU 占用异常程序") == true)
        let many = (1...5).map { cpuOwner("c\($0)", cpu: Double(700 - $0 * 10)) }
        try expect(Diagnosis.make(report(many, host: h), language: .en).suggestions.map(\.ownerIDs) == [["c1"], ["c2"], ["c3"]])
        var systemOwner = cpuOwner(); systemOwner["kind"] = "system"
        try expect(Diagnosis.make(report([systemOwner], host: h), language: .en).suggestions.isEmpty)
        var app = cpuOwner(); app["kind"] = "app"
        try expect(Diagnosis.make(report([app], host: h), language: .en).suggestions.count == 1, "CPU inspect is not memory close")
        var noCores = h; noCores["cpu"] = ["status": "fresh", "usage_pct": 96]
        let unknown = Diagnosis.make(try report([cpuOwner()], host: noCores), language: .en)
        expect(unknown.suggestions.isEmpty && unknown.explanation.contains("unavailable"))
        expect(unknown.tail?.contains("the core count is unavailable") == true && unknown.tail?.contains("No program stands out") == false)
        var service = cpuOwner("user-background-service"); service["kind"] = "service"
        let background = Diagnosis.make(try report([service], host: h), language: .en)
        expect(background.suggestions.first?.ownerIDs == ["user-background-service"])
        service["verdict"] = ["level": "act", "rule": "system.fseventsd", "text": "t"]
        try expect(Diagnosis.make(report([service], host: h), language: .en).suggestions.isEmpty)
    }

    static func qa4_memoryCandidates() throws {
        let h = host(pressure: "critical")
        let baseline = ownerJSON("work", mem: 500 * mib, level: "act", rule: "leak-suspect", kind: "orphan")
        try expect(Diagnosis.make(report([baseline], host: h), language: .zh).suggestions.first?.kind == .closeOwner)
        for (field, value) in [("kind", "app"), ("kind", "system"), ("kind", "service"), ("verdict", "ok")] {
            var changed = baseline
            changed[field] = field == "verdict" ? ["level": value, "rule": "leak-suspect", "text": "t"] : value
            try expect(Diagnosis.make(report([changed], host: h), language: .en).suggestions.isEmpty, "\(field)=\(value)")
        }
        var small = baseline; small["mem_bytes"] = 500 * mib - 1
        try expect(Diagnosis.make(report([small], host: h), language: .en).suggestions.isEmpty)
        let browsers = ["com.google.Chrome", "com.brave.Browser"]
        for (index, bundle) in browsers.enumerated() {
            let tabName = index == 0 ? "标签页进程" : "Tab processes"
            let browser = ownerJSON("app:\(bundle)", mem: 10 * gib, level: "act", overrides: ["parts": [part(tabName, mem: gib)]])
            let good = Diagnosis.make(try report([browser], host: h), language: .en)
            expect(good.suggestions.count == 1 && good.suggestions[0].amountBytes == gib)
            expect(good.suggestions[0].secondary == (index == 0 ? "Chrome" : "Brave"))
            expect(!good.suggestions[0].cost.contains(index == 0 ? "Brave" : "Chrome"))
            for name in ["GPU", "Extensions", "扩展进程"] {
                var changed = browser; changed["parts"] = [part(name, mem: gib)]
                try expect(Diagnosis.make(report([changed], host: h), language: .en).suggestions.isEmpty, "part=\(name)")
            }
            var other = browser; other["id"] = "app:other.browser"
            try expect(Diagnosis.make(report([other], host: h), language: .en).suggestions.isEmpty)
        }
        let ties = ["d", "b", "a", "c"].map { ownerJSON($0, mem: gib, level: "act", kind: "orphan") }
        try expect(Diagnosis.make(report(ties, host: h), language: .en).suggestions.map(\.id) == ["close:a", "close:b", "close:c"])
        let noAction = Diagnosis.make(try report([], host: h), language: .zh)
        expect(noAction.suggestions.isEmpty && noAction.tail?.contains("很抱歉，暂时无法给出建议") == true)
        let service = ownerJSON("service", mem: gib, level: "act", rule: "system.fseventsd", kind: "system")
        let command = Diagnosis.make(try report([service], host: h), language: .en).suggestions.first?.kind
        expect(command == .restart(command: "sudo killall fseventsd"))
        let kernel = ownerJSON("kernel", mem: gib, cpu: 100, level: "act", rule: "system.kernel_task", kind: "system")
        let kd = Diagnosis.make(try report([kernel], host: h), language: .zh)
        expect(kd.suggestions.isEmpty && kd.notes.contains { $0.contains("kernel_task") && $0.contains("无法直接做出处理") })
        var below = kernel; below["cpu_pct"] = 99.9
        try expect(Diagnosis.make(report([below], host: h), language: .en).notes.isEmpty)
        for (count, bytes, want) in [(9, 100 * mib, false), (10, 100 * mib, true), (1, 6 * gib - 1, false), (1, 6 * gib, true)] {
            let sessions = (0..<count).map { session("s\($0)", mem: bytes) }
            let result = Diagnosis.make(try report(sessions, host: h), language: .en)
            expect(result.notes.contains { $0.contains("agent sessions") } == want)
        }
        let bigSession = session("big", mem: gib)
        let grouped = Diagnosis.make(try report([bigSession], host: h), language: .en)
        expect(grouped.suggestions.map(\.id) == ["idle-sessions"], "a >=500MiB session is not counted again as a single close")
        var nonRecoverable = bigSession
        var agent = bigSession["agent"] as! [String: Any]; agent["session_id"] = " "; nonRecoverable["agent"] = agent
        let noRecovery = Diagnosis.make(try report([nonRecoverable], host: h), language: .en)
        expect(noRecovery.suggestions.count == 1 && !noRecovery.suggestions[0].cost.contains("resumed later"))
        for usage in [20.0, 96.0] {
            for rate in [0.0, 500_000, 19_999_999, 20_000_000, 200_000_000] {
                let paging = Diagnosis.make(try report(host: host(pressure: "critical", swapIn: rate, usage: usage)), language: .en)
                expect(paging.explanation.contains("High CPU may be related") == (usage >= 80 && rate >= 20_000_000),
                       "paging CPU attribution requires both busy CPU and substantial paging")
            }
        }
        let oversizedRate = Diagnosis.make(try report(host: host(pressure: "critical", swapIn: 1e30)), language: .en)
        expect(oversizedRate.explanation.contains("Paging rate unavailable"), "unrepresentable rate is not converted to UInt64")
    }

    static func qa6_incompleteTotals() throws {
        let h = host(pressure: "critical")
        for mode in ["owner", "part", "session"] {
            var owner = mode == "session" ? session("s", mem: gib) : ownerJSON("o", mem: gib, level: "act", kind: "orphan")
            if mode == "part" {
                owner = ownerJSON("app:com.google.Chrome", mem: 2 * gib, overrides: ["parts": [part("Tab processes", mem: gib, unknown: 1)]])
            } else { owner["unknown_mem_count"] = 1 }
            let value = Diagnosis.make(try report([owner], host: h), language: .zh)
            expect(value.suggestions.first?.readIncomplete == true)
            expect(value.suggestions.first?.amount.hasPrefix("≥") == true)
            expect(value.tail?.contains("≥") == true && value.tail?.contains("无法算出剩余占用") == true)
            expect(!((value.tail ?? "").contains("不超过物理内存")))
        }
        let unread = ownerJSON("unread", mem: 0, overrides: ["unknown_mem_count": 1])
        let all = Diagnosis.make(try report([unread], host: h), language: .en)
        expect(all.explanation.hasPrefix("Programs need —"), "unknown demand is not a zero; known zero swap rate is valid")
        expect(([all.tail].compactMap { $0 } + all.notes).contains { $0.contains("Sorry, there is no suggestion right now") })
        let known = Diagnosis.make(try report([ownerJSON("a", mem: gib, level: "act", kind: "orphan")], host: h), language: .zh)
        expect(known.tail?.contains("不超过物理内存") == true)
        var largeSession = session("large", mem: 6 * gib); largeSession["unknown_mem_count"] = 1
        let sessions = Diagnosis.make(try report([largeSession], host: h), language: .en)
        expect(sessions.notes.contains { $0.contains("agent sessions") && $0.contains("≥") })
        var partial = try memoryScenario()
        let unrelated = try require(partial.owners.firstIndex { $0.id == "app:rest" })
        partial.owners[unrelated].unknownMemCount = 1
        for language in [Language.zh, .en] {
            let lower = Diagnosis.make(partial, language: language)
            expect(lower.suggestions.allSatisfy { !$0.readIncomplete })
            expect(lower.tail?.contains("≥ 39.2G") == true)
            expect(lower.tail?.contains("≥ 15.2G") == true)
            expect(lower.tail?.contains(language == .zh ? "仍超出物理内存" : "still") == true,
                   "unknown unrelated owner cannot erase a proven shortfall")
            for unknown in [0, 1] {
                let noAction = Diagnosis.make(try report([ownerJSON("large-app", mem: 30 * gib,
                    overrides: ["unknown_mem_count": unknown])], host: h), language: language)
                let tail = try require(noAction.tail)
                expect(noAction.suggestions.isEmpty)
                expect(tail.contains(language == .zh ? "很抱歉，暂时无法给出建议" : "Sorry, there is no suggestion right now"))
                expect(!tail.contains("做完") && !tail.contains("0B") && !tail.contains("After all of these"))
            }
            let uncertain = Diagnosis.make(try report([
                ownerJSON("unknown-saving", mem: 30 * gib, level: "act", kind: "orphan", overrides: ["unknown_mem_count": 1]),
                ownerJSON("background-app", mem: 30 * gib),
            ], host: h), language: language)
            let tail = try require(uncertain.tail)
            expect(uncertain.suggestions.count == 1 && uncertain.suggestions[0].readIncomplete)
            expect(tail.contains("≥ 60.0G") && tail.contains("≥ 30.0G"))
            expect(tail.contains(language == .zh ? "无法算出剩余占用" : "remaining footprint is unknown"))
            expect(!tail.contains("仍超出物理内存") && !tail.contains("above physical memory") && !tail.contains("不超过物理内存") && !tail.contains("within physical memory"),
                   "unknown savings do not prove a shortfall even when the readable remainder exceeds physical memory")
        }
    }

    static func qa7_trackerTransitions() throws {
        let calm = Diagnosis.make(try report(), language: .zh)
        let memory = Diagnosis.make(try memoryScenario(), language: .zh)
        let cpu = Diagnosis.make(try report([cpuOwner()], host: host(usage: 96)), language: .zh)
        let judging = Diagnosis.make(try report(host: nil), language: .zh)
        var tracker = DiagnosisTracker()
        expect(tracker.update(judging) == judging)
        expect(tracker.update(judging) == judging)
        expect(tracker.update(memory) == memory, "first effective sample is immediate")
        for (from, to, threshold) in [(calm, memory, 3), (calm, cpu, 3), (memory, cpu, 3), (cpu, memory, 3), (memory, calm, 5), (cpu, calm, 5)] {
            for interrupt in [false, true] {
                var t = DiagnosisTracker()
                expect(t.update(from) == from)
                for _ in 1..<threshold { expect(t.update(to) == from, "complete previous payload") }
                if interrupt {
                    expect(t.update(judging) == from)
                    expect(t.update(judging) == from)
                    for _ in 1..<threshold { expect(t.update(to) == from, "judging resets count, not first-effective flag") }
                }
                expect(t.update(to) == to)
            }
        }
        for from in [calm, memory, cpu] {
            var t = DiagnosisTracker(); _ = t.update(from)
            expect(t.update(judging) == from, "all six display fields retained")
            var changed = from; changed.headline = "new"; changed.notes = ["new note"]
            expect(t.update(changed) == changed, "same category refreshes entire payload")
        }
        var t = DiagnosisTracker(); _ = t.update(calm)
        _ = t.update(memory); _ = t.update(memory)
        expect(t.update(cpu) == calm)
        expect(t.update(memory) == calm)
        expect(t.update(memory) == calm)
        expect(t.update(memory) == memory)
        var tight = calm; tight.state = .calm(tight: true); tight.explanation = "tight"
        var normal = DiagnosisTracker(); _ = normal.update(calm)
        expect(normal.update(tight) == tight)
        let english = Diagnosis.make(try memoryScenario(), language: .en)
        _ = normal.update(memory)
        expect(normal.update(english).state == .calm(tight: true))
        expect(normal.update(memory).state == .memoryShort, "language is not a state category")
    }

    final class Feed: RefreshEngine, @unchecked Sendable {
        private let lock = NSLock()
        private var value: Decoded<Report>
        private var calls = 0
        private var time: Double = 0
        private var block = false
        let gate = DispatchSemaphore(value: 0)
        init(_ report: Report) { value = .value(report) }
        func load(_ report: Report) { lock.withLock { value = .value(report) } }
        func failTick() { lock.withLock { value = .failure(FFIError(code: 1, message: "refresh test failure")) } }
        func blockNext() { lock.withLock { block = true } }
        var ticks: Int { lock.withLock { calls } }
        func now() -> Double { lock.withLock { time } }
        func advance(_ seconds: Double) { lock.withLock { time += seconds } }
        func tick() -> Decoded<Report> {
            let (result, shouldBlock) = lock.withLock {
                calls += 1
                let shouldBlock = block; block = false
                return (value, shouldBlock)
            }
            if shouldBlock { gate.wait() }
            return result
        }
        func setActive(_ active: Bool) -> Decoded<RefreshControl> { .value(RefreshControl(active: active)) }
    }

    @MainActor static func model(_ report: Report, visible: Bool = true) async throws -> (AppModel, Feed) {
        let feed = Feed(report)
        let sample = try decodeValue(HostSample.self, ["schema": "whoate/host-v1", "taken_at": report.takenAt,
                                                      "host": host(pressure: "critical", usage: 100)])
        let model = AppModel(language: .zh, makeEngine: { feed }, sampleHost: { .value(sample) }, now: { feed.now() },
                             sleep: { _ in try await Task.sleep(for: .seconds(3600)) })
        model.kill = { _, _ in
            fail("close test must inject an explicit signal spy")
            return (1, .failure(FFIError(code: 1, message: "no signal spy installed")))
        }
        if visible { model.setVisible(panel: true) }
        model.start()
        await RefreshTests.wait { model.report != nil }
        return (model, feed)
    }

    @MainActor static func qa8_visiblePublication() async throws {
        let calm = try report()
        let memory = try memoryScenario()
        let cpu = try report([cpuOwner()], host: host(usage: 96))
        let judging = try report(host: nil)
        let (m, feed) = try await model(calm, visible: false)
        defer { m.stop() }
        expect(m.diagnosis == nil, "hidden full does not create diagnosis")
        await m.refresh()
        expect(m.host?.pressure == .critical && m.diagnosis == nil, "host-only conflict is not diagnosis input")
        m.setVisible(panel: true)
        await RefreshTests.wait { m.diagnosis != nil }
        expect(m.diagnosis?.state == .calm(tight: false), "report.host wins over lightweight host")
        feed.load(memory); await m.refresh(); await m.refresh()
        expect(m.diagnosis?.state == .calm(tight: false))
        m.setVisible(main: true); m.setVisible(panel: false)
        await m.refresh()
        expect(m.diagnosis?.state == .memoryShort, "continuous visibility preserves the two prior samples")
        let old = m.diagnosis
        feed.load(cpu); await m.refresh(); await m.refresh()
        feed.load(judging); await m.refresh()
        expect(m.diagnosis == old, "visible judging retains full payload")
        feed.load(cpu); await m.refresh(); await m.refresh()
        expect(m.diagnosis == old)
        await m.refresh(); expect(m.diagnosis?.state == .cpuBusy)
        feed.load(memory); await m.refresh(); await m.refresh(); await m.refresh()
        feed.load(calm)
        for _ in 0..<4 { await m.refresh() }
        expect(m.diagnosis?.state == .memoryShort)
        m.setVisible(main: false)
        feed.advance(40); await m.refresh()
        feed.load(judging)
        m.setVisible(main: true)
        await RefreshTests.wait { m.diagnosis?.state == .judging }
        feed.load(cpu); await m.refresh()
        expect(m.diagnosis?.state == .cpuBusy, "hidden tick did not consume first-effective opportunity")
        m.setVisible(main: false); feed.load(memory); feed.advance(40); await m.refresh()
        feed.load(calm); m.setVisible(main: true)
        await RefreshTests.wait { m.diagnosis?.state == .calm(tight: false) }
        let beforeError = m.diagnosis
        feed.failTick(); await m.refresh()
        expect(m.diagnosis == beforeError && m.lastError != nil)
        feed.load(memory); feed.blockNext()
        let previousTicks = feed.ticks
        let pending = Task { await m.refresh() }
        await RefreshTests.wait { feed.ticks > previousTicks }
        m.stop(); feed.gate.signal(); await pending.value
        expect(m.diagnosis == beforeError, "stopped tick cannot publish a diagnosis")
    }

    @MainActor static func qa13_defaultLanding() async throws {
        let judging = try report(host: nil)
        let memory = try memoryScenario()
        let calm = try report()
        let tight = try report(host: host(pressure: "warn"))
        let cases: [(Report, AppModel.DefaultTarget)] = [(memory, .why), (calm, .all), (tight, .all)]
        for (first, want) in cases {
            let (m, feed) = try await model(judging)
            m.noteMainOpen(isNewWindow: true)
            expect(m.consumeDefaultTarget() == nil)
            feed.load(first); await m.refresh()
            expect(m.consumeDefaultTarget() == want)
            expect(m.consumeDefaultTarget() == nil)
            m.noteMainOpen(isNewWindow: false)
            expect(m.consumeDefaultTarget() == nil)
            m.setVisible(panel: false); feed.advance(40); await m.refresh()
            m.setVisible(main: true); await m.refresh()
            expect(m.consumeDefaultTarget() == nil, "visibility reset does not reset consumed target")
            m.stop()
        }
        for explicit in [false, true] {
            let (m, feed) = try await model(judging)
            m.noteMainOpen(isNewWindow: true)
            if explicit { m.noteMainOpen(ownerID: "owner", isNewWindow: false) } else { m.markMainSelection() }
            feed.load(memory); await m.refresh()
            expect(m.consumeDefaultTarget() == nil)
            m.stop()
        }
        let (m, _) = try await model(memory)
        defer { m.stop() }
        m.noteMainOpen(isNewWindow: true)
        expect(m.consumeDefaultTarget() == .why, "diagnosis may arrive before window intent")
        m.noteMainOpen(isNewWindow: true)
        m.markMainSelection()
        expect(m.consumeDefaultTarget() == nil, "manual selection cancels even a ready target")
        let (hidden, feed) = try await model(memory)
        defer { hidden.stop() }
        hidden.setVisible(panel: false)
        hidden.noteMainOpen(isNewWindow: true)
        expect(hidden.consumeDefaultTarget() == nil, "a hidden prior diagnosis cannot choose a new window's landing")
        feed.load(calm); hidden.setVisible(main: true)
        await RefreshTests.wait { hidden.diagnosis?.state == .calm(tight: false) }
        expect(hidden.consumeDefaultTarget() == .all)
    }

    /// Chinese characters, without the middle dot: ICU counts U+00B7 as Han, and English uses it too.
    static let chinese = "[\\p{Han}&&[^\\u00B7]]"

    static func assertCopy(_ strings: [String], language: Language) {
        for string in strings {
            expect(!string.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
            expect(!string.contains("%@"), "unexpanded copy: \(string)")
            if language == .en { expect(string.range(of: chinese, options: .regularExpression) == nil, string) }
        }
    }

    static func qa14_dynamicCopy() throws {
        var unread = ownerJSON("unread", mem: gib, level: "act", kind: "orphan")
        unread["unknown_mem_count"] = 1
        let inputs = [try memoryScenario(), try report(host: nil), try report(), try report(host: host(pressure: "warn")),
                      try report([cpuOwner()], host: host(usage: 96)), try report(host: host(system: 60, usage: 96)),
                      try report(host: host(usage: 96)), try report([unread], host: host(pressure: "critical")),
                      try report([ownerJSON("close", mem: gib, level: "act", kind: "orphan")], host: host(pressure: "critical"))]
        for language in [Language.zh, .en] {
            for input in inputs {
                let d = Diagnosis.make(input, language: language)
                let fields = [d.headline, d.explanation] + d.notes + [d.tail].compactMap { $0 }
                    + d.suggestions.flatMap { [$0.title, $0.cost, $0.amount] + [$0.secondary].compactMap { $0 } }
                assertCopy(fields, language: language)
            }
            let calm = Diagnosis.make(try report(), language: language)
            expect(calm.explanation.contains(language == .zh ? "，没有明显的换页" : ", with no noticeable paging"))
            expect(calm.notes.contains { $0.contains(language == .zh ? "活动监视器" : "Activity Monitor") })
            let cpu = Diagnosis.make(try report([cpuOwner()], host: host(usage: 96)), language: language)
            expect(cpu.explanation.contains(language == .zh ? "内存无压力" : "No memory pressure"))
            expect(cpu.explanation.contains(language == .zh ? "可查看 session 在运行什么" : "Check what session is running"))
            expect(cpu.notes.contains(language == .zh ? "仅一条建议" : "Only one suggestion"))
            let noOwner = Diagnosis.make(try report(host: host(usage: 96)), language: language)
            expect(!noOwner.notes.contains(language == .zh ? "仅一条建议" : "Only one suggestion"))
            let kernel = ownerJSON("kernel", mem: gib, cpu: 240, rule: "system.kernel_task", kind: "system")
            let memoryNotes = Diagnosis.make(try report([session("large", mem: 6 * gib), kernel], host: host(pressure: "critical")), language: language)
            expect(memoryNotes.notes.contains { $0.contains(language == .zh ? "可以尝试关掉非活跃会话" : "try closing inactive ones") })
            expect(memoryNotes.notes.contains { $0.contains(language == .zh ? "kernel_task（2.4 核）" : "kernel_task (2.4 cores)") })
            for (input, output, usage): (Double?, Double?, Double) in [(0, 0, 20), (0, 0, 96), (20_000_000, 0, 96), (nil, nil, 96)] {
                let memory = Diagnosis.make(try report(host: host(pressure: "critical", swapIn: input, swapOut: output, usage: usage)), language: language)
                expect(memory.explanation == memory.explanation.trimmingCharacters(in: .whitespacesAndNewlines))
                if language == .en {
                    expect(memory.explanation.contains(input == nil ? "compressed. Paging rate unavailable" : "compressed. Disk paging: about "))
                    expect(!memory.explanation.contains(".Disk") && !memory.explanation.contains(".Paging"))
                    expect(!memory.explanation.contains("  "))
                    if input == 20_000_000 {
                        expect(memory.explanation.hasSuffix("second. High CPU may be related"), "second English sentence join must remain explicit")
                    }
                }
            }
        }
        let one = Diagnosis.make(try report([session("one", mem: gib)], host: host(pressure: "critical")), language: .en)
        expect(one.suggestions.first?.title == "Close 1 agent session idle for at least 2 hours")
        expect(one.suggestions.first?.secondary == "1 session in total")
    }

    @MainActor static func qa8_languageDoesNotAdvanceTracker() async throws {
        let memory = try memoryScenario()
        for transient in [memory, try report(host: nil), try report([cpuOwner()], host: host(usage: 96))] {
            let (m, feed) = try await model(report())
            var publications = 0, hostPublications = 0
            m.onReport = { _ in publications += 1 }
            m.onHost = { _ in hostPublications += 1 }
            feed.load(memory); await m.refresh()
            let before = publications, hostsBefore = hostPublications
            feed.load(transient)
            m.language = .en
            expect(m.diagnosis?.headline == "CPU and memory are normal")
            await RefreshTests.wait { publications > before }
            expect(m.report == transient && m.host == transient.host && m.lastError == nil)
            expect(hostPublications == hostsBefore + (transient.host == nil ? 0 : 1))
            feed.load(memory); await m.refresh()
            expect(m.diagnosis?.state == .calm(tight: false), "successful language refresh did not increment candidate count")
            await m.refresh()
            expect(m.diagnosis?.state == .memoryShort, "successful language refresh did not interrupt candidate count")
            assertCopy([try require(m.diagnosis).headline], language: .en)
            m.stop()
        }
    }

    // Real-data walkthrough (U-ACC-5): pure functions only, no engine and no signal.
    struct WalkthroughError: Error, CustomStringConvertible { var description: String }

    static func walkthroughText(_ data: Data, language: Language) throws -> String {
        switch decode(Report.self, from: data) {
        case .value(let report): return try walkthroughText(report, language: language)
        case .failure(let error): throw WalkthroughError(description: error.message)
        }
    }

    static func walkthroughText(_ report: Report, language: Language) throws -> String {
        let diagnosis = Diagnosis.make(report, language: language)
        let idle = IdleSessions.make(report)
        var lines = ["判断: \(walkthroughState(diagnosis.state))", "结论: \(diagnosis.headline)", "说明: \(diagnosis.explanation)"]
        for (index, s) in diagnosis.suggestions.enumerated() {
            lines += ["第 \(index + 1) 件: \(s.title)", "  代价: \(s.cost)", "  数字: \(s.amount)", "  次要: \(s.secondary ?? "—")"]
            if case .restart(let command) = s.kind { lines.append("  命令: \(command)") }
        }
        lines.append("总账: \(diagnosis.tail ?? "—")")
        lines += diagnosis.notes.map { "备注: \($0)" }
        lines.append("看不出是否空闲的会话: \(idle.unknownCount)")
        for meter in WhyPage.meters(report, rows: Phase10Tests.rows(report, language), diagnosis: diagnosis, language: language) {
            lines.append("条: \(meter.head)" + (meter.trailing.map { " | \($0)" } ?? ""))
            lines += meter.segments.map { "  段: \($0.text)（\(String(format: "%.1f", $0.fraction * 100))%）" }
            if let note = meter.note { lines.append("  说明: \(note)") }
        }
        let host = report.host
        let json: [String: Any] = [
            "state": walkthroughState(diagnosis.state),
            "suggestions": diagnosis.suggestions.map(walkthroughJSON),
            "unknownCount": idle.unknownCount,
            "host": ["swap_in_bytes_per_s": host?.swapInBytesPerS as Any? ?? NSNull(),
                     "swap_out_bytes_per_s": host?.swapOutBytesPerS as Any? ?? NSNull(),
                     "system_pct": host?.cpu?.systemPct as Any? ?? NSNull()],
        ]
        let encoded = try JSONSerialization.data(withJSONObject: json, options: [.sortedKeys])
        lines.append("WHY_JSON " + String(decoding: encoded, as: UTF8.self))
        return lines.joined(separator: "\n")
    }

    private static func walkthroughState(_ state: MachineState) -> String {
        switch state {
        case .judging: "judging"
        case .calm: "calm"
        case .memoryShort: "memoryShort"
        case .cpuBusy: "cpuBusy"
        }
    }

    private static func walkthroughJSON(_ s: Suggestion) -> [String: Any] {
        var item: [String: Any] = ["id": s.id, "amountBytes": s.amountBytes as Any? ?? NSNull(), "ownerIDs": s.ownerIDs]
        switch s.kind {
        case .restart(let command): item["kind"] = "restart"; item["command"] = command
        case .browserTabs: item["kind"] = "browserTabs"
        case .idleSessions: item["kind"] = "idleSessions"
        case .closeOwner: item["kind"] = "closeOwner"
        case .cpu: item["kind"] = "cpu"
        }
        return item
    }
}
