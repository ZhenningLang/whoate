// Owner 2026-11-25 ("都修"), from the user-perspective review of the same day.
// H2: a real slowdown (Chrome restored 234 tabs) flipped between "memory is short" and
// "CPU is full" as the paging rate crossed 20 MB/s, and the CPU page dropped the only
// useful advice. Kernel CPU with a large swap now counts as memory evidence even when the
// paging rate is known, and either page keeps the other side's conclusion.
import Foundation
@testable import WhoateKit

enum UserReviewTests {
    typealias W = WhySlowTests
    static let gib = W.gib

    /// The review's 13:04 machine: 10 of 10 cores busy, 4.9 in the kernel, swap 13.4G of a
    /// 24G machine, paging under 20 MB/s, Chrome tabs 4.3G, no single CPU owner.
    static func reviewHost(pressure: String = "warn", system: Double = 49, swapIO: Double = 5_000_000) -> [String: Any] {
        var h = W.host(pressure: pressure, swapIn: swapIO, swapOut: 0, system: system, usage: 100)
        h["swap_used_bytes"] = UInt64(13.4 * Double(gib))
        return h
    }

    static func chrome() -> [String: Any] {
        ownerJSON("app:com.google.Chrome", mem: 26 * gib, cpu: 290, overrides: [
            "parts": [W.part("标签页进程", mem: UInt64(4.3 * Double(gib)))]])
    }

    static func kernelAndSwapMeanMemoryEvenWithKnownPaging() throws {
        let d = Diagnosis.make(try W.report([chrome()], host: reviewHost()), language: .zh)
        expect(d.state == .memoryShort, "\(d.state)")
        expect(d.suggestions.contains { $0.kind == .browserTabs }, "\(d.suggestions.map(\.id))")
        // The CPU side is still said, with its cause.
        expect(d.explanation.contains("CPU 也满了") && d.explanation.contains("内核 4.9 核"), d.explanation)
        let en = Diagnosis.make(try W.report([chrome()], host: reviewHost()), language: .en)
        expect(en.explanation.contains("CPU is full too") && en.explanation.contains("4.9 cores in the kernel"), en.explanation)
        // Below either bar the old rule stands: little kernel CPU, or a small swap.
        let light = Diagnosis.make(try W.report([chrome()], host: reviewHost(system: 29.9)), language: .zh)
        expect(light.state == .cpuBusy, "\(light.state)")
        var small = reviewHost(); small["swap_used_bytes"] = 6 * gib - 1
        try expect(Diagnosis.make(W.report([chrome()], host: small), language: .zh).state == .cpuBusy)
        // Normal pressure is never memory, however busy the kernel is.
        try expect(Diagnosis.make(W.report([chrome()], host: reviewHost(pressure: "normal")), language: .zh).state == .cpuBusy)
    }

    static func cpuPageKeepsMemoryAdviceWhenMemoryIsTight() throws {
        let d = Diagnosis.make(try W.report([chrome()], host: reviewHost(system: 10)), language: .zh)
        expect(d.state == .cpuBusy, "\(d.state)")
        expect(d.suggestions.contains { $0.kind == .browserTabs }, "\(d.suggestions.map(\.id))")
        expect(d.explanation.contains("内存也偏紧"), d.explanation)
        expect(d.tail?.contains("无明显 CPU 占用异常程序") == true, d.tail ?? "nil")
        // A CPU owner comes first; memory advice fills the rest, three at most.
        let busy = W.cpuOwner("worker", cpu: 620)
        let mixed = Diagnosis.make(try W.report([busy, chrome()], host: reviewHost(system: 10)), language: .en)
        expect(mixed.suggestions.map(\.id) == ["cpu:worker", "browser-tabs"], "\(mixed.suggestions.map(\.id))")
        expect(mixed.headline == "CPU is full, mainly from worker", mixed.headline)
        // No memory pressure: no memory advice, and the page says memory is fine.
        let calm = Diagnosis.make(try W.report([chrome()], host: reviewHost(pressure: "normal", system: 10)), language: .zh)
        expect(!calm.suggestions.contains { $0.kind == .browserTabs } && calm.explanation.contains("内存无压力"), calm.explanation)
    }

    /// L4: the review switched to "needs action" with Chrome selected; the list showed four
    /// orphans and the detail still showed Chrome. A filter that hides the selection now
    /// selects its first row; a filter that keeps it leaves it alone.
    @MainActor static func filterThatHidesTheSelectionMovesIt() async throws {
        let report = try W.report([
            ownerJSON("app:com.google.Chrome", mem: 26 * gib),
            ownerJSON("orphan:big", mem: 23 << 20, level: "act", kind: "orphan"),
            ownerJSON("orphan:small", mem: 12 << 20, level: "act", kind: "orphan"),
        ], host: W.host())
        let (model, _) = try await W.model(report)
        model.selectCategory(.all)
        model.selectedOwnerID = "app:com.google.Chrome"
        model.selectCategory(.needsAction)
        expect(model.selectedOwnerID == "orphan:big", model.selectedOwnerID ?? "nil")
        model.selectedOwnerID = "orphan:small"
        model.selectCategory(.orphans)
        expect(model.selectedOwnerID == "orphan:small", model.selectedOwnerID ?? "nil")
        model.selectCategory(.growing)
        expect(model.selectedOwnerID == nil, model.selectedOwnerID ?? "nil")
        // The slowdown page has no list; it keeps the selection for the way back.
        model.selectedOwnerID = "app:com.google.Chrome"
        model.selectCategory(.why)
        expect(model.selectedOwnerID == "app:com.google.Chrome")
        model.stop()
    }
}
