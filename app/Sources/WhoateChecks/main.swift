// Assertion runner used instead of `swift test`: under Command Line Tools the
// swift-testing macro plugin fails to load in about half of the builds
// (phases/05_gui HANDOFF). Exit status is non-zero on any failure or when no
// check ran.
import AppKit
import Foundation
import WhoateKit

// U-ACC-5: the diagnosis of one report file, as text. Pure functions, no engine and no signal.
if let path = ProcessInfo.processInfo.environment["WHOATE_WHY_REPORT"] {
    do {
        print(try WhySlowTests.walkthroughText(Data(contentsOf: URL(fileURLWithPath: path)), language: .zh))
        exit(0)
    } catch {
        FileHandle.standardError.write(Data("WHOATE_WHY_REPORT: \(error)\n".utf8))
        exit(2)
    }
}

// Some checks create real NSWindows; never show up as a foreground app.
NSApplication.shared.setActivationPolicy(.accessory)

// QA14 integration (tests/gui/tmux_jump.py): one real jump through WhoateKit's
// executor against the tmux server in TMUX_TMPDIR, then exit.
if let pane = ProcessInfo.processInfo.environment["WHOATE_TMUX_JUMP"] {
    let run = TmuxJump.processRunner()
    let (status, clients) = run(TmuxJump.listClients)
    let outcome = TmuxJump.jump(pane: pane, run: run)
    print("TMUX_JUMP \(outcome) list_clients_status=\(status) clients=\(TmuxJump.clients(clients).count) "
        + "tmpdir_set=\(ProcessInfo.processInfo.environment["TMUX_TMPDIR"] != nil)")
    if case .jumped = outcome { exit(0) }
    exit(1)
}

nonisolated(unsafe) var failures: [String] = []
nonisolated(unsafe) var skipReason: String?

/// Marks the running check as skipped: it is reported, never counted as passed.
func skip(_ reason: String) { skipReason = reason }

func fail(_ message: String, file: StaticString = #fileID, line: UInt = #line) {
    failures.append("\(file):\(line) \(message)")
}
func expect(_ condition: @autoclosure () throws -> Bool, _ message: @autoclosure () -> String = "",
            file: StaticString = #fileID, line: UInt = #line) rethrows {
    if try !condition() { fail("expectation failed \(message())", file: file, line: line) }
}
struct RequireFailed: Error {}
func require<T>(_ value: T?, file: StaticString = #fileID, line: UInt = #line) throws -> T {
    guard let value else {
        fail("required value was nil", file: file, line: line)
        throw RequireFailed()
    }
    return value
}

