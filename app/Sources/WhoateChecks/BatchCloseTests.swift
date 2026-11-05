import Foundation
@testable import WhoateKit

enum BatchCloseTests {
    static let mib = WhySlowTests.mib, gib = WhySlowTests.gib

    static func qa9_idleEligibility() throws {
        var base = WhySlowTests.session("s", mem: 100 * mib)
        base["cpu_pct"] = 5.0
        base["cpu_pct_readable"] = 4.0
        try expect(IdleSessions.make(WhySlowTests.report([base])).candidates.map(\.id) == ["s"])
        let cases: [(String, Any)] = [("kind", "app"), ("cpu_pct", 5.01), ("cpu_pct", NSNull()),
                                      ("unknown_cpu_count", 1), ("mem_bytes", 100 * mib - 1)]
        for (field, value) in cases {
            var changed = base; changed[field] = value
            try expect(IdleSessions.make(WhySlowTests.report([changed])).candidates.isEmpty, "only \(field)=\(value)")
        }
        let agentCases: [(String, Any)] = [("status", "busy"), ("status", "shell"), ("status", "waiting"),
                                          ("status", ""), ("status", NSNull()), ("stale", true),
                                          ("idle_seconds", NSNull()), ("idle_seconds", 7199),
                                          ("last_activity_at", "2099-01-01T00:00:00Z"),
                                          ("last_activity_at", "unreadable"), ("last_activity_at", NSNull())]
        for (field, value) in agentCases {
            var changed = base
            var agent = base["agent"] as! [String: Any]; agent[field] = value; changed["agent"] = agent
            try expect(IdleSessions.make(WhySlowTests.report([changed])).candidates.isEmpty, "only agent.\(field)=\(value)")
        }
        var precise = base
        var preciseAgent = base["agent"] as! [String: Any]
        preciseAgent["last_activity_at"] = "2026-10-14T09:40:00.000Z"; precise["agent"] = preciseAgent
        try expect(IdleSessions.make(WhySlowTests.report([precise])).candidates.map(\.id) == ["s"])
        for tool in ["kilo", "opencode"] {
            for status: Any in ["", NSNull()] {
                var changed = base
                var agent = base["agent"] as! [String: Any]; agent["tool"] = tool; agent["status"] = status; changed["agent"] = agent
                let result = IdleSessions.make(try WhySlowTests.report([changed]))
                expect(result.candidates.isEmpty && result.unknownCount == 1)
            }
        }
        for status in ["busy", "shell", "waiting", "idle", ""] {
            for stale in [false, true] {
                var changed = base
                var agent = base["agent"] as! [String: Any]; agent["status"] = status; agent["stale"] = stale
                changed["agent"] = agent
                let want = status != "busy" && (status.isEmpty || stale) ? 1 : 0
                try expect(IdleSessions.make(WhySlowTests.report([changed])).unknownCount == want, "status=\(status) stale=\(stale)")
            }
        }
        var multi = base
        var agent = base["agent"] as! [String: Any]
        agent["status"] = ""; agent["stale"] = true; agent["idle_seconds"] = NSNull(); multi["agent"] = agent
        try expect(IdleSessions.make(WhySlowTests.report([multi])).unknownCount == 1)
        var busy = multi; agent["status"] = "busy"; busy["agent"] = agent
        try expect(IdleSessions.make(WhySlowTests.report([busy])).unknownCount == 0)
        var protected = base; protected["verdict"] = ["level": "act", "rule": "system.fseventsd", "text": "t"]
        try expect(IdleSessions.make(WhySlowTests.report([protected])).candidates.isEmpty)
    }

    static func physical(_ bytes: UInt64?, unknown: Int = 0) -> [String: Any] {
        ["bytes": bytes as Any? ?? NSNull(), "unknown_count": unknown, "basis": "resident"]
    }

