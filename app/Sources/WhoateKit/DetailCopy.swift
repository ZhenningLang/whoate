// U-BEH-9: the details' fixed four parts for 7 system services and 7 non-ok verdict
// rules, in plain words, with the original verdict folded away as evidence. Interface
// only: the CLI, the JSON and the copied text keep the verdict as it is (U-CTR-3).
// Restart commands are read from the catalogue, never written here (U-CTR-8).
import Foundation

public struct DetailCopy: Equatable, Sendable {
    public struct Section: Equatable, Sendable {
        public var title: String
        public var text: String
        /// Selectable text only, under "what to do"; whoate never runs it.
        public var command: String?
    }
    /// Always in this order: what it is, the impact now, what to do, the cost.
    public var sections: [Section]
    public var evidenceTitle: String
    /// The verdict in the app's units (R21), bytes left as the core wrote them.
    public var evidence: String
    /// What the advice card shows for an owner without copy.
    public var advice: [Advice.Item]

    private struct Parts {
        var what, impact, action, cost: L10nKey
    }
    private static let table: [String: Parts] = [
        "system.fseventsd": Parts(what: .detailFseventsdWhat, impact: .detailFseventsdImpact, action: .detailFseventsdAction, cost: .detailFseventsdCost),
        "system.mds": Parts(what: .detailMdsWhat, impact: .detailMdsImpact, action: .detailMdsAction, cost: .detailMdsCost),
        "system.mds_stores": Parts(what: .detailMdsStoresWhat, impact: .detailMdsStoresImpact, action: .detailMdsStoresAction, cost: .detailMdsStoresCost),
        "system.mdworker": Parts(what: .detailMdworkerWhat, impact: .detailMdworkerImpact, action: .detailMdworkerAction, cost: .detailMdworkerCost),
        "system.mdworker_shared": Parts(what: .detailMdworkerSharedWhat, impact: .detailMdworkerSharedImpact, action: .detailMdworkerSharedAction, cost: .detailMdworkerSharedCost),
        "system.WindowServer": Parts(what: .detailWindowServerWhat, impact: .detailWindowServerImpact, action: .detailWindowServerAction, cost: .detailWindowServerCost),
        "system.kernel_task": Parts(what: .detailKernelTaskWhat, impact: .detailKernelTaskImpact, action: .detailKernelTaskAction, cost: .detailKernelTaskCost),
        "orphan-dev-server": Parts(what: .detailOrphanDevServerWhat, impact: .detailOrphanDevServerImpact, action: .detailOrphanDevServerAction, cost: .detailOrphanDevServerCost),
        "orphan-heavy": Parts(what: .detailOrphanHeavyWhat, impact: .detailOrphanHeavyImpact, action: .detailOrphanHeavyAction, cost: .detailOrphanHeavyCost),
        "swarm-burst": Parts(what: .detailSwarmBurstWhat, impact: .detailSwarmBurstImpact, action: .detailSwarmBurstAction, cost: .detailSwarmBurstCost),
        "swarm-spread": Parts(what: .detailSwarmSpreadWhat, impact: .detailSwarmSpreadImpact, action: .detailSwarmSpreadAction, cost: .detailSwarmSpreadCost),
        "leak-suspect": Parts(what: .detailLeakSuspectWhat, impact: .detailLeakSuspectImpact, action: .detailLeakSuspectAction, cost: .detailLeakSuspectCost),
        "fast-growth": Parts(what: .detailFastGrowthWhat, impact: .detailFastGrowthImpact, action: .detailFastGrowthAction, cost: .detailFastGrowthCost),
        "idle-agent": Parts(what: .detailIdleAgentWhat, impact: .detailIdleAgentImpact, action: .detailIdleAgentAction, cost: .detailIdleAgentCost),
    ]

    static let rules: Set<String> = Set(table.keys)
    /// A rule's own text keys, in section order.
    static func keys(_ rule: String) -> [L10nKey]? {
        table[rule].map { [$0.what, $0.impact, $0.action, $0.cost] }
    }

    /// A user rule keeps the built-in rule id (it only adds facts), so its fact decides: it stays in the open.
    static func covers(_ owner: Owner) -> Bool {
        let rule = owner.verdict.rule
        return table[rule] != nil && !rule.hasPrefix("swarm-") && !owner.facts.contains { $0.key == "user_rule" }
    }