var checks: [(String, () throws -> Void)] = [
    ("WhySlowUITests.qa1_sidebarItem", WhySlowUITests.qa1_sidebarItem),
    ("WhySlowUITests.qa3_demoDataArguments", WhySlowUITests.qa3_demoDataArguments),
    ("WhySlowUITests.qa4_meters", WhySlowUITests.qa4_meters),
    ("WhySlowUITests.qa5_pageStructure", WhySlowUITests.qa5_pageStructure),
    ("WhySlowUITests.qa6_restartCommand", WhySlowUITests.qa6_restartCommand),
    ("WhySlowUITests.qa12_copy", WhySlowUITests.qa12_copy),
    ("WhySlowUITests.qa13_singleLayoutSwitch", WhySlowUITests.qa13_singleLayoutSwitch),
    ("WhySlowUITests.qa11_realSendIsTheDefault", WhySlowUITests.qa11_realSendIsTheDefault),
    ("WhySlowUITests.qa14_viewsUseBuiltInStyles", WhySlowUITests.qa14_viewsUseBuiltInStyles),
    ("WhySlowUITests.qa14_frozenFilesUnchanged", WhySlowUITests.qa14_frozenFilesUnchanged),
    ("DetailCopyTests.qa1_fourteenGroupsMatchTheCore", DetailCopyTests.qa1_fourteenGroupsMatchTheCore),
    ("DetailCopyTests.qa2_coveredOwnersGetFourParts", DetailCopyTests.qa2_coveredOwnersGetFourParts),
    ("DetailCopyTests.qa3_evidenceFoldsTheVerdict", DetailCopyTests.qa3_evidenceFoldsTheVerdict),
    ("DetailCopyTests.qa4_systemTextFollowsLevelAndCores", DetailCopyTests.qa4_systemTextFollowsLevelAndCores),
    ("DetailCopyTests.qa5_commandsHaveOneSourceAndNeverRun", DetailCopyTests.qa5_commandsHaveOneSourceAndNeverRun),
    ("DetailCopyTests.qa6_everythingElseStaysAsItWas", DetailCopyTests.qa6_everythingElseStaysAsItWas),
    ("DetailCopyTests.qa7_groupRules", DetailCopyTests.qa7_groupRules),
    ("DetailCopyTests.qa8_adviceMovesIntoTheEvidence", DetailCopyTests.qa8_adviceMovesIntoTheEvidence),
    ("DetailCopyTests.qa9_copiedTextIsUnchanged", DetailCopyTests.qa9_copiedTextIsUnchanged),
    ("DetailCopyTests.qa11_copyRules", DetailCopyTests.qa11_copyRules),
    ("BatchCloseTests.qa9_idleEligibility", BatchCloseTests.qa9_idleEligibility),
    ("BatchCloseTests.qa10_confirmationNumbersAndRecovery", BatchCloseTests.qa10_confirmationNumbersAndRecovery),
    ("WhySlowTests.qa1_thresholds", WhySlowTests.qa1_thresholds),
    ("WhySlowTests.qa2_missingEvidence", WhySlowTests.qa2_missingEvidence),
    ("WhySlowTests.qa5_cpuUnitsAndRouting", WhySlowTests.qa5_cpuUnitsAndRouting),
    ("WhySlowTests.qa3_memoryScenario", WhySlowTests.qa3_memoryScenario),
    ("WhySlowTests.walkthrough_printsEveryPart", WhySlowTests.walkthrough_printsEveryPart),
    ("WhySlowTests.walkthrough_rejectsBadInput", WhySlowTests.walkthrough_rejectsBadInput),
    ("WhySlowTests.qa4_memoryCandidates", WhySlowTests.qa4_memoryCandidates),
    ("WhySlowTests.qa6_incompleteTotals", WhySlowTests.qa6_incompleteTotals),
    ("WhySlowTests.qa7_trackerTransitions", WhySlowTests.qa7_trackerTransitions),
    ("WhySlowTests.qa14_dynamicCopy", WhySlowTests.qa14_dynamicCopy),
    ("ShortLivedCPUTests.qa10_bothViewsAttachCPUHover", ShortLivedCPUTests.qa10_bothViewsAttachCPUHover),
    ("ShortLivedCPUTests.qa4c_lightweightHostOmitsAttribution", ShortLivedCPUTests.qa4c_lightweightHostOmitsAttribution),
    ("ShortLivedCPUTests.qa10_cpuHoverOnlyShowsAttributionForFullReportData", ShortLivedCPUTests.qa10_cpuHoverOnlyShowsAttributionForFullReportData),
    ("DecodeTests.sampleFixtureDecodes", DecodeTests.sampleFixtureDecodes),
    ("DecodeTests.liveTickDecodes", DecodeTests.liveTickDecodes),
    ("DecodeTests.dumpTickFileDecodes", DecodeTests.dumpTickFileDecodes),
    ("DecodeTests.schemaPropertiesAllHaveCodingKeys", DecodeTests.schemaPropertiesAllHaveCodingKeys),
    ("DecodeTests.missingOptionalFieldsAndUnknownEnumsDoNotFail", DecodeTests.missingOptionalFieldsAndUnknownEnumsDoNotFail),
    ("DecodeTests.factValuesKeepTheirType", DecodeTests.factValuesKeepTheirType),
    ("DecodeTests.errorEnvelopeIsAFailure", DecodeTests.errorEnvelopeIsAFailure),
    ("DecodeTests.insightsComeFromTheLibrary", DecodeTests.insightsComeFromTheLibrary),
    ("PanelTests.rowsSortByMemoryMixSwarmsAndDoNotPinAct", PanelTests.rowsSortByMemoryMixSwarmsAndDoNotPinAct),
    ("PanelTests.cpuSortPutsUnknownLastAndShowsDash", PanelTests.cpuSortPutsUnknownLastAndShowsDash),
    ("PanelTests.confirmationListsEveryPidAndEstimatesOnlyFromReclaimable", PanelTests.confirmationListsEveryPidAndEstimatesOnlyFromReclaimable),
    ("PanelTests.systemOwnersAreProtected", PanelTests.systemOwnersAreProtected),
    ("PanelTests.resultShowsSignedChangeAndUnmeasured", PanelTests.resultShowsSignedChangeAndUnmeasured),
    ("PanelTests.forceStepReplacesStillAliveAndAddsChanges", PanelTests.forceStepReplacesStillAliveAndAddsChanges),
    ("PanelTests.forceCannotBeSentTwice", PanelTests.forceCannotBeSentTwice),
    ("PanelTests.footerShowsRefreshFailure", PanelTests.footerShowsRefreshFailure),
    ("PanelTests.pillsAndSubtitlesUseRealFields", PanelTests.pillsAndSubtitlesUseRealFields),
    ("PanelTests.headerPressureAndSystemAge", PanelTests.headerPressureAndSystemAge),
    ("PanelTests.formatting", PanelTests.formatting),
    ("EnvironmentTests.everyKeyHasBothLanguages", EnvironmentTests.everyKeyHasBothLanguages),
    ("EnvironmentTests.languageOrderMatchesCore", EnvironmentTests.languageOrderMatchesCore),
    ("EnvironmentTests.pathIsAppendedNeverReplaced", EnvironmentTests.pathIsAppendedNeverReplaced),
    ("EnvironmentTests.automationIsInertUnlessEnabled", EnvironmentTests.automationIsInertUnlessEnabled),
    ("Phase08Tests.derivedSessionsAreTitledAndSubtitledInOrder", Phase08Tests.derivedSessionsAreTitledAndSubtitledInOrder),
    ("Phase08Tests.cpuHeaderShowsUsageLoadAndBusyness", Phase08Tests.cpuHeaderShowsUsageLoadAndBusyness),
    ("Phase08Tests.adviceTextIsVisibleForEachEntry", Phase08Tests.adviceTextIsVisibleForEachEntry),
    ("Phase08Tests.curveDrawsOnlyTheLatestContinuousRun", Phase08Tests.curveDrawsOnlyTheLatestContinuousRun),
    ("Phase08Tests.automationTimersAreInertUnlessEnabled", Phase08Tests.automationTimersAreInertUnlessEnabled),
    ("Phase08Tests.hostCpuDecodesAndMatchesTheSchema", Phase08Tests.hostCpuDecodesAndMatchesTheSchema),
    ("Phase08Tests.englishTextHasNoCJK", Phase08Tests.englishTextHasNoCJK),
    ("Phase08Round3Tests.cpuAverageUsesOnlyTheLastTenSeconds", Phase08Round3Tests.cpuAverageUsesOnlyTheLastTenSeconds),
    ("Phase08Round3Tests.curveGapIsFortyFiveSecondsAndWindowThirtyMinutes", Phase08Round3Tests.curveGapIsFortyFiveSecondsAndWindowThirtyMinutes),
    ("Phase10DesignTests.sameNamedAppsGetDistinctTitlesAndAKindWord", Phase10DesignTests.sameNamedAppsGetDistinctTitlesAndAKindWord),
    ("Phase10DesignTests.swarmSubtitleNamesItsMainOwners", Phase10DesignTests.swarmSubtitleNamesItsMainOwners),
    ("Phase10DesignTests.menuBarItemIsNeverColoured", Phase10DesignTests.menuBarItemIsNeverColoured),
    ("Phase10DesignTests.mainWindowCategoriesAndAutomationSelection", Phase10DesignTests.mainWindowCategoriesAndAutomationSelection),
    ("Phase10DesignTests.detailCurveLeavesGapsAndCpuModeDrawsCpu", Phase10DesignTests.detailCurveLeavesGapsAndCpuModeDrawsCpu),
    ("Phase10Tests.partlyUnreadableCurvesDrawAndCarryOneN", Phase10Tests.partlyUnreadableCurvesDrawAndCarryOneN),
    ("Phase10Tests.sidebarFiltersAndCpuOrder", Phase10Tests.sidebarFiltersAndCpuOrder),
    ("Phase10Tests.cardsAppearOnlyWithData", Phase10Tests.cardsAppearOnlyWithData),
    ("Phase10Tests.systemServiceCardIsDisplayOnly", Phase10Tests.systemServiceCardIsDisplayOnly),
    ("Phase10Tests.overviewNamesWiredZonesAndGpuReason", Phase10Tests.overviewNamesWiredZonesAndGpuReason),
    ("Phase10Tests.detailsShowEverythingThePanelRowShows", Phase10Tests.detailsShowEverythingThePanelRowShows),
    ("Phase10Tests.toolbarUsesThePanelHeader", Phase10Tests.toolbarUsesThePanelHeader),
    ("Phase10Tests.tmuxJumpValidatesAndChoosesTheLatestClient", Phase10Tests.tmuxJumpValidatesAndChoosesTheLatestClient),
    ("Phase10Tests.titlesStayUniqueForThreeOrMoreAndSuffixCollisions", Phase10Tests.titlesStayUniqueForThreeOrMoreAndSuffixCollisions),
    ("Phase10Tests.allTotalCountsOwnersOnce", Phase10Tests.allTotalCountsOwnersOnce),
    ("Phase10Tests.cpuCurveBreaksWhereCpuIsMissing", Phase10Tests.cpuCurveBreaksWhereCpuIsMissing),
    ("Phase10Round3Tests.footerSaysQuitAndFullPanel", Phase10Round3Tests.footerSaysQuitAndFullPanel),
    ("Phase10Round3Tests.closeConfirmationCountsProcessesAndTheButtonsAreRed", Phase10Round3Tests.closeConfirmationCountsProcessesAndTheButtonsAreRed),
    ("Phase10Round3Tests.paneDetailsListItsSessions", Phase10Round3Tests.paneDetailsListItsSessions),
    ("Phase10Round3Tests.copiedDetailsCarryFactsButNoConversation", Phase10Round3Tests.copiedDetailsCarryFactsButNoConversation),
    ("Phase10Round3Tests.unreadableMemoryReadsAsALowerBound", Phase10Round3Tests.unreadableMemoryReadsAsALowerBound),
    ("Phase10Round3Tests.onlyThreeDetailButtonsRemain", Phase10Round3Tests.onlyThreeDetailButtonsRemain),
    ("Phase10Round3Tests.codexSessionsAreAgentRowsAndTheAppGroupsByFolder", Phase10Round3Tests.codexSessionsAreAgentRowsAndTheAppGroupsByFolder),
    ("Phase10Round4Tests.jumpOpensTheRowsCategory", Phase10Round4Tests.jumpOpensTheRowsCategory),
    ("Phase10Round4Tests.relationIsAPlainTree", Phase10Round4Tests.relationIsAPlainTree),
    ("Phase10Round4Tests.bigTreesMergeAndFold", Phase10Round4Tests.bigTreesMergeAndFold),
    ("Phase10Round4Tests.rootsKeepTheirOwnParents", Phase10Round4Tests.rootsKeepTheirOwnParents),
    ("Phase10Round4Tests.relationShowsNoTechnicalIdentifiers", Phase10Round4Tests.relationShowsNoTechnicalIdentifiers),
    ("Phase10Round4Tests.detailsDrawACpuCurveWithHoles", Phase10Round4Tests.detailsDrawACpuCurveWithHoles),
    ("Phase10Round4Tests.cpuReadsAsALowerBound", Phase10Round4Tests.cpuReadsAsALowerBound),
    ("Phase10Round6Tests.mainWindowTitleIsTheWordmark", Phase10Round6Tests.mainWindowTitleIsTheWordmark),
    ("Phase10Round6Tests.doubleClickedPanelRowsOpenTheirRow", Phase10Round6Tests.doubleClickedPanelRowsOpenTheirRow),
    ("Phase10Round7Tests.closeConfirmationListsProgramsInPlainWords", Phase10Round7Tests.closeConfirmationListsProgramsInPlainWords),
    ("Phase10Round7Tests.closeConfirmationIsOneSheetOverTheWholeWindow", Phase10Round7Tests.closeConfirmationIsOneSheetOverTheWholeWindow),
    ("Phase10Round7Tests.gitMonitorReadsAsItsRepository", Phase10Round7Tests.gitMonitorReadsAsItsRepository),
    ("Phase10Round7Tests.spreadGroupsAreNormalAndSayWhoUsesThem", Phase10Round7Tests.spreadGroupsAreNormalAndSayWhoUsesThem),
    ("Phase10Round7Tests.menuBarShowsTheMonochromePie", { try Phase10Round7Tests.menuBarShowsTheMonochromePie() }),
    ("Phase10Round7Tests.memoryNumbersSayWhatTheyAre", Phase10Round7Tests.memoryNumbersSayWhatTheyAre),
    ("Phase10Round7Tests.everyShownMemoryNumberHasALabel", Phase10Round7Tests.everyShownMemoryNumberHasALabel),
    ("Phase10Round7Tests.verdictSentencesGetUnitsAndTheLabel", Phase10Round7Tests.verdictSentencesGetUnitsAndTheLabel),
    ("Phase10Round9Tests.appOpenedFromAPaneReadsAsTheApp", Phase10Round9Tests.appOpenedFromAPaneReadsAsTheApp),
    ("LaunchdJobTests.launchAgentReadsAsAServiceNotAnOrphan", LaunchdJobTests.launchAgentReadsAsAServiceNotAnOrphan),
    ("WhyCopyTests.ownerWordingIsUsed", WhyCopyTests.ownerWordingIsUsed),
    ("WhyCopyTests.calmSaysWhichOfCPUAndMemoryIsFine", WhyCopyTests.calmSaysWhichOfCPUAndMemoryIsFine),
    ("WhyCopyTests.scopeLineOpensActivityMonitor", WhyCopyTests.scopeLineOpensActivityMonitor),
    ("WhyCopyTests.memoryAndCPUSentencesJoinWithoutAFinalStop", WhyCopyTests.memoryAndCPUSentencesJoinWithoutAFinalStop),
    ("WhyCopyTests.noLineEndsInAFullStop", WhyCopyTests.noLineEndsInAFullStop),
    ("WhyCopyTests.entryNameFollowsTheState", WhyCopyTests.entryNameFollowsTheState),
    ("VersionLinkTests.versionOpensTheIssuesPage", VersionLinkTests.versionOpensTheIssuesPage),
    ("Phase10Round10Tests.sidebarKindsAddTheFootprintsTheirListShows", Phase10Round10Tests.sidebarKindsAddTheFootprintsTheirListShows),
    ("Phase10Round10Tests.aiAppsAndSessionsShareAIAndAgent", Phase10Round10Tests.aiAppsAndSessionsShareAIAndAgent),
    ("Phase10Round10Tests.rowsSayWhereTheyWereStarted", Phase10Round10Tests.rowsSayWhereTheyWereStarted),
    ("Phase10Round10Tests.closedMainWindowIsNotRedrawnEachTick", Phase10Round10Tests.closedMainWindowIsNotRedrawnEachTick),
    ("Phase11Tests.qa13_aboutShowsVersionLinksAndNoUpdateCheck", Phase11Tests.qa13_aboutShowsVersionLinksAndNoUpdateCheck),
    ("Phase11Tests.qa15_newTextIsInBothLanguagesWithoutCJKInEnglish", Phase11Tests.qa15_newTextIsInBothLanguagesWithoutCJKInEnglish),
]
#if WHOATE_FIXTURE
checks.append(("DecodeTests.replayTickDecodes", DecodeTests.replayTickDecodes))
checks.append(("WhySlowUITests.qa3_demoDataThroughRealReplay", WhySlowUITests.qa3_demoDataThroughRealReplay))
#endif