    static func qa10_confirmationNumbersAndRecovery() throws {
        var a = WhySlowTests.session("a", mem: 2 * gib, pids: [101, 102])
        a["reclaimable_physical"] = physical(140 * mib)
        var b = WhySlowTests.session("b", mem: gib, pids: [102, 103])
        b["reclaimable_physical"] = physical(60 * mib)
        let owners = try WhySlowTests.report([a, b]).owners
        let both = BatchKillConfirmation(owners: owners, language: .zh)
        expect(both.owners.map(\.id) == ["a", "b"] && both.pids == [101, 102, 103])
        expect(both.footprintBytes == 3 * gib && both.estimateBytes == 200 * mib && both.canRecover && both.canSend)
        let one = both.removing("b", language: .zh)
        expect(one.footprintBytes == 2 * gib && one.estimateBytes == 140 * mib && one.pids == [101, 102])
        expect(one.footprint.contains("2.0G") && one.estimate.contains("140M"))
        expect(!one.removing("a", language: .en).canSend)
        expect(one.removing("a", language: .en).estimate.isEmpty)
        var unread = a; unread["unknown_mem_count"] = 1
        let lower = BatchKillConfirmation(owners: try WhySlowTests.report([unread]).owners, language: .zh)
        expect(lower.readIncomplete && lower.footprint.contains("≥") && lower.estimateBytes == 140 * mib)
        var unmeasured = a; unmeasured.removeValue(forKey: "reclaimable_physical")
        let unknownProcesses = BatchKillConfirmation(owners: try WhySlowTests.report([unmeasured]).owners, language: .zh)
        expect(unknownProcesses.estimate.contains("2 个进程测不到"), "unmeasured count is processes, not sessions")
        for value: Any in [NSNull(), physical(nil), physical(60 * mib, unknown: 1)] {
            var changed = b; changed["reclaimable_physical"] = value
            let partial = BatchKillConfirmation(owners: try WhySlowTests.report([a, changed]).owners, language: .en)
            expect(partial.estimateBytes == nil && partial.estimate.contains("Cannot estimate"))
            expect(partial.removing("b", language: .en).estimateBytes == 140 * mib)
        }
        for (field, value) in [("session_id", ""), ("session_id", " "), ("tool", "codex")] {
            var changed = a; var agent = a["agent"] as! [String: Any]; agent[field] = value; changed["agent"] = agent
            let mixed = BatchKillConfirmation(owners: try WhySlowTests.report([changed, b]).owners, language: .zh)
            expect(!mixed.canRecover && mixed.recovery == nil, "\(field)=\(value)")
            expect(mixed.removing("a", language: .zh).canRecover)
        }
        var missing = a; var agent = a["agent"] as! [String: Any]; agent.removeValue(forKey: "session_id"); missing["agent"] = agent
        try expect(!BatchKillConfirmation(owners: WhySlowTests.report([missing]).owners, language: .en).canRecover)
        for tool in ["claude", "kilo", "opencode"] {
            var changed = a; var agent = a["agent"] as! [String: Any]; agent["tool"] = tool; changed["agent"] = agent
            try expect(BatchKillConfirmation(owners: WhySlowTests.report([changed]).owners, language: .en).canRecover)
        }
    }

    final class KillSpy: @unchecked Sendable {
        private let lock = NSLock()
        private var sent: [(pids: [Int32], force: Bool)] = []
        private var blocking = false
        private var response: KillResult?
        let gate = DispatchSemaphore(value: 0)
        var calls: [(pids: [Int32], force: Bool)] { lock.withLock { sent } }
        func blockNext() { lock.withLock { blocking = true } }
        func reply(_ result: KillResult?) { lock.withLock { response = result } }
        func kill(_ pids: [Int32], _ force: Bool) -> (code: Int32, result: Decoded<KillResult>) {
            let (block, result) = lock.withLock {
                sent.append((pids, force))
                let block = blocking; blocking = false
                return (block, response)
            }
            if block { gate.wait() }
            if let result { return (0, .value(result)) }
            return (0, decode(KillResult.self, from: try! JSONSerialization.data(withJSONObject: killJSON(pids.map { ($0, "terminated", nil) }, change: 0))))
        }
    }