    /// The rule and the group's shape must agree; any other pairing stays as it was.
    static func covers(_ swarm: Swarm) -> Bool {
        switch swarm.shape {
        case .burst: swarm.verdict.rule == "swarm-burst"
        case .spread: swarm.verdict.rule == "swarm-spread"
        case .unknown: false
        }
    }

    static func make(_ owner: Owner, catalog: [String: Insight], language: Language) -> DetailCopy? {
        let rule = owner.verdict.rule
        guard covers(owner), let parts = table[rule] else { return nil }
        var impact = L10n.text(parts.impact, language), action = L10n.text(parts.action, language)
        // Review H3: a growing browser is its tabs, not "a large task".
        if rule == "fast-growth" || rule == "leak-suspect", let tabs = owner.openTabs {
            impact = L10n.format(.detailBrowserGrowthImpact, language, "\(tabs)")
            action = L10n.text(.detailBrowserGrowthAction, language)
        }
        if rule.hasPrefix("system.") {
            let cores = cores(owner)
            if rule == "system.kernel_task" {
                if let cores { impact = join(L10n.format(.detailCores, language, cores), impact, language) }
            } else if owner.verdict.level == .watch || owner.verdict.level == .act {
                let high = cores.map { L10n.format(.detailHighCores, language, $0) } ?? L10n.text(.detailHigh, language)
                impact = join(high, impact, language)
            } else if owner.unknownMemCount > 0 {
                // The core cannot reach a gate without the number (level ok): "below" would be a guess (U-CTR-5).
                let unread = L10n.text(.detailUnread, language)
                impact = cores.map { join(unread, L10n.format(.detailCores, language, $0), language) } ?? unread
                action = join(L10n.text(.detailUnreadPrefix, language), action, language)
            } else {
                // Level ok is no proof of a small footprint: most gates also need a long uptime, so the
                // text never says the footprint is low. Nor that nothing needs doing: this judges the service
                // alone, and the diagnosis may still suggest this restart when memory is short (U-BEH-4).
                impact = cores.map { L10n.format(.detailBelowCores, language, $0) } ?? L10n.text(.detailBelow, language)
                action = join(L10n.text(.detailLaterPrefix, language), action, language)
            }
        }
        return assemble(parts, impact: impact, action: action, command: catalog[rule]?.system?.command, verdict: owner.verdict.text,
                        advice: Advice.items(owner.insights, catalog: catalog, language: language), language)
    }

    /// A spread group's two plain sentences live in the parts (R19), next to the rule's own text.
    public static func make(_ swarm: Swarm, owners: [String: Owner], language: Language) -> DetailCopy? {
        guard covers(swarm), let parts = table[swarm.verdict.rule] else { return nil }
        var impact = L10n.text(parts.impact, language), action = L10n.text(parts.action, language)
        if Spread.isSpread(swarm) {
            let users = Spread.users(swarm, owners: owners, language: language)
            impact = join(Spread.summary(swarm, users: users, language: language), impact, language)
            action = join(action, Spread.advice(users, owners: owners, language: language), language)
        }
        return assemble(parts, impact: impact, action: action, command: nil, verdict: swarm.verdict.text, advice: [], language)
    }

    private static func assemble(_ parts: Parts, impact: String, action: String, command: String?, verdict: String,
                                 advice: [Advice.Item], _ language: Language) -> DetailCopy {
        func section(_ title: L10nKey, _ text: String, command: String? = nil) -> Section {
            Section(title: L10n.text(title, language), text: text, command: command)
        }
        return DetailCopy(sections: [section(.detailWhat, L10n.text(parts.what, language)), section(.detailImpact, impact),
                                     section(.detailAction, action, command: command), section(.detailCost, L10n.text(parts.cost, language))],
                          evidenceTitle: L10n.text(.detailEvidence, language), evidence: MemoryWording.verdict(verdict, language), advice: advice)
    }

    /// Cores by Format.cpu's rule (U-CTR-5): partly unreadable is a lower bound; nothing
    /// readable, or a figure that rounds to zero, says no number at all.
    private static func cores(_ owner: Owner) -> String? {
        let readable = (owner.unknownCPUCount ?? 0) > 0 ? owner.cpuPctReadable : nil
        guard let percent = owner.cpuPct ?? readable else { return nil }
        let text = String(format: "%.1f", percent / 100)
        guard text != "0.0" else { return nil }
        return (owner.cpuPct == nil ? "≥ " : "") + text
    }

    /// Chinese sentences run on; English ones take a space.
    private static func join(_ first: String, _ second: String, _ language: Language) -> String {
        first + (language == .zh ? "" : " ") + second
    }
}