let filter = CommandLine.arguments.dropFirst().first
var passed = 0, failed = 0, skipped = 0
for (name, check) in checks where filter.map({ name.contains($0) }) ?? true {
    failures = []
    skipReason = nil
    do { try check() } catch { if !(error is RequireFailed) { fail("threw \(error)") } }
    if failures.isEmpty, let skipReason {
        skipped += 1
        print("– \(name) skipped: \(skipReason)")
    } else if failures.isEmpty {
        passed += 1
        print("✔ \(name)")
    } else {
        failed += 1
        print("✘ \(name)")
        failures.forEach { print("    \($0)") }
    }
}
let asyncChecks: [(String, @MainActor () async throws -> Void)] = [
    ("UserReviewTests.filterThatHidesTheSelectionMovesIt", UserReviewTests.filterThatHidesTheSelectionMovesIt),
    ("WhySlowUITests.qa2_defaultLanding", WhySlowUITests.qa2_defaultLanding),
    ("WhySlowUITests.qa2_focusSurvivesTheVisibilityReset", WhySlowUITests.qa2_focusSurvivesTheVisibilityReset),
    ("WhySlowUITests.qa7_browserAndSessions", WhySlowUITests.qa7_browserAndSessions),
    ("WhySlowUITests.qa8_cpuButtons", WhySlowUITests.qa8_cpuButtons),
    ("WhySlowUITests.qa9_panel", WhySlowUITests.qa9_panel),
    ("WhySlowUITests.qa10_closeCard", WhySlowUITests.qa10_closeCard),
    ("WhySlowUITests.qa11_batchStandIn", WhySlowUITests.qa11_batchStandIn),
    ("WhySlowUITests.qa13_whyPageSkipsListHistories", WhySlowUITests.qa13_whyPageSkipsListHistories),
    ("WhySlowUITests.replay_neverSignals", WhySlowUITests.replay_neverSignals),
    ("WhySlowUITests.finalRound_spotlightRestartCost", WhySlowUITests.finalRound_spotlightRestartCost),
    ("WhySlowUITests.finalRound_closeOwnerHasNoPaneNumber", WhySlowUITests.finalRound_closeOwnerHasNoPaneNumber),
    ("WhySlowUITests.ownerRound_noHatch", WhySlowUITests.ownerRound_noHatch),
    ("WhySlowUITests.ownerRound_barHasNoWords", WhySlowUITests.ownerRound_barHasNoWords),
    ("WhySlowUITests.ownerRound_panelHeader", WhySlowUITests.ownerRound_panelHeader),
    ("WhySlowUITests.ownerRound_physicalBar", WhySlowUITests.ownerRound_physicalBar),
    ("TmuxTotalTests.tmuxAddsTheSessionsInItsPanes", TmuxTotalTests.tmuxAddsTheSessionsInItsPanes),
    ("TmuxTotalTests.memoryBarsFoldTmuxIntoOther", TmuxTotalTests.memoryBarsFoldTmuxIntoOther),
    ("TmuxTotalTests.tmuxListNestsSessionsUnderPanes", TmuxTotalTests.tmuxListNestsSessionsUnderPanes),
    ("TmuxTotalTests.tmuxListOrdersByCombinedAndKeepsLoneSessions", TmuxTotalTests.tmuxListOrdersByCombinedAndKeepsLoneSessions),
    ("AgentToolsTests.openDesignHermesAndTheGatewayAreUnderAIAndAgent", AgentToolsTests.openDesignHermesAndTheGatewayAreUnderAIAndAgent),
    ("AgentToolsTests.kimiAndHermesHaveDisplayNames", AgentToolsTests.kimiAndHermesHaveDisplayNames),
    ("PluralTests.englishCountsOfOneAreSingular", PluralTests.englishCountsOfOneAreSingular),
    ("UserReviewTests.kernelAndSwapMeanMemoryEvenWithKnownPaging", UserReviewTests.kernelAndSwapMeanMemoryEvenWithKnownPaging),
    ("UserReviewTests.cpuPageKeepsMemoryAdviceWhenMemoryIsTight", UserReviewTests.cpuPageKeepsMemoryAdviceWhenMemoryIsTight),
    ("UserReviewTests.shareOfPhysicalMemory", UserReviewTests.shareOfPhysicalMemory),
    ("UserReviewTests.browserSaysHowManyTabsAreOpen", UserReviewTests.browserSaysHowManyTabsAreOpen),
    ("UserReviewTests.copyDetailsLeadsWithTheConclusionAndKeyNumbers", UserReviewTests.copyDetailsLeadsWithTheConclusionAndKeyNumbers),
    ("UserReviewTests.copyTrendUsesTimeAndLikeForLikePoints", UserReviewTests.copyTrendUsesTimeAndLikeForLikePoints),
    ("WhySlowUITests.ownerRound_pagedBar", WhySlowUITests.ownerRound_pagedBar),
    ("WhySlowUITests.ownerRound_memoryBarsWiring", WhySlowUITests.ownerRound_memoryBarsWiring),
    ("WhySlowUITests.ownerRound_amountCaption", WhySlowUITests.ownerRound_amountCaption),
    ("WhySlowUITests.ownerRound_kindColours", WhySlowUITests.ownerRound_kindColours),
    ("WhySlowUITests.ownerRound_rowOpensOwner", WhySlowUITests.ownerRound_rowOpensOwner),
    ("WhySlowUITests.ownerRound_noPaneNumbers", WhySlowUITests.ownerRound_noPaneNumbers),
    ("WhySlowUITests.ownerRound_header", WhySlowUITests.ownerRound_header),
    ("WhySlowUITests.styleA_copyMatchesJSON", WhySlowUITests.styleA_copyMatchesJSON),
    ("WhySlowUITests.styleA_exactNewCopy", WhySlowUITests.styleA_exactNewCopy),
    ("WhySlowUITests.styleA_meterCategories", WhySlowUITests.styleA_meterCategories),
    ("WhySlowUITests.styleA_suggestionLook", WhySlowUITests.styleA_suggestionLook),
    ("WhySlowUITests.styleA_styleFile", WhySlowUITests.styleA_styleFile),
    ("WhySlowUITests.styleA_pageWiring", WhySlowUITests.styleA_pageWiring),
    ("WhySlowUITests.styleA_listAndPanelWiring", WhySlowUITests.styleA_listAndPanelWiring),
    ("WhySlowUITests.styleA_detailWiring", WhySlowUITests.styleA_detailWiring),
    ("WhySlowUITests.styleA_closeCardWiring", WhySlowUITests.styleA_closeCardWiring),
    ("BatchCloseTests.qa11_revalidationAndSingleSend", BatchCloseTests.qa11_revalidationAndSingleSend),
    ("BatchCloseTests.qa12_sessionResultsAndForce", BatchCloseTests.qa12_sessionResultsAndForce),
    ("BatchCloseTests.qa12_goneProcessIsNotAFailure", BatchCloseTests.qa12_goneProcessIsNotAFailure),
    ("BatchCloseTests.singleClose_sendsOnlyPidsTheOwnerStillHolds", BatchCloseTests.singleClose_sendsOnlyPidsTheOwnerStillHolds),
    ("BatchCloseTests.qa12_crossFlowLeaseAndCancellation", BatchCloseTests.qa12_crossFlowLeaseAndCancellation),
    ("BatchCloseTests.qa14_dynamicCopyAndFailures", BatchCloseTests.qa14_dynamicCopyAndFailures),
    ("WhySlowTests.qa8_languageDoesNotAdvanceTracker", WhySlowTests.qa8_languageDoesNotAdvanceTracker),
    ("WhySlowTests.qa8_visiblePublication", WhySlowTests.qa8_visiblePublication),
    ("WhySlowTests.qa13_defaultLanding", WhySlowTests.qa13_defaultLanding),
    ("ShortLivedCPUTests.qa8_readableCPUDrivesPlainAndSmoothedOrder", { try ShortLivedCPUTests.qa8_readableCPUDrivesPlainAndSmoothedOrder() }),
    ("RefreshTests.hiddenStaysPausedAndVisibleUsesOneEngine", RefreshTests.hiddenStaysPausedAndVisibleUsesOneEngine),
    ("RefreshTests.failuresPreserveBothGoodValuesAndIndependentErrors", RefreshTests.failuresPreserveBothGoodValuesAndIndependentErrors),
    ("RefreshTests.stopDropsLateTickAndRestartKeepsOneEngine", RefreshTests.stopDropsLateTickAndRestartKeepsOneEngine),
    ("RefreshTests.realWindowAdapterPublishesShowOrderOutAndClose", RefreshTests.realWindowAdapterPublishesShowOrderOutAndClose),
    ("RefreshTests.nativeHostDecodesTheNewAbi", RefreshTests.nativeHostDecodesTheNewAbi),
    ("RefreshTests.oldCloseCannotOverwriteAReattachedVisibleWindow", RefreshTests.oldCloseCannotOverwriteAReattachedVisibleWindow),
    ("RefreshTests.visibleCadenceIncludesWorkRatherThanAddingTwoSeconds", RefreshTests.visibleCadenceIncludesWorkRatherThanAddingTwoSeconds),
    ("Phase08Tests.panelAndMainWindowShareOneSort", Phase08Tests.panelAndMainWindowShareOneSort),
    ("Phase08Tests.panelCurvesUseRawHistoryNotTheTickCopy", Phase08Tests.panelCurvesUseRawHistoryNotTheTickCopy),
    ("Phase08Tests.mainWindowSwitchesPolicyAndIsRaisedNotDuplicated", { try Phase08Tests.mainWindowSwitchesPolicyAndIsRaisedNotDuplicated() }),
    ("Phase08Tests.quitGoesThroughOneInjectedTerminate", { try Phase08Tests.quitGoesThroughOneInjectedTerminate() }),
    ("Phase08Round3Tests.cpuOrderHoldsStillWhenLeadersAlternate", Phase08Round3Tests.cpuOrderHoldsStillWhenLeadersAlternate),
    ("Phase08Round3Tests.cpuOrderLetsARealJumpThrough", Phase08Round3Tests.cpuOrderLetsARealJumpThrough),
    ("Phase08Round3Tests.hoverFreezesCpuOrderOnly", Phase08Round3Tests.hoverFreezesCpuOrderOnly),
    ("Phase08Round3Tests.hiddenFullTicksEvery30SecondsPaused", Phase08Round3Tests.hiddenFullTicksEvery30SecondsPaused),
    ("Phase10Tests.menuBarImageIsAlwaysATemplate", { try Phase10Tests.menuBarImageIsAlwaysATemplate() }),
    ("Phase10Tests.openingTheMainWindowPutsThePanelAway", { try Phase10Tests.openingTheMainWindowPutsThePanelAway() }),
    ("Phase10Tests.mainWindowRowsGetHistories", Phase10Tests.mainWindowRowsGetHistories),
    ("Phase10Tests.jumpButtonIsGreyedOutsideTmuxAndResultsStayWithTheirRow", { try Phase10Tests.jumpButtonIsGreyedOutsideTmuxAndResultsStayWithTheirRow() }),
    ("Phase10Tests.scrolledIntoViewRowsGetHistories", Phase10Tests.scrolledIntoViewRowsGetHistories),
    ("Phase10Round4Tests.onlyWhoatesSelectionsScroll", Phase10Round4Tests.onlyWhoatesSelectionsScroll),
    ("Phase11Tests.qa4_eachKeyReadsBackFromTheSameSuiteAndBadValuesFallBack", { try Phase11Tests.qa4_eachKeyReadsBackFromTheSameSuiteAndBadValuesFallBack() }),
    ("Phase11Tests.qa20_firstLaunchRunsOnceAndNeverUnderPlainAutomation", { Phase11Tests.qa20_firstLaunchRunsOnceAndNeverUnderPlainAutomation() }),
    ("Phase11Tests.qa5_appearanceFollowsTheSettingUnlessAutomationSetsOne", { Phase11Tests.qa5_appearanceFollowsTheSettingUnlessAutomationSetsOne() }),
    ("Phase11Tests.qa6_languageChangesTheTextAtOnceAndTellsTheEngineOnce", Phase11Tests.qa6_languageChangesTheTextAtOnceAndTellsTheEngineOnce),
    ("Phase11Tests.qa6_hiddenLanguageChangeReachesTheEngineAtOnce", Phase11Tests.qa6_hiddenLanguageChangeReachesTheEngineAtOnce),
    ("Phase11Tests.qa7_iconOnlyDropsTheTextAndKeepsTheImage", { try Phase11Tests.qa7_iconOnlyDropsTheTextAndKeepsTheImage() }),
    ("Phase11Tests.qa8_powerSavingDoublesTheCadenceFromTheNextSleep", Phase11Tests.qa8_powerSavingDoublesTheCadenceFromTheNextSleep),
    ("Phase11Tests.qa9_openAtLoginShowsTheSystemsStatus", { try Phase11Tests.qa9_openAtLoginShowsTheSystemsStatus() }),
    ("Phase11Tests.qa10_notificationsAskOnceThrottleAndOpenTheirRow", Phase11Tests.qa10_notificationsAskOnceThrottleAndOpenTheirRow),
    ("Phase11Tests.qa11_installLinksIntoTheFirstWritableDirectoryOnPath", { try Phase11Tests.qa11_installLinksIntoTheFirstWritableDirectoryOnPath() }),
    ("Phase11Tests.qa12_copyForAIIsTheBundledCLIsAgentGuide", Phase11Tests.qa12_copyForAIIsTheBundledCLIsAgentGuide),
]
for (name, check) in asyncChecks where filter.map({ name.contains($0) }) ?? true {
    failures = []
    skipReason = nil
    do { try await check() } catch { if !(error is RequireFailed) { fail("threw \(error)") } }
    if failures.isEmpty, let skipReason { skipped += 1; print("– \(name) skipped: \(skipReason)") }
    else if failures.isEmpty { passed += 1; print("✔ \(name)") }
    else { failed += 1; print("✘ \(name)"); failures.forEach { print("    \($0)") } }
}
print("WHOATE_CHECKS passed=\(passed) failed=\(failed) skipped=\(skipped)")
exit(failed == 0 && passed > 0 ? 0 : 1)