    @MainActor static func qa11_revalidationAndSingleSend() async throws {
        let a = WhySlowTests.session("a", mem: gib, pids: [101, 102])
        let b = WhySlowTests.session("b", mem: gib, pids: [103])
        let c = WhySlowTests.session("c", mem: gib, pids: [102, 104])
        let cancelled = WhySlowTests.session("cancelled", mem: gib, pids: [105])
        let newcomer = WhySlowTests.session("new", mem: gib, pids: [106])
        let old = try WhySlowTests.report([a, b, c, cancelled], host: WhySlowTests.host(pressure: "critical"))
        let (m, feed) = try await WhySlowTests.model(old)
        defer { m.stop() }
        let spy = KillSpy(); m.kill = { spy.kill($0, $1) }
        expect(m.diagnosis?.suggestions.contains { $0.kind == .idleSessions } == true, "diagnosis connects to confirmation")
        m.requestBatchClose()
        m.removeBatchSession("cancelled")
        var busy = b; var agent = b["agent"] as! [String: Any]; agent["status"] = "busy"; busy["agent"] = agent
        var changedA = a; changedA["pids"] = [111, 112]
        feed.load(try WhySlowTests.report([changedA, busy, c, cancelled, newcomer]))
        let before = feed.ticks
        feed.blockNext()
        let first = Task { await m.confirmBatchClose() }
        await RefreshTests.wait { feed.ticks > before }
        await m.confirmBatchClose()
        expect(feed.ticks == before + 1, "double confirm must not launch another recheck")
        feed.gate.signal(); await first.value
        expect(m.batchRemovedCount == 1 && m.batchRemovalNotice?.contains("已移除 1 个") == true)
        expect(spy.calls.count == 1 && spy.calls.first?.pids == [102, 104, 111, 112] && spy.calls.first?.force == false)
        for scenario in ["disappeared", "all-busy", "refresh-failure"] {
            feed.load(old); await m.refresh(); m.requestBatchClose(ownerIDs: ["b"])
            if scenario == "disappeared" { feed.load(try WhySlowTests.report([])) }
            else if scenario == "all-busy" { feed.load(try WhySlowTests.report([busy])) }
            else { feed.failTick() }
            let count = spy.calls.count
            await m.confirmBatchClose()
            expect(spy.calls.count == count, "\(scenario) sends no signal")
            if scenario != "refresh-failure" { expect(m.batchRemovedCount == 1) }
            if case .failed(let message) = m.batchClose { expect(!message.isEmpty) }
            else { fail("\(scenario) must explain why nothing was sent") }
        }
        feed.load(old); await m.refresh(); m.requestBatchClose(ownerIDs: ["a"]); m.removeBatchSession("a")
        let count = spy.calls.count; await m.confirmBatchClose()
        expect(spy.calls.count == count, "empty selection does not send")
    }

    /// A process the core found gone when its turn came has ended, so its session did not
    /// fail (phase13_kill_vanished.rs produces this exact line from real processes). Only that
    /// reason proves it: "missing" also covers a pid the snapshot never had, which may be running.
    @MainActor static func qa12_goneProcessIsNotAFailure() async throws {
        let owners = [WhySlowTests.session("child-first", mem: gib, pids: [201, 202]),
                      WhySlowTests.session("all-gone", mem: gib, pids: [203]),
                      WhySlowTests.session("not-in-snapshot", mem: gib, pids: [204, 205]),
                      WhySlowTests.session("gone-and-alive", mem: gib, pids: [206, 207])]
        let (m, _) = try await WhySlowTests.model(WhySlowTests.report(owners))
        defer { m.stop() }
        let spy = KillSpy(); m.kill = { spy.kill($0, $1) }
        spy.reply(try decodeValue(KillResult.self, killJSON([
            (201, "terminated", nil), (202, "missing", "process_missing"), (203, "missing", "process_missing"),
            (204, "terminated", nil), (205, "missing", "not_in_snapshot"),
            (206, "missing", "process_missing"), (207, "still_alive", nil),
        ], change: 100)))
        m.requestBatchClose(); await m.confirmBatchClose()
        guard case .result(let result) = m.batchClose else { fail("expected batch result"); return }
        func session(_ id: String, in outcome: BatchKillOutcome) -> BatchKillOutcome.Session? { outcome.sessions.first { $0.ownerID == id } }
        expect(session("child-first", in: result)?.succeeded == true && session("child-first", in: result)?.failures.isEmpty == true)
        expect(session("all-gone", in: result)?.succeeded == true)
        expect(session("not-in-snapshot", in: result)?.succeeded == false, "absent from the snapshot does not prove it ended")
        expect(session("not-in-snapshot", in: result)?.failures.map(\.pid) == [205])
        expect(session("gone-and-alive", in: result)?.succeeded == false, "another process of the session is still running")
        expect(session("gone-and-alive", in: result)?.failures.map(\.pid) == [207])
        expect(result.outcome.stillAlive == [207], "a gone process is not a force target")
        expect(result.summary(.zh).contains("成功 2 个，失败 2 个"), result.summary(.zh))
        let rows = WhyPage.batchResultRows(result, language: .zh)
        expect(rows.first { $0.id == "child-first" }?.warn == false && rows.first { $0.id == "child-first" }?.value == L10n.text(.terminated, .zh))
        expect(rows.first { $0.id == "not-in-snapshot" }?.warn == true)
        // The force step finds the last process gone: that session ended too, and the other stays failed.
        spy.reply(try decodeValue(KillResult.self, killJSON([(207, "missing", "process_missing")], change: nil)))
        await m.confirmBatchClose(force: true)
        guard case .result(let forced) = m.batchClose else { fail("expected force result"); return }
        expect(session("gone-and-alive", in: forced)?.succeeded == true)
        expect(session("not-in-snapshot", in: forced)?.succeeded == false)
        expect(forced.outcome.stillAlive.isEmpty)
    }

