// Owner 2026-11-07 (screenshot 20261106_191935): a LaunchAgent such as the Hermes
// gateway is a background service named by its job label, never an orphan.
// The core gives it `launchd_job` (certain) and kind service.
import Foundation
@testable import WhoateKit

enum LaunchdJobTests {
    static func launchAgentReadsAsAServiceNotAnOrphan() throws {
        let evidence = [["kind": "launchd_job", "detail": "ai.hermes.gateway", "confidence": "certain"]]
        let gateway = try decodeValue(Owner.self, ownerJSON("service:81805", mem: 191 << 20, kind: "service", pids: [81805, 81818, 81902],
                                                            overrides: ["label": "ai.hermes.gateway", "evidence": evidence]))
        let (zh, guess) = Detail.how(gateway, owners: [gateway], language: .zh)
        expect(zh == "登记在 macOS 里的后台服务，由系统按登记启动，不是没人管的进程。" && !guess, zh)
        let (en, _) = Detail.how(gateway, owners: [gateway], language: .en)
        expect(en == "A background service registered with macOS and started by it; not a stray process.", en)
        for how in [zh, en] {
            for word in ["收养", "adopted", "孤儿", "orphan", "推测", "guess"] { expect(!how.contains(word), "\(word): \(how)") }
        }
        expect(RowNames.title(gateway, .zh) == "ai.hermes.gateway", RowNames.title(gateway, .zh))
        let report = try decodeValue(Report.self, reportJSON(owners: [ownerJSON(gateway.id, mem: 191 << 20, kind: "service",
                                                                                pids: gateway.pids,
                                                                                overrides: ["label": gateway.label, "evidence": evidence])]))
        let row = try require(Phase10Tests.rows(report).first)
        expect(!MainWindowModel.matches(row, .orphans), "not under orphans")
    }
}
