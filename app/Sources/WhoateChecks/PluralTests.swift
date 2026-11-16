// Owner 2026-11-16: "1 owners" (and every "%@ <noun>s" in English) reads wrong when the
// count is 1. L10n.format makes the noun singular for exactly "1"; Chinese has no plural.
import Foundation
@testable import WhoateKit

enum PluralTests {
    static func englishCountsOfOneAreSingular() throws {
        let one: [(L10nKey, [String], String)] = [
            (.memListHeader, ["1"], "1 owner · by footprint"),
            (.ownersCount, ["1"], "1 owner"),
            (.processCount, ["1"], "1 process"),
            (.unknownMem, ["1"], "1 process unreadable"),
            (.unknownCPU, ["1"], "CPU unreadable for 1 process"),
            (.paneExpand, ["1"], "Show 1 session"),
            (.whySessionCount, ["1"], "1 session in total"),
            (.adviceCount, ["1"], "1 suggestion"),
            (.copies, ["1"], "1 copy"),
            (.whyCores, ["1"], "1 core"),
            (.stillAliveQuestion, ["1"], "1 process is still running. Force quit?"),
            (.confirmSummary, ["1", "1.0G"], "Ends 1 process and frees about 1.0G of physical memory."),
            (.ownedBy, ["1", "Claude Code 1"], "across 1 owner: Claude Code 1"),
        ]
        for (key, args, want) in one {
            let got = L10n.format(key, .en, args)
            expect(got == want, "\(key): \(got)")
        }
        // Other counts keep the plural; decimals, "11" and "21" are not "1".
        for (key, args, want) in [
            (L10nKey.memListHeader, ["9"], "9 owners · by footprint"),
            (.memListHeader, ["11"], "11 owners · by footprint"),
            (.processCount, ["21"], "21 processes"),
            (.whyCores, ["1.5"], "1.5 cores"),
            (.whyCores, ["0"], "0 cores"),
            (.stillAliveQuestion, ["2"], "2 processes are still running. Force quit?"),
        ] {
            let got = L10n.format(key, .en, args)
            expect(got == want, "\(key) \(args): \(got)")
        }
        expect(L10n.format(.memListHeader, .zh, "1") == "1 个归属 · 按占用排序")
    }
}