    @MainActor static func qa12_sessionResultsAndForce() async throws {
        let owners = [WhySlowTests.session("ok", mem: gib, pids: [101, 102]),
                      WhySlowTests.session("refused", mem: gib, pids: [103, 104]),
                      WhySlowTests.session("missing", mem: gib, pids: [105]),
                      WhySlowTests.session("unknown", mem: gib, pids: [106]),
                      WhySlowTests.session("omitted", mem: gib, pids: [107]),
                      WhySlowTests.session("alive", mem: gib, pids: [108, 109])]
        let (m, _) = try await WhySlowTests.model(WhySlowTests.report(owners))
        defer { m.stop() }
        let spy = KillSpy(); m.kill = { spy.kill($0, $1) }
        spy.reply(try decodeValue(KillResult.self, killJSON([
            (101, "terminated", nil), (102, "terminated", nil), (103, "terminated", nil),
            (104, "refused", "identity_changed"), (105, "missing", "not_in_snapshot"),
            (106, "new_future_status", nil), (108, "still_alive", nil), (109, "terminated", nil),
            (999, "still_alive", nil),
        ], change: 100)))
        m.requestBatchClose(); await m.confirmBatchClose()
        guard case .result(let result) = m.batchClose else { fail("expected batch result"); return }
        expect(result.sessions.filter(\.succeeded).map(\.ownerID) == ["ok"])
        expect(result.sessions.filter { !$0.succeeded }.count == 5)
        expect(result.summary(.zh).contains("成功 1 个，失败 5 个"))
        expect(result.summary(.en) == "Sessions succeeded: 1; failed: 5")
        for (id, status) in [("refused", KillStatus.refused), ("missing", .missing), ("unknown", .unknown), ("omitted", .unknown), ("alive", .stillAlive)] {
            expect(result.sessions.first { $0.ownerID == id }?.failures.first?.status == status, id)
        }
        expect(result.outcome.stillAlive == [108], "unexpected returned PIDs cannot become force targets")
        spy.reply(try decodeValue(KillResult.self, killJSON([(108, "terminated", nil)], change: 200)))
        spy.blockNext()
        let force = Task { await m.confirmBatchClose(force: true) }
        await RefreshTests.wait { spy.calls.count == 2 }
        await m.confirmBatchClose(force: true)
        expect(spy.calls.count == 2 && spy.calls.last?.pids == [108] && spy.calls.last?.force == true)
        spy.gate.signal(); await force.value
        guard case .result(let final) = m.batchClose else { fail("force must return result"); return }
        expect(final.sessions.filter(\.succeeded).map(\.ownerID) == ["ok", "alive"])
        expect(final.outcome.changeBytes == 300 && final.forceAttempted)
        expect(final.sessions.first { $0.ownerID == "refused" }?.failures.first?.text.contains("别的进程") == true)
        await m.confirmBatchClose(force: true)
        expect(spy.calls.count == 2)
        // A force response with no line is unknown, not a successful session.
        m.requestBatchClose(ownerIDs: ["alive"])
        spy.reply(try decodeValue(KillResult.self, killJSON([(108, "still_alive", nil), (109, "terminated", nil)], change: nil)))
        await m.confirmBatchClose()
        spy.reply(try decodeValue(KillResult.self, killJSON([], change: nil)))
        await m.confirmBatchClose(force: true)
        guard case .result(let absentForce) = m.batchClose else { fail("missing force result"); return }
        expect(absentForce.sessions.first?.succeeded == false)
        expect(absentForce.sessions.first?.failures.first?.status == .unknown)
        // Still-alive after force must not reopen this batch's force action.
        m.requestBatchClose(ownerIDs: ["alive"])
        spy.reply(try decodeValue(KillResult.self, killJSON([(108, "still_alive", nil), (109, "terminated", nil)], change: nil)))
        await m.confirmBatchClose()
        spy.reply(try decodeValue(KillResult.self, killJSON([(108, "still_alive", nil)], change: nil)))
        await m.confirmBatchClose(force: true)
        guard case .result(let retry) = m.batchClose else { fail("force retry fixture must return a result"); return }
        expect(retry.forceAttempted && retry.outcome.stillAlive == [108])
        let beforeRetry = spy.calls.count
        await m.confirmBatchClose(force: true)
        expect(spy.calls.count == beforeRetry, "force after a prior force attempt must not be sent even when a PID remains alive")
    }

    /// FINAL-SINGLE-CLOSE-PID: the single card holds pids and the core takes identities from its
    /// newest snapshot, so only the card's pids this owner still holds in the current report go out.
    @MainActor static func singleClose_sendsOnlyPidsTheOwnerStillHolds() async throws {
        let host = WhySlowTests.host(pressure: "critical")
        let id = "orphan:101"
        func owner(_ pids: [Int32], id: String = id, label: String = "wrangler", kind: String = "orphan", mem: UInt64 = gib) -> [String: Any] {
            ownerJSON(id, mem: mem, level: "act", kind: kind, pids: pids, overrides: ["label": label])
        }
        let opened = try WhySlowTests.report([owner([101, 102])], host: host)

        // Nothing to send, or not the same owner any more: the card is voided.
        let voiding: [(String, [[String: Any]])] = [
            ("the owner is gone", []),
            ("every pid left", [owner([201, 202])]),
            ("another id holds the pids", [owner([101, 102], id: "orphan:999")]),
            ("same id and pids, another program", [owner([101, 102], label: "python3")]),
            ("same id and pids, another kind", [owner([101, 102], kind: "service")]),
        ]
        for (name, owners) in voiding {
            let (m, feed) = try await WhySlowTests.model(opened)
            let spy = KillSpy(); m.kill = { spy.kill($0, $1) }
            m.requestClose(id)
            feed.load(try WhySlowTests.report(owners, host: host))
            await m.refresh()
            expect(m.report?.owners.count == owners.count, "\(name): the report under test arrived")
            await m.confirmClose()
            expect(spy.calls.isEmpty, "\(name): nothing is sent, got \(spy.calls)")
            expect(m.close == .failed(L10n.text(.closeStale, .zh)), "\(name): \(m.close)")
            expect(!m.closeSending, "\(name): the lease is free")
            await m.confirmClose()
            expect(spy.calls.isEmpty, "\(name): a second tap sends nothing")
            m.dismissClose()
            expect(m.close == .idle && m.closing == nil, "\(name): the card goes away as usual")
            m.stop()
        }

        // The owner is the same and its processes changed: the overlap goes out, in one send.
        let narrowing: [(String, [[String: Any]], [Int32])] = [
            ("a child joined", [owner([101, 102, 103])], [101, 102]),
            ("a child left", [owner([101])], [101]),
            ("one left and another joined", [owner([102, 103])], [102]),
            ("a pid moved to another owner", [owner([102]), ownerJSON("app:other", mem: gib, pids: [101])], [102]),
            ("same pids in another order, other numbers", [owner([102, 101], mem: 2 * gib)], [101, 102]),
        ]
        for (name, owners, sent) in narrowing {
            let (m, feed) = try await WhySlowTests.model(opened)
            let spy = KillSpy(); m.kill = { spy.kill($0, $1) }
            m.requestClose(id)
            feed.load(try WhySlowTests.report(owners, host: host))
            await m.refresh()
            expect(m.report?.owners.count == owners.count, "\(name): the report under test arrived")
            await m.confirmClose()
            expect(spy.calls.count == 1 && spy.calls.first?.pids == sent && spy.calls.first?.force == false, "\(name): \(spy.calls)")
            guard case .result(let outcome) = m.close else { fail("\(name): \(m.close)"); m.stop(); continue }
            expect(outcome.lines.map(\.pid) == sent, "\(name): the result counts what was sent, got \(outcome.lines)")
            m.stop()
        }

        // Opening it again after a void shows the current list and sends exactly that.
        let (again, feed) = try await WhySlowTests.model(opened)
        defer { again.stop() }
        let spy = KillSpy(); again.kill = { spy.kill($0, $1) }
        again.requestClose(id)
        feed.load(try WhySlowTests.report([owner([201])], host: host))
        await again.refresh()
        await again.confirmClose()
        expect(spy.calls.isEmpty, "\(spy.calls)")
        again.dismissClose()
        again.requestClose(id)
        await again.confirmClose()
        expect(spy.calls.count == 1 && spy.calls.first?.pids == [201] && spy.calls.first?.force == false, "\(spy.calls)")

        // Force is not rechecked: its identities come from the first step's plan in the FFI,
        // and it only asks for what the narrowed first step reported still alive.
        let (forced, forcedFeed) = try await WhySlowTests.model(opened)
        defer { forced.stop() }
        let forcedSpy = KillSpy(); forced.kill = { forcedSpy.kill($0, $1) }
        forcedSpy.reply(try decodeValue(KillResult.self, killJSON([(102, "still_alive", nil)], change: nil)))
        forced.requestClose(id)
        forcedFeed.load(try WhySlowTests.report([owner([102, 103])], host: host))
        await forced.refresh()
        await forced.confirmClose()
        expect(forcedSpy.calls.first?.pids == [102], "\(forcedSpy.calls)")
        forcedFeed.load(try WhySlowTests.report([], host: host))
        await forced.refresh()
        await forced.confirmClose(force: true)
        expect(forcedSpy.calls.count == 2 && forcedSpy.calls.last?.pids == [102] && forcedSpy.calls.last?.force == true, "\(forcedSpy.calls)")

        // The rule itself, for an id the model's lookup would never hand it.
        let card = KillConfirmation(owner: opened.owners[0], language: .zh)
        let other = try WhySlowTests.report([owner([101, 102], id: "orphan:999")], host: host).owners[0]
        expect(card.pidsToSend(other).isEmpty && card.pidsToSend(nil).isEmpty)
    }

    @MainActor static func qa12_crossFlowLeaseAndCancellation() async throws {
        let report = try WhySlowTests.report([WhySlowTests.session("a", mem: gib, pids: [101])])
        for batchFirst in [true, false] {
            let (m, _) = try await WhySlowTests.model(report)
            let spy = KillSpy(); m.kill = { spy.kill($0, $1) }; spy.blockNext()
            if batchFirst { m.requestBatchClose() } else { m.requestClose("a") }
            let task = Task { if batchFirst { await m.confirmBatchClose() } else { await m.confirmClose() } }
            await RefreshTests.wait { spy.calls.count == 1 }
            expect(m.closeSending)
            if batchFirst {
                m.cancelClose()
                if case .running = m.batchClose {} else { fail("inactive single cancel changed batch flow") }
                m.cancelBatchClose(); m.requestClose("a"); await m.confirmClose()
                expect(m.close == .idle && m.batchClose == .idle)
            } else {
                m.cancelBatchClose()
                if case .running = m.close {} else { fail("inactive batch cancel changed single flow") }
                m.cancelClose(); m.requestBatchClose(); await m.confirmBatchClose()
                expect(m.close == .idle && m.batchClose == .idle)
            }
            expect(m.closeSending && spy.calls.count == 1, "cancelled UI must not release pending-slot lease")
            spy.gate.signal(); await task.value
            expect(!m.closeSending && m.close == .idle && m.batchClose == .idle, "late answer must be discarded")
            m.requestBatchClose(); await m.confirmBatchClose()
            expect(spy.calls.count == 2, "lease releases after actual operation completes")
            m.stop()
        }
        for batchFirst in [true, false] {
            let (m, _) = try await WhySlowTests.model(report)
            let spy = KillSpy(); m.kill = { spy.kill($0, $1) }; spy.blockNext()
            if batchFirst { m.requestBatchClose() } else { m.requestClose("a") }
            let task = Task { if batchFirst { await m.confirmBatchClose() } else { await m.confirmClose() } }
            await RefreshTests.wait { spy.calls.count == 1 }
            if batchFirst { m.cancelClose() } else { m.cancelBatchClose() }
            spy.gate.signal(); await task.value
            if batchFirst {
                if case .result = m.batchClose {} else { fail("inactive single cancel invalidated the active batch result") }
            } else {
                if case .result = m.close {} else { fail("inactive batch cancel invalidated the active single result") }
            }
            expect(!m.closeSending)
            m.stop()
        }
        let (m, feed) = try await WhySlowTests.model(report)
        defer { m.stop() }
        let spy = KillSpy(); m.kill = { spy.kill($0, $1) }
        m.requestBatchClose(); feed.blockNext(); let before = feed.ticks
        let validating = Task { await m.confirmBatchClose() }
        await RefreshTests.wait { feed.ticks > before }
        m.cancelBatchClose(); m.requestClose("a"); await m.confirmClose()
        expect(m.closeSending && spy.calls.isEmpty)
        feed.gate.signal(); await validating.value
        expect(spy.calls.isEmpty && m.batchClose == .idle && !m.closeSending)
    }

    @MainActor static func qa14_dynamicCopyAndFailures() async throws {
        let a = WhySlowTests.session("a", mem: gib, pids: [101])
        var unknown = a
        unknown["id"] = "unknown"
        var agent = a["agent"] as! [String: Any]; agent["status"] = ""; unknown["agent"] = agent
        for language in [Language.zh, .en] {
            let (m, feed) = try await WhySlowTests.model(WhySlowTests.report([a, unknown]))
            m.language = language
            await m.refresh()
            let spy = KillSpy(); m.kill = { spy.kill($0, $1) }
            m.requestBatchClose()
            guard case .confirm(let c) = m.batchClose else { fail("confirmation missing"); m.stop(); return }
            WhySlowTests.assertCopy([c.title, c.footprint, c.estimate, c.warning, try require(c.recovery), try require(m.unknownIdleNotice)], language: language)
            if language == .en {
                expect(c.title == "Close selected idle sessions (1)?")
                expect(m.unknownIdleNotice == "Other sessions with unknown activity: 1 (not included)")
            }
            feed.failTick(); await m.confirmBatchClose()
            if case .failed(let text) = m.batchClose { WhySlowTests.assertCopy([text], language: language) }
            else { fail("recheck failure must surface") }
            feed.load(try WhySlowTests.report([a])); await m.refresh(); m.requestBatchClose()
            feed.load(try WhySlowTests.report([])); await m.confirmBatchClose()
            WhySlowTests.assertCopy([try require(m.batchRemovalNotice)], language: language)
            if language == .en { expect(m.batchRemovalNotice == "Removed sessions no longer eligible: 1") }
            feed.load(try WhySlowTests.report([a])); await m.refresh(); m.requestBatchClose()
            spy.reply(try decodeValue(KillResult.self, killJSON([(101, "refused", "identity_changed")], change: nil)))
            await m.confirmBatchClose()
            if case .result(let result) = m.batchClose {
                WhySlowTests.assertCopy([result.summary(language)] + result.sessions.flatMap(\.failures).map(\.text), language: language)
                if language == .en { expect(result.summary(language) == "Sessions succeeded: 0; failed: 1") }
            } else { fail("result missing") }
            m.requestBatchClose()
            m.kill = { _, _ in (1, .failure(FFIError(code: 1, message: "test signal failure"))) }
            await m.confirmBatchClose()
            if case .failed(let text) = m.batchClose {
                expect(text.contains("test signal failure")); WhySlowTests.assertCopy([text], language: language)
            } else { fail("signal error must surface") }
            m.stop()
        }
    }
}
