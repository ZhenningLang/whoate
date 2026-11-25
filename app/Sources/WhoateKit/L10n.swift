// Interface strings in Chinese and English. The language is resolved in the
// same order as whoate-core's Language::system() so the engine's diagnosis
// text and the interface never mix languages.
import Foundation

public enum Language: Sendable, Equatable {
    case zh, en

    public static func from(locale: String) -> Language {
        locale.trimmingCharacters(in: .whitespaces).lowercased().hasPrefix("zh") ? .zh : .en
    }

    /// LC_ALL → LC_MESSAGES → global AppleLanguages → LANG (default "en").
    public static func resolve(environment: [String: String], appleLanguages: [String]?) -> Language {
        for key in ["LC_ALL", "LC_MESSAGES"] {
            if let value = environment[key], !value.isEmpty { return from(locale: value) }
        }
        if let first = appleLanguages?.first(where: { !$0.isEmpty }) { return from(locale: first) }
        return from(locale: environment["LANG"] ?? "en")
    }

    /// Reads the global domain like `defaults read -g AppleLanguages`.
    public static func system() -> Language {
        let global = UserDefaults.standard.persistentDomain(forName: UserDefaults.globalDomain)
        return resolve(
            environment: ProcessInfo.processInfo.environment,
            appleLanguages: global?["AppleLanguages"] as? [String]
        )
    }
}

public enum L10nKey: String, CaseIterable, Sendable {
    case detailWhat, detailImpact, detailAction, detailCost, detailEvidence, detailHigh, detailHighCores, detailBelow, detailBelowCores, detailCores, detailLaterPrefix, detailUnread, detailUnreadPrefix
    case detailFseventsdWhat, detailFseventsdImpact, detailFseventsdAction, detailFseventsdCost
    case detailMdsWhat, detailMdsImpact, detailMdsAction, detailMdsCost
    case detailMdsStoresWhat, detailMdsStoresImpact, detailMdsStoresAction, detailMdsStoresCost
    case detailMdworkerWhat, detailMdworkerImpact, detailMdworkerAction, detailMdworkerCost
    case detailMdworkerSharedWhat, detailMdworkerSharedImpact, detailMdworkerSharedAction, detailMdworkerSharedCost
    case detailWindowServerWhat, detailWindowServerImpact, detailWindowServerAction, detailWindowServerCost
    case detailKernelTaskWhat, detailKernelTaskImpact, detailKernelTaskAction, detailKernelTaskCost
    case detailOrphanDevServerWhat, detailOrphanDevServerImpact, detailOrphanDevServerAction, detailOrphanDevServerCost
    case detailOrphanHeavyWhat, detailOrphanHeavyImpact, detailOrphanHeavyAction, detailOrphanHeavyCost
    case detailSwarmBurstWhat, detailSwarmBurstImpact, detailSwarmBurstAction, detailSwarmBurstCost
    case detailSwarmSpreadWhat, detailSwarmSpreadImpact, detailSwarmSpreadAction, detailSwarmSpreadCost
    case detailLeakSuspectWhat, detailLeakSuspectImpact, detailLeakSuspectAction, detailLeakSuspectCost
    case detailFastGrowthWhat, detailFastGrowthImpact, detailFastGrowthAction, detailFastGrowthCost
    case detailIdleAgentWhat, detailIdleAgentImpact, detailIdleAgentAction, detailIdleAgentCost
    case whyJudging, whyJudgingDetail, whyMemory, whyMemoryDetail, whyPaging, whyPagingMissing
    case whyRestart, whyRestartCost, whySpotlightRestartCost, whyTabs, whyTabsCost, whySessions, whySaveWork, whyCloseOwner, whyCloseCost
    case whyRemaining, whyEnough, whyIncompleteTail, whyNoAction, whySessionTotal, whyKernel
    case whyCPU, whyCPUOwner, whyCPUKernel, whyNoCulprit, whyCPUDetail, whyCPUUnknownCores
    case whyInspectOwner, whyCPUCost, whyCores, whyMachineShare, whyChildren
    case whyCalm, whyCalmTight, whyCalmDetail, whyTight, whyScope
    case whyAlsoCPU, whySessionCount, whySaveAndRecover
    case whySessionOne, whySessionCountOne
    case whyPagingCPU, whyCulpritUnknown, whyTightUnknownPaging, whyMemoryOK, whyCPUPane, whyOnlyOne, whyNoPaging
    case whyMemoryCPUAlso, whyMemoryCPUAlsoKernel, whyCPUMemoryTight
    case tabsOpen, whyTabsBrowser, detailBrowserGrowthImpact, detailBrowserGrowthAction
    case copyTabs, copyTrend, copyTrendUp, copyTrendDown, copyTrendFlat, copySlowdown, copyProcessesTop
    case copyTrendMinutes
    case whyCategory, whyCategoryCalm, whyDotLabel, whyEyebrow, whyEyebrowName, whyHeadingTry
    case whyHeadingCPUNote, whyStillSlow, whyActivityMonitor
    case whyButtonCommand, whyButtonParts, whyButtonSessions, whyButtonJump, whyButtonDetails
    case whyRestartNote, whyTabParts, whyTabsNote, whyListCaption, whyCloseSelected, whyEndSessions, whyRechecking
    case whyMeterMemory, whyMeterPhysical, whyMeterSwap, whyMeterSwapNote, whyMeterPaged, whyMeterCompressed, whyMeterAbout, whyAmountCaption, whyMeterCPU, whyMeterCPUUnknown, whyMeterKernel
    case whyMeterUnattributed, whyMeterThisSession, whyMeterOtherOf
    case whyPanelMemory, whyPanelCPUAlso, whyPanelCaption
    case whyTagRecoverable
    case batchTitle, batchFootprint, batchEstimate, batchRecovery, batchUnsaved, batchUnknown, batchRemoved
    case batchNoneLeft, batchRefreshFailed, batchResult, batchNoResult
    case pressureNormal, pressureWarn, pressureCritical, pressureUnknown
    case used, compressed, swap, sortMemory, sortCPU
    case refreshEvery, systemProcsAgo, systemProcsMissing, openWhoate, quit
    case details, close, normal, systemProcess, systemService
    case considerClosing, possibleLeak, growing, idleFor, possibleRunaway, usedByApps, watch, eachAbout, adviceOne
    case webContent, spreadUnknown, spreadSomeApps, spreadUnknownClause, spreadAndMore, spreadWebKit, spreadGeneric, spreadAdvice
    case memPhysicalLine, memCompressedOf, memSwapLine, memSwapUsed, memHostHelp, memSplit, memSplitHover, memSplitUnknown
    case memShare, memShareAtLeast, memShareUnderOne
    case memSplitNote, memFootprint, memSectionOwners, cpuSectionOwners, cpuKindHelp, memListHeader, memCardSuffix, memProcessCaption, memPanelCaption
    case memOverviewPhysical, memOverviewCompressed, memOverviewWired, memWiredOf, memSwapGrows
    case memSplitPartial, memSplitNoneRead, memPartOfUsed, memOtherUsed, memFootprintAfter, memFootprintInline
    case spreadVerbOne, spreadVerbEach, spreadNoneRecognised
    case spreadAdviceGeneric, spreadSubtitle, spreadSubtitleOne, spreadUsers, spreadCount, processGroupLine
    case adviceCount, processCount, paneClosed, ports, copies
    case engineFailed, engineRetrying, loading, noOwners
    case confirmTitle, estimateUnknown, estimateBasis, processNumber
    case confirmButton, cancel, protectedHint, terminating
    case resultTitle, terminated, stillAlive, refused, missing, unknownStatus
    case observedChange, notMeasured, observedBasis
    case stillAliveQuestion, forceButton, done, killFailed, closeStale, forcing, refreshFailed
    case reasonProtectedPid, reasonNotInSnapshot, reasonProtectedOrUnknown, reasonProcessMissing
    case reasonIdentityChanged, reasonPlatformBinary, reasonPlatformProbeFailed, reasonNoConfirmedPlan
    case mainWindowTitle, mainWindowPending, showMain
    case cpuHeadline, cpuMissing, cpuLoad, cpuIdle, cpuModerate, cpuBusy
    case cpuAttributed, cpuUnattributed
    case cpuReasonFirst, cpuReasonReset, cpuReasonRead, cpuReasonNoTicks, cpuReasonAbsent
    case notEnoughSamples, adviceCause, adviceAdvice, adviceSource
    case kindApp, kindOrphan, kindService, kindSystem, ownedBy, sessionsOf
    case categoryAll, categoryAgents, categoryApps, categoryOrphans, categorySystem, filterNeedsAction, filterGrowing
    case sectionOwners, sectionFilters, ownersCount, sortedBy, last30Minutes, unknownMem, unknownCPU, menuTight, menuCritical
    case kindPane, overview, memoryUsed, wired, kernelZones, gpuMemory, diagnostics, notFresh
    case session, sessionName, autoNamed, conversation, status, location, project, confidence
    case relation, curve30, curveCPU30, parts, advice, processesInSession, jumpToPane, copyInfo, copied
    case notInTmux, closeProcesses, systemDoNotClose, swarmOwners, noSelection
    case noSession, idle, unavailable, gpuMissing, noTerminalApp, noTmuxClient, jumpFailed
    case systemCard, restartNotRun, facts, linuxNote
    case confirmSummary, confirmSummaryUnknown
    case paneSessions, paneSessionsLine, andMore, codexSession, byFolder, other
    case paneOwn, paneExpand, paneCollapse
    case relationHow, relationGuess, relationRest, relationStarter, relationMarked, relationPane, relationPaneOnly, relationWindow
    case relationPaneClosed, relationApp, relationSession, relationMCP, relationExited, copyEvidence
    case howOwnApp, howOpenedFromPane, howSession, howCodex, howPane, howLauncher, howNoSession, howPaneClosed, howOrphan
    case howResponsible, howOtherUser, howService, howLaunchdJob, howDefault
    case gitMonitor, gitMonitorOf, gitMonitorCopies, gitMonitorNoRepo, howGitMonitor, howGitMonitorNoRepo, gitMonitorAdvice
    case copyHeader, copyOwner, copySession, copyKind, copyKindAgent, copyMemory, copyUnknown, copyCwd
    case copyTmux, copyWindow, copyReason, copySuggestion, copyProcesses, copyMore, copyNoArgv
    case lastActive
    case memAllHelp, launchTerminal, launchPaneClosed, launchDetached, launchInApp, howLaunchedFrom
    // Phase 11: settings window, notifications, first launch.
    case settingsMenu, settingsTitle, tabGeneral, tabMenuBar, tabNotifications, tabCLI, tabAbout, openAtLogin
    case loginOn, loginOff, loginNeedsApproval, loginFailed, loginMoveNote, loginTranslocated, loginOnlyApp, openSystemSettings
    case appearance, followSystem, appearanceLight, appearanceDark, interfaceLanguage, languageZh, languageEn, menuBarShows
    case displayIconAndNumber, displayIconOnly, backgroundRefresh, profileStandard, profilePowerSaving, profileNote, notifyEnabled, notifyPressureToggle
    case notifyGrowingToggle, notifyDenied, notifyNote, notifyTightTitle, notifyCriticalTitle, notifyPressureBody, notifyGrowingTitle, notifyGrowingBody
    case cliInstalled, cliPathLabel, cliSourceLabel, cliVersionLabel, cliSourceApp, cliSourceBrew, cliSourceOther, cliBroken
    case cliReinstall, cliNotInstalled, cliInstall, cliNoBundled, cliConflict, cliManual, cliManualPath, cliInstalledAt
    case cliBrewNote, cliNoShell, cliAgentUsage, cliCopyForAI, cliCopyCommand, aboutVersion, aboutDevBuild, aboutLicense
    case aboutRepository, aboutReportIssue, versionFeedback, aboutUpdateFormula, aboutUpdateCask, aboutSupport, firstLaunchHint, firstLaunchBanner, gotIt
}

public enum L10n {
    static let table: [L10nKey: (zh: String, en: String)] = [
        .detailWhat: ("它是什么", "What it is"),
        .detailImpact: ("现在的影响", "Impact now"),
        .detailAction: ("怎么做", "What to do"),
        .detailCost: ("代价", "Cost"),
        .detailEvidence: ("依据（原始判语）", "Evidence (original verdict)"),
        .detailHigh: ("占用偏高。", "Footprint is high."),
        .detailHighCores: ("占用偏高，正在使用 %@ 核。", "Footprint is high, and it is using %@ cores."),
        .detailBelow: ("未达到这个服务的提醒条件。条件包括占用，多数服务还包括运行时长，所以占用高也可能不提醒。", "This service has not reached its own alert level. Alerts look at footprint and, for most services, how long it has run, so a large footprint may not reach them."),
        .detailBelowCores: ("未达到这个服务的提醒条件，正在使用 %@ 核。条件包括占用，多数服务还包括运行时长，所以占用高也可能不提醒。", "This service has not reached its own alert level. It is using %@ cores. Alerts look at footprint and, for most services, how long it has run, so a large footprint may not reach them."),
        .detailCores: ("正在使用 %@ 核。", "It is using %@ cores now."),
        .detailLaterPrefix: ("达到提醒条件，或需要释放内存时，可以：", "When it reaches the alert level, or you need to free memory:"),
        .detailUnread: ("部分进程读不到占用，无法判断是否达到提醒条件。", "Some processes' footprint is unreadable, so whoate cannot tell whether it is at the alert level."),
        .detailUnreadPrefix: ("无法判断是否需要处理。需要释放内存，或你认为它有问题时，可以：", "whoate cannot tell if this needs action. If you need to free memory or think it has a problem:"),
        .detailFseventsdWhat: ("macOS 记录文件变动的服务，很多工具用它监听文件。", "The macOS service that records file changes. Many tools use it to watch files."),
        .detailFseventsdImpact: ("可能是内存累积，也可能是文件变动过多。", "It may be accumulating memory, or there may be too many file changes."),
        .detailFseventsdAction: ("重启后系统会自动启动它。在终端运行这条命令，whoate 不会替你执行：", "Restart it and the system starts it again. Paste this into a terminal; whoate will not run it:"),
        .detailFseventsdCost: ("需要管理员密码；部分工具的文件监听要重开；系统可能拒绝。", "Needs an admin password; some tools' file watchers may need reopening; the system may refuse."),
        .detailMdsWhat: ("Spotlight 的主服务，负责搜索和文件索引。", "The main Spotlight service, behind search and file indexing."),
        .detailMdsImpact: ("可能正在建索引，不一定是泄漏。", "It may be indexing, which is not proof of a leak."),
        .detailMdsAction: ("先在终端运行 mdutil -s / 查看索引状态，正在建索引就等它完成。仍要重启时，在终端运行这条命令，whoate 不会替你执行：", "First run mdutil -s / in a terminal to check indexing, and wait if it is running. If you still want to restart it, paste this into a terminal; whoate will not run it:"),
        .detailMdsCost: ("需要管理员密码；重启后会重建索引，磁盘和 CPU 会忙一段时间；系统可能拒绝。", "Needs an admin password; it reindexes afterwards, so disk and CPU stay busy for a while; the system may refuse."),
        .detailMdsStoresWhat: ("Spotlight 存放索引的进程，由索引服务管理。", "The Spotlight process that stores the index, managed by the indexing service."),
        .detailMdsStoresImpact: ("可能正在建索引，不一定是泄漏。", "It may be indexing, which is not proof of a leak."),
        .detailMdsStoresAction: ("先在终端运行 mdutil -s / 查看索引状态。需要重启时重启 Spotlight 主服务，不要单独结束这个进程。在终端运行这条命令，whoate 不会替你执行：", "First run mdutil -s / in a terminal to check indexing. Any restart targets the main Spotlight service, not this process alone. Paste this into a terminal; whoate will not run it:"),
        .detailMdsStoresCost: ("需要管理员密码；重启后会重建索引；系统可能拒绝。", "Needs an admin password; it reindexes afterwards; the system may refuse."),
        .detailMdworkerWhat: ("Spotlight 建索引时启动的工作进程，通常完成后退出。", "A worker Spotlight starts for indexing. It usually quits when done."),
        .detailMdworkerImpact: ("可能是索引任务还没结束。", "An indexing task has probably not finished yet."),
        .detailMdworkerAction: ("等索引完成，可在终端运行 mdutil -s / 查看状态。不需要手动重启。", "Wait for indexing to finish; mdutil -s / in a terminal shows the status. Do not restart it by hand."),
        .detailMdworkerCost: ("等待期间它继续占用内存；中断后可能重复索引。", "It keeps its memory while you wait; interrupting it may repeat indexing."),
        .detailMdworkerSharedWhat: ("Spotlight 共用的工作进程，按索引需要启动。", "A shared Spotlight worker, started when indexing needs it."),
        .detailMdworkerSharedImpact: ("可能正在建索引。", "It may be indexing."),
        .detailMdworkerSharedAction: ("等索引完成，可在终端运行 mdutil -s / 查看状态。不需要手动重启。", "Wait for indexing to finish; mdutil -s / in a terminal shows the status. Do not restart it by hand."),
        .detailMdworkerSharedCost: ("等待期间它继续占用内存；中断后可能重复索引。", "It keeps its memory while you wait; interrupting it may repeat indexing."),
        .detailWindowServerWhat: ("macOS 负责把窗口绘制到屏幕的服务。", "The macOS service that draws windows on screen."),
        .detailWindowServerImpact: ("窗口和外接显示器多时占用会升高，不一定是泄漏。", "It grows with more windows and external displays, which is not proof of a leak."),
        .detailWindowServerAction: ("关闭部分窗口或外接显示器；仍然很高时注销后重新登录。whoate 不提供重启命令。", "Close some windows or disconnect a display. If it stays high, sign out and back in. whoate offers no restart command."),
        .detailWindowServerCost: ("注销会结束当前图形会话，先保存工作。", "Signing out ends your graphical session, so save your work first."),
        .detailKernelTaskWhat: ("macOS 内核，不能像普通进程一样关闭。", "The macOS kernel, not an ordinary process you can close."),
        .detailKernelTaskImpact: ("数字大不代表泄漏；CPU 高时可能在处理内存压力。", "A large number is not proof of a leak; when its CPU is high it may be handling memory pressure."),
        .detailKernelTaskAction: ("不需要处理。内核内存用量可在系统概览的内核内存区查看；内存压力下降后通常会回落。", "No action needed. The kernel zones in the overview show kernel memory use; it usually falls when memory pressure eases."),
        .detailKernelTaskCost: ("不处理没有代价；不要尝试结束它。", "Leaving it costs nothing; do not try to end it."),
        .detailOrphanDevServerWhat: ("启动它的终端或工具已退出，这个开发服务器还占着端口。", "What started it is gone, but this development server is still holding its port."),
        .detailOrphanDevServerImpact: ("当前没有连接，仍占用内存和端口。", "It has no connections now, yet still holds memory and the port."),
        .detailOrphanDevServerAction: ("确认不用后，用下方的关闭按钮结束。", "If you no longer need it, end it with the close button below."),
        .detailOrphanDevServerCost: ("未保存的状态会丢失；之后需要时重新启动。", "Unsaved state is lost; start it again if you need it later."),
        .detailOrphanHeavyWhat: ("启动它的终端或工具已退出，它还在后台运行。", "What started it is gone, but it is still running in the background."),
        .detailOrphanHeavyImpact: ("占用较大，没有父程序管理。可能还在运行任务。", "Its footprint is large and no parent manages it. It may still be running a task."),
        .detailOrphanHeavyAction: ("在下方的进程关系确认它是什么；不用了就用下方的关闭按钮结束。", "Check what it is in the process relation below. If you no longer need it, end it with the close button below."),
        .detailOrphanHeavyCost: ("如果任务还在运行，结果会丢失；之后需要时重新启动。", "If a task is still running, its results are lost; start it again if needed."),
        .detailSwarmBurstWhat: ("同一程序在短时间内启动了大量副本，可能异常。", "One program started many copies in a short time, which may be abnormal."),
        .detailSwarmBurstImpact: ("这些副本合计占用内存和 CPU，数量可能继续增加。", "Together the copies hold memory and CPU, and there may be more to come."),
        .detailSwarmBurstAction: ("在下方查看副本属于哪个程序，先处理那个程序。只结束副本的话，它们可能再次启动。", "See below who the copies belong to and deal with that program first. If you only end the copies, they may start again."),
        .detailSwarmBurstCost: ("处理那个程序可能中断它的任务，先保存。", "Dealing with that program may interrupt its tasks, so save first."),
        .detailSwarmSpreadWhat: ("同一种程序由多个应用分别启动，比如应用显示网页时开的网页内容进程。", "The same kind of program started separately by several apps, such as the web content processes apps open to show pages."),
        .detailSwarmSpreadImpact: ("不是单个程序的问题，不需要单独处理这一组。", "This is not a problem with one program, and the group needs no action of its own."),
        .detailSwarmSpreadAction: ("不需要单独关闭。", "There is no need to close them separately."),
        .detailSwarmSpreadCost: ("退出应用前先保存工作，它启动的这些进程会一起退出。", "Save your work before quitting an app; its processes quit with it."),
        .detailLeakSuspectWhat: ("占用持续上升的程序。最近 30 分钟只升不降，可能是内存泄漏，尚未确认。", "A program whose footprint keeps rising. It has only gone up for 30 minutes, which looks like a leak but is not proven."),
        .detailLeakSuspectImpact: ("继续上升会占用其他程序的内存，机器会变慢。", "If it keeps rising it takes memory from other programs and slows the machine."),
        .detailLeakSuspectAction: ("先确认它在做什么。不用了就关闭；还要用就保存后重开。", "First check what it is doing. Close it if you no longer need it; otherwise save and reopen it."),
        .detailLeakSuspectCost: ("关闭或重开会丢失未保存的内容。", "Closing or reopening loses anything unsaved."),
        .detailFastGrowthWhat: ("占用快速上升的程序。最近 10 分钟上升很快，现在还在上升。", "A program whose footprint is rising fast. It grew quickly over 10 minutes and is still growing."),
        .detailFastGrowthImpact: ("可能在处理大任务，完成后会停止；如果一直上升，会占用其他程序的内存。", "It may be running a large task and stop when done; if it keeps rising it takes memory from other programs."),
        .detailFastGrowthAction: ("先看下方的曲线。任务结束后还在上升，或者电脑已经变卡，就保存后关闭或重开。", "Watch the curve below first. If it keeps rising after the task ends, or the machine is already slow, save and close or reopen it."),
        .detailFastGrowthCost: ("关闭或重开会丢失未保存的内容；不处理的话可能继续上升。", "Closing or reopening loses anything unsaved; if you leave it, it may keep growing."),
        .detailIdleAgentWhat: ("很久没有活动的 AI & Agent 会话。", "An AI & Agent session with no activity for a long time."),
        .detailIdleAgentImpact: ("看起来没有在运行任务，仍占用内存。", "It does not appear to be running a task, yet still holds memory."),
        .detailIdleAgentAction: ("确认不用后，用下方的关闭按钮结束。", "If you no longer need it, end it with the close button below."),
        .detailIdleAgentCost: ("未保存的工作会丢失。", "Unsaved work is lost."),
        .whyTagRecoverable: ("可恢复", "Resumable"),
        .whyCategory: ("系统卡顿 Tips", "Slowdown tips"),
        .whyCategoryCalm: ("系统正常", "System normal"),
        .whyDotLabel: ("有问题", "Needs attention"),
        .whyEyebrowName: ("卡顿排查", "Slowdown check"),
        .whyEyebrow: ("%@ · %@ 判断，每 %@ 秒更新", "%@: checked at %@, updates every %@ s"),
        .whyHeadingTry: ("可尝试如下操作", "You can try these"),
        .whyHeadingCPUNote: ("按 CPU 占用排序", "Sorted by CPU use"),
        .whyActivityMonitor: ("活动监视器", "Activity Monitor"),
        .whyStillSlow: ("卡顿？", "Still slow?"),
        .whyButtonCommand: ("命令", "Command"),
        .whyButtonParts: ("明细", "Details"),
        .whyButtonSessions: ("明细", "Details"),
        .whyButtonJump: ("跳到窗格", "Jump to pane"),
        .whyButtonDetails: ("详情", "Details"),
        .whyRestartNote: ("在终端运行这条命令，本软件为了安全不会自动执行任何关停指令", "Run this command in a terminal. For safety, this app never runs stop commands by itself"),
        .whyTabParts: ("%@ · %@ 个标签进程", "%@ tab processes: %@"),
        .whyTabsNote: ("暂时无法对应进程和标签页，可以在浏览器任务管理器自行查看（Shift + Esc）", "Processes cannot be matched to tabs yet; check the browser task manager yourself (Shift + Esc)"),
        .whyListCaption: ("指标逻辑：物理内存 + 压缩 + SWAP", "Measured as physical memory + compressed + swap"),
        .whyCloseSelected: ("关闭选中的会话…", "Close selected sessions…"),
        .whyEndSessions: ("结束 %@ 个会话", "End sessions: %@"),
        .whyRechecking: ("正在重新检查…", "Checking again…"),
        .whyMeterMemory: ("物理内存 %@ / %@ · %@", "Physical memory %@ / %@ · %@"),
        .whyMeterPhysical: ("物理内存 %@", "Physical memory: %@"),
        .whyMeterSwap: ("本地 SWAP %@ / %@ · %@", "Local swap %@ / %@ · %@"),
        .whyMeterSwapNote: ("SWAP 文件会按需扩大，占比高不代表已满", "The swap file grows as needed, so a high share does not mean it is full"),
        .whyMeterPaged: ("压缩和 SWAP · 按程序，共 %@（压缩前）", "Compressed and swap by program: %@ in total (before compression)"),
        .whyMeterCompressed: ("压缩", "Compressed"),
        .whyMeterAbout: ("约 %@", "~%@"),
        .whyAmountCaption: ("最多减少", "Up to"),
        .whyMeterCPU: ("CPU：共 %@ 核，使用 %@ 核", "CPU: %@ cores, %@ in use"),
        .whyMeterCPUUnknown: ("CPU：使用率 %@，读不到核数", "CPU: %@ in use; core count unavailable"),
        .whyMeterKernel: ("其中系统内核 %@ 核", "%@ cores in the system kernel"),
        .whyMeterUnattributed: ("未归属", "Unattributed"),
        .whyMeterThisSession: ("这个会话", "This session"),
        .whyMeterOtherOf: ("其他 %@", "Other %@"),
        .whyPanelMemory: ("程序共需 %@（占用），物理内存 %@", "Programs need %@ (footprint); physical memory is %@"),
        .whyPanelCPUAlso: ("CPU 已满（%@ / %@ 核）", "CPU is full (%@ of %@ cores)"),
        .whyPanelCaption: ("%@，占用最多减少 %@", "%@; footprint falls by up to %@"),
        .batchTitle: ("关闭选中的 %@ 个空闲会话？", "Close selected idle sessions (%@)?"),
        .batchFootprint: ("最多减少占用 %@", "Reduce footprint by up to %@"),
        .batchEstimate: ("预计腾出约 %@ 物理内存（按常驻内存估算，含共享页，不保证）", "Estimated physical memory freed: about %@ (resident-memory estimate, includes shared pages, not guaranteed)"),
        .batchRecovery: ("对话记录保留，之后可恢复", "Conversation history remains and can be resumed later"),
        .batchUnsaved: ("会结束这些会话的全部进程；未保存的工作会丢失。", "All processes in these sessions will end; unsaved work will be lost."),
        .batchUnknown: ("另有 %@ 个会话无法判断是否空闲，未计入", "Other sessions with unknown activity: %@ (not included)"),
        .batchRemoved: ("已移除 %@ 个不再符合条件的会话", "Removed sessions no longer eligible: %@"),
        .batchNoneLeft: ("选中的会话都不再符合条件，未关闭任何进程。", "None of the selected sessions still qualify. No processes were closed."),
        .batchRefreshFailed: ("无法重新检查会话状态，未关闭任何进程：%@", "Could not recheck session activity. No processes were closed: %@"),
        .batchResult: ("成功 %@ 个，失败 %@ 个", "Sessions succeeded: %@; failed: %@"),
        .batchNoResult: ("没有返回此进程的结果，状态未知", "No result returned for this process; status unknown"),
        .whyJudging: ("正在判断…", "Still checking…"),
        .whyJudgingDetail: ("正在积累足够的系统采样数据", "Collecting enough system samples"),
        .whyMemory: ("内存不够（含物理内存和磁盘 SWAP 区）", "Not enough memory (physical memory and disk swap)"),
        .whyMemoryDetail: ("程序共需 %@，物理内存 %@。已换到 SWAP %@，已压缩 %@", "Programs need %@ in total; physical memory is %@. %@ is in swap and %@ is compressed"),
        .whyPaging: ("磁盘换页约 %@/秒", "Disk paging: about %@ per second"),
        .whyPagingCPU: ("CPU 高可能与此有关", "High CPU may be related"),
        .whyPagingMissing: ("读不到换页速率，按内存压力判断", "Paging rate unavailable; based on memory pressure"),
        .whyRestart: ("重启 %@", "Restart %@"),
        .whyRestartCost: ("操作时系统可能会拒绝操作，操作后部分工具的文件监听要重开", "The system may refuse; afterwards some tools' file watchers need restarting"),
        .whySpotlightRestartCost: ("操作时系统可能拒绝，操作后由于要重建索引，会造成潜在的性能问题", "The system may refuse; afterwards it rebuilds the index, which may slow things down"),
        .whyTabs: ("关闭不用的浏览器标签页", "Close browser tabs you no longer need"),
        .whyTabsCost: ("未保存的网页内容会丢失", "Unsaved webpage content will be lost"),
        .whyAlsoCPU: ("还可释放 %@ 核 CPU", "May also free %@ cores"),
        .whySessionCount: ("共 %@ 个", "%@ sessions in total"),
        .whySessionCountOne: ("共 1 个", "1 session in total"),
        .whySaveAndRecover: ("记录会话 session 方便后续 resume", "Note the session so you can resume it later"),
        .whySessions: ("关闭 %@ 个空闲超过 2 小时的 agent 会话", "Close %@ agent sessions idle for at least 2 hours"),
        .whySessionOne: ("关闭 1 个空闲超过 2 小时的 agent 会话", "Close 1 agent session idle for at least 2 hours"),
        .whySaveWork: ("为了安全性请先保存", "Save your work first to be safe"),
        .whyCloseOwner: ("关闭 %@", "Close %@"),
        .whyCloseCost: ("可能会丢失未保存的内容", "Unsaved content may be lost"),
        .whyRemaining: ("全部做完，占用最多减少 %@，剩 %@，仍超出物理内存 %@", "After all of these, footprint falls by up to %@ to %@, still %@ above physical memory"),
        .whyEnough: ("全部做完，占用最多减少 %@，剩 %@，不超过物理内存（实际减少量通常更少）", "After all of these, footprint falls by up to %@ to %@, within physical memory (actual savings are usually lower)"),
        .whyIncompleteTail: ("可读占用 %@，建议涉及 %@（部分进程读不到，无法算出剩余占用）", "Readable footprint %@; suggestions cover %@ (some readings are missing, so the remaining footprint is unknown)"),
        .whyNoAction: ("很抱歉，暂时无法给出建议", "Sorry, there is no suggestion right now"),
        .whySessionTotal: ("当前 %@ 个 agent 会话共占用 %@，可以尝试关掉非活跃会话", "%@ agent sessions use %@ in total; try closing inactive ones"),
        .whyKernel: ("kernel_task（%@ 核）是系统进程无法直接做出处理，但这通常意味着内存压力过大，应该优先优化内存使用", "kernel_task (%@ cores) is a system process and cannot be handled directly, but it usually means memory pressure is too high; reduce memory use first"),
        .whyCPU: ("CPU 已满", "CPU is full"),
        .whyCPUOwner: ("CPU 已满，主要来自 %@", "CPU is full, mainly from %@"),
        .whyCPUKernel: ("CPU 已满，主要在系统内核", "CPU is full, mainly in the system kernel"),
        .whyNoCulprit: ("无明显 CPU 占用异常程序", "No program stands out in CPU use"),
        .whyCPUDetail: ("共 %@ 核，使用 %@ 核", "%@ cores, %@ in use"),
        .whyCPUUnknownCores: ("整机 CPU 使用率 %@（抱歉，无法读取核数）", "CPU is %@ in use (sorry, the core count is unavailable)"),
        .whyCulpritUnknown: ("很遗憾，暂时无法读取核心数，无法给出有效建议", "Sorry, the core count is unavailable, so there is no useful suggestion"),
        .whyTightUnknownPaging: ("内存偏紧", "Memory is tight"),
        .whyMemoryOK: ("内存无压力", "No memory pressure"),
        .tabsOpen: ("开着 %@ 个标签", "%@ tabs open"),
        .copyTabs: ("开着的标签", "Open tabs"),
        .copyTrend: ("最近 30 分钟", "Last 30 minutes"),
        .copyTrendMinutes: ("最近 %@ 分钟", "Last %@ minutes"),
        .copyTrendUp: ("从 %@ 涨到 %@", "rose from %@ to %@"),
        .copyTrendDown: ("从 %@ 降到 %@", "fell from %@ to %@"),
        .copyTrendFlat: ("基本持平，约 %@", "about flat, around %@"),
        .copySlowdown: ("卡顿 Tips", "Slowdown tips"),
        .copyProcessesTop: ("进程（%@ 个），按内存前 %@ 个", "Processes (%@), the top %@ by memory"),
        .whyTabsBrowser: ("%@ %@ 个标签", "%@ %@ tabs"),
        .detailBrowserGrowthImpact: ("浏览器开着 %@ 个标签。标签多时，新开和在后台刷新的标签会让占用一直上升，挤占其他程序的内存。", "The browser has %@ tabs open. With many tabs, new ones and those refreshing in the background keep its footprint rising and take memory from other programs."),
        .detailBrowserGrowthAction: ("把暂时不看的标签存成书签或关掉；浏览器的省内存模式能让后台标签休眠。", "Bookmark or close the tabs you are not reading; the browser's Memory Saver lets background tabs sleep."),
        .whyMemoryCPUAlso: ("CPU 也满了：使用 %@ / %@ 核", "CPU is full too: %@ of %@ cores in use"),
        .whyMemoryCPUAlsoKernel: ("CPU 也满了：使用 %@ / %@ 核，其中内核 %@ 核，多半在压缩内存和换页，先腾内存", "CPU is full too: %@ of %@ cores in use, %@ cores in the kernel, most likely compressing memory and paging; free memory first"),
        .whyCPUMemoryTight: ("内存也偏紧（swap 已用 %@），下面也列了能腾内存的做法", "Memory is tight too (%@ of swap in use); ways to free memory are listed below as well"),
        .whyCPUPane: ("可查看 %@ 在运行什么", "Check what %@ is running"),
        .whyOnlyOne: ("仅一条建议", "Only one suggestion"),
        .whyNoPaging: ("，没有明显的换页", ", with no noticeable paging"),
        .whyInspectOwner: ("查看 %@ 在运行什么", "See what %@ is running"),
        .whyCPUCost: ("测试或构建停掉后要重跑", "Stopping a test or build means running it again"),
        .whyCores: ("%@ 核", "%@ cores"),
        .whyMachineShare: ("占整机 %@", "%@ of the whole machine"),
        .whyChildren: ("其中 %@ 核来自子进程，已计入上面的指标", "%@ cores come from child processes, already included above"),
        .whyCalm: ("CPU 和内存正常", "CPU and memory are normal"),
        .whyCalmTight: ("CPU 正常，内存偏紧", "CPU is normal, memory is tight"),
        .whyCalmDetail: ("CPU 使用率 %@，内存压力正常", "CPU is %@ in use and memory pressure is normal"),
        .whyTight: ("内存偏紧，但没有明显换页", "Memory is tight, with no noticeable paging"),
        .whyScope: ("可能不是 CPU 和内存问题，需检查磁盘、网络等其他资源使用，点击打开“活动监视器”", "It may not be a CPU or memory problem. Check disk, network and other resources: click to open “Activity Monitor”"),
        .pressureNormal: ("内存充足", "Memory OK"),
        .pressureWarn: ("内存偏紧", "Memory tight"),
        .pressureCritical: ("内存紧张", "Memory critical"),
        .pressureUnknown: ("内存状态未知", "Memory state unknown"),
        .used: ("已用", "Used"),
        .compressed: ("压缩", "Compressed"),
        .swap: ("swap", "swap"),
        .sortMemory: ("内存", "Memory"),
        .sortCPU: ("CPU", "CPU"),
        .refreshEvery: ("每 %@ 秒刷新", "Refreshes every %@ s"),
        .systemProcsAgo: ("系统进程 %@ 秒前", "system processes %@ s ago"),
        .systemProcsMissing: ("系统进程暂缺", "system processes unavailable"),
        // R1 (owner 2026-10-21): one word for the main window in both states.
        .openWhoate: ("完整面板", "Full Panel"),
        .quit: ("退出", "Quit"),
        .details: ("详情", "Details"),
        .close: ("关闭", "Close"),
        .normal: ("正常", "Normal"),
        .systemProcess: ("系统进程", "System process"),
        .systemService: ("系统服务", "System service"),
        .considerClosing: ("建议关闭", "Consider closing"),
        .possibleLeak: ("疑似泄漏", "Possible leak"),
        .growing: ("还在涨", "Still growing"),
        .idleFor: ("空闲 %@", "Idle %@"),
        .possibleRunaway: ("疑似失控", "Possible runaway"),
        .usedByApps: ("多个应用在用", "Used by several apps"),
        .webContent: ("网页内容进程（WebKit）", "Web content processes (WebKit)"),
        .spreadUnknown: ("没认出是哪个应用", "App not recognised"),
        .spreadSomeApps: ("多个应用", "Several apps"),
        .memPhysicalLine: ("物理内存 %@ / %@ · %@", "Physical memory %@ / %@ · %@"),
        .memCompressedOf: ("其中压缩 %@", "incl. compressed %@"),
        .memSwapLine: ("swap %@ / %@ · %@", "swap %@ / %@ · %@"),
        .memSwapUsed: ("swap 已用 %@", "swap used %@"),
        .memHostHelp: ("物理内存：已用 / 总量。压缩：压缩器占用的物理内存，是已用的一部分。swap：硬盘上的交换文件，已用 / 当前文件总量，macOS 会按需扩大。左栏和列表都是各归属的占用（占用 = 物理内存 + 压缩/swap），所以相加可以超过物理内存总量。",
                       "Physical memory: used / total. Compressed: physical memory the compressor holds, part of used. swap: swap files on disk, used / their current total; macOS grows them on demand. The sidebar and the list show each owner's footprint (footprint = physical + compressed/swap), so they can add up to more than physical memory."),
        .memSplit: ("（物理内存约 %@ + 压缩/swap 约 %@）", " (~%@ physical + ~%@ compressed/swap)"),
        .memSplitHover: ("物理内存约 %@ + 压缩/swap 约 %@", "~%@ physical + ~%@ compressed/swap"),
        .memShare: ("相当于物理内存的 %@", "%@ of physical memory"),
        .memShareAtLeast: ("至少相当于物理内存的 %@", "at least %@ of physical memory"),
        .memShareUnderOne: ("不到物理内存的 1%", "under 1% of physical memory"),
        .memSplitUnknown: ("合计（占用）%@ · 物理内存部分读不到", "Total (footprint) %@ · physical part not readable"),
        .memSplitPartial: ("合计（占用）%@ · 有进程读不到，拆不出物理内存和压缩/swap",
                           "Total (footprint) %@ · some processes unreadable, no physical / compressed split"),
        .memSplitNoneRead: ("合计（占用）读不到", "Total (footprint) not readable"),
        .memPartOfUsed: ("%@（是已用的一部分）", "%@ (part of used)"),
        .memOtherUsed: ("其他已用", "Other used"),
        .memFootprintAfter: ("（占用）", " (footprint)"),
        .memFootprintInline: ("占用", "footprint"),
        .memSplitNote: ("占用就是活动监视器「内存」那一列；压缩/swap 按压缩前的大小算，物理内存部分是估算。", "Footprint is Activity Monitor's Memory column; compressed/swap counts at uncompressed size, the physical part is an estimate."),
        .memFootprint: ("占用", "Footprint"),
        .memOverviewPhysical: ("物理内存", "Physical memory"),
        .memOverviewCompressed: ("其中压缩", "incl. compressed"),
        .memOverviewWired: ("其中联动", "incl. wired"),
        .memWiredOf: ("其中联动 %@", "incl. wired %@"),
        .memSwapGrows: ("（macOS 会按需扩大 swap）", " (macOS grows swap on demand)"),
        .memSectionOwners: ("归属 · 占用", "Owners · footprint"),
        .cpuSectionOwners: ("归属 · CPU", "Owners · CPU"),
        .cpuKindHelp: ("各行 CPU 相加，按单核算：100% 是占满一个核，所以可以超过 100%。右上角的整机 CPU 按全部核算。",
                       "The rows' CPU added up, per core: 100% is one full core, so it can exceed 100%. Whole-machine CPU at the top right is over all cores."),
        .memAllHelp: ("占用 = 物理内存 + 压缩/swap，所以各归属相加可以超过物理内存总量。",
                      "Footprint = physical + compressed/swap, so the owners together can exceed physical memory."),
        .memListHeader: ("%@ 个归属 · 按占用排序", "%@ owners · by footprint"),
        .memCardSuffix: (" · 占用", " · footprint"),
        .memProcessCaption: ("数字是各进程的占用（占用 = 物理内存 + 压缩/swap）", "Each process's footprint (footprint = physical + compressed/swap)"),
        .memPanelCaption: ("占用 = 物理内存 + 压缩/swap", "Footprint = physical + compressed/swap"),
        .spreadVerbOne: ("用", "uses"),
        .spreadVerbEach: ("各自用", "each use"),
        .spreadNoneRecognised: ("（都没认出是哪个应用）", " (none of them recognised)"),
        .spreadUnknownClause: ("（另有 %@ 个进程没认出是哪个应用）", " (%@ more processes from apps not recognised)"),
        .spreadAndMore: (" 等 %@ 个应用", " and others (%@ apps)"),
        .spreadWebKit: ("%@%@ macOS 的网页组件显示内容%@，每个页面或窗口一个进程，一共 %@ 个，占用 %@。这是正常现象。",
                        "%@ %@ macOS's web component to show content%@, one process per page or window: %@ in all, footprint %@. This is normal."),
        .spreadGeneric: ("%@%@ %@%@，一共 %@ 个进程，占用 %@。这是正常现象，不是失控。",
                         "%@ %@ %@%@: %@ processes in all, footprint %@. This is normal, not a runaway."),
        .spreadAdvice: ("想省内存，就关掉占得最多又暂时不用的那个应用，比如 %@（占用 %@）。",
                        "To save memory, quit the app that uses the most and that you don't need now, for example %@ (footprint %@)."),
        .spreadAdviceGeneric: ("想省内存，就关掉暂时不用的应用，它开的这些进程会跟着退出。",
                               "To save memory, quit apps you don't need now; their processes quit with them."),
        .spreadSubtitle: ("%@ 个进程：%@", "%@ processes: %@"),
        .spreadSubtitleOne: ("%@ 个进程 · %@", "%@ processes · %@"),
        .spreadUsers: ("谁在用", "Who uses them"),
        .spreadCount: ("%@ 个", "%@"),
        .processGroupLine: ("进程群 · %@ 个进程", "Process group · %@ processes"),
        .watch: ("留意", "Watch"),
        .eachAbout: ("单个约 %@", "~%@ each"),
        .adviceOne: ("有 1 条建议", "1 suggestion"),
        .adviceCount: ("有 %@ 条建议", "%@ suggestions"),
        .processCount: ("%@ 个进程", "%@ processes"),
        .paneClosed: ("启动它的 pane 已关闭", "launching pane closed"),
        .ports: ("端口 %@", "port %@"),
        .copies: ("%@ 份", "%@ copies"),
        .engineFailed: ("whoate 引擎启动失败", "whoate engine failed to start"),
        .engineRetrying: ("下个刷新周期重试", "Retrying next refresh"),
        .loading: ("正在采样…", "Sampling…"),
        .noOwners: ("没有可显示的归属", "Nothing to show"),
        .confirmTitle: ("关闭「%@」？", "Close “%@”?"),
        .estimateUnknown: ("无法预估（%@ 个进程测不到）", "Cannot estimate (%@ unmeasured)"),
        .estimateBasis: ("按常驻内存估算，含共享部分，实际腾出的可能更少。", "Estimated from resident memory, shared pages included; the real amount freed may be less."),
        .processNumber: ("进程号 %@", "PID %@"),
        .confirmButton: ("结束进程", "Quit processes"),
        .cancel: ("取消", "Cancel"),
        .protectedHint: ("系统进程，勿关", "System process; do not terminate"),
        .terminating: ("已发送结束信号，最多等 5 秒…", "Signal sent; waiting up to 5 s…"),
        .resultTitle: ("关闭结果", "Result"),
        .terminated: ("已结束", "terminated"),
        .stillAlive: ("仍未退出", "still running"),
        .refused: ("已拒绝", "refused"),
        .missing: ("已不存在", "not found"),
        .unknownStatus: ("未知", "unknown"),
        .observedChange: ("整机物理内存已用的变化", "Change in physical memory used"),
        .notMeasured: ("未测到", "not measured"),
        .observedBasis: ("关闭前后整机已用内存之差，其他软件也会影响", "Host used before minus after; other software affects it"),
        .stillAliveQuestion: ("%@ 个进程仍未退出，强制结束？", "%@ processes are still running. Force quit?"),
        .forceButton: ("强制结束", "Force quit"),
        .done: ("完成", "Done"),
        .killFailed: ("关闭失败：%@", "Close failed: %@"),
        .closeStale: ("确认框打开后，这组进程有变化，未关闭任何进程。请重新打开确认框查看最新列表。", "The processes changed after this confirmation opened. No processes were closed. Open it again to see the current list."),
        .forcing: ("已发送强制结束信号，正在确认…", "Force quit sent; checking…"),
        .refreshFailed: ("刷新失败：%@，显示的是上次结果", "refresh failed: %@; showing the last result"),
        .reasonProtectedPid: ("受保护的进程", "protected process"),
        .reasonNotInSnapshot: ("不在本次采样里", "not in the latest sample"),
        .reasonProtectedOrUnknown: ("身份不明或受保护", "unknown or protected identity"),
        .reasonProcessMissing: ("进程已退出", "process already exited"),
        .reasonIdentityChanged: ("pid 已换成别的进程", "pid now belongs to another process"),
        .reasonPlatformBinary: ("macOS 自带程序", "macOS system binary"),
        .reasonPlatformProbeFailed: ("无法确认是否为系统程序", "could not check for a system binary"),
        .reasonNoConfirmedPlan: ("不在已确认的关闭列表里", "not in the confirmed close list"),
        .mainWindowTitle: ("WHO-ATE", "WHO-ATE"),
        .mainWindowPending: ("三栏主窗口在下一期提供，当前列出全部归属。", "The three-column window arrives next; all owners are listed for now."),
        .showMain: ("完整面板", "Full Panel"),
        .cpuHeadline: ("整机 CPU %@", "CPU %@"),
        .cpuMissing: ("整机 CPU 暂缺：%@", "CPU unavailable: %@"),
        .cpuLoad: ("1 分钟负载 %@ / %@ 核", "1-min load %@ / %@ cores"),
        .cpuAttributed: ("已归属 %@ 核", "Attributed %@ cores"),
        .cpuUnattributed: ("未归属 %@ 核", "Unattributed %@ cores"),
        .cpuIdle: ("空闲", "Idle"),
        .cpuModerate: ("偏忙", "Fairly busy"),
        .cpuBusy: ("繁忙", "Busy"),
        .cpuReasonFirst: ("刚开始采样", "first sample"),
        .cpuReasonReset: ("计数器回退", "counter reset"),
        .cpuReasonRead: ("读取失败", "read failed"),
        .cpuReasonNoTicks: ("采样间隔太短", "interval too short"),
        .cpuReasonAbsent: ("引擎未提供", "not reported"),
        .notEnoughSamples: ("采样不足", "Not enough samples"),
        .adviceCause: ("原因：%@", "Cause: %@"),
        .adviceAdvice: ("建议：%@", "Advice: %@"),
        .adviceSource: ("出处：%@", "Source: %@"),
        .kindApp: ("桌面应用", "App"),
        .kindOrphan: ("孤儿进程", "Orphan"),
        .kindService: ("后台服务", "Background service"),
        .kindSystem: ("系统", "System"),
        .ownedBy: ("分属 %@ 个归属：%@", "across %@ owners: %@"),
        .sessionsOf: ("%@ 会话", "%@ sessions"),
        .categoryAll: ("全部", "All"),
        .categoryAgents: ("AI & Agent", "AI & Agent"),
        .categoryApps: ("应用", "Apps"),
        .categoryOrphans: ("孤儿", "Orphans"),
        .categorySystem: ("系统", "System"),
        .filterNeedsAction: ("需要处理", "Needs attention"),
        .filterGrowing: ("在涨", "Growing"),
        .sectionOwners: ("归属", "Owners"),
        .sectionFilters: ("筛选", "Filters"),
        .ownersCount: ("%@ 个归属", "%@ owners"),
        .sortedBy: ("按%@", "by %@"),
        .last30Minutes: ("最近 30 分钟", "Last 30 minutes"),
        .unknownMem: ("%@ 个进程读不到内存", "%@ processes unreadable"),
        .unknownCPU: ("%@ 个进程读不到 CPU", "CPU unreadable for %@ processes"),
        .menuTight: ("偏紧", "tight"),
        .menuCritical: ("紧张", "critical"),
        .kindPane: ("tmux pane", "tmux pane"),
        .overview: ("系统概览", "Overview"),
        .memoryUsed: ("已用", "Used"),
        .wired: ("联动内存", "Wired"),
        .kernelZones: ("内核内存区（前 5）", "Kernel zones (top 5)"),
        .gpuMemory: ("显存", "GPU memory"),
        .diagnostics: ("诊断", "Diagnostics"),
        .notFresh: ("不是最新", "not fresh"),
        .session: ("会话", "Session"),
        .sessionName: ("会话名", "Name"),
        .autoNamed: ("自动命名", "auto-named"),
        .conversation: ("对话", "Conversation"),
        .status: ("状态", "Status"),
        .location: ("位置", "Location"),
        .project: ("项目", "Project"),
        .confidence: ("可信度", "Confidence"),
        .relation: ("进程关系", "Process tree"),
        .curve30: ("占用 · 最近 30 分钟", "Footprint · last 30 minutes"),
        .curveCPU30: ("CPU · 最近 30 分钟", "CPU · last 30 minutes"),
        .parts: ("组成", "Parts"),
        .advice: ("建议", "Suggestions"),
        .processesInSession: ("这个会话下的进程", "Processes in this session"),
        .jumpToPane: ("跳到这个 pane", "Go to pane"),
        .copyInfo: ("复制相关信息", "Copy Details"),
        .copied: ("已复制", "Copied"),
        .notInTmux: ("不在 tmux 里", "Not in tmux"),
        .closeProcesses: ("关闭 %@ 个进程…", "Close %@ processes…"),
        .systemDoNotClose: ("系统进程，勿关", "System process; do not close"),
        .swarmOwners: ("分布", "Distribution"),
        .noSelection: ("在中间列表选一行查看详情", "Select a row to see details"),
        .noSession: ("无会话", "no session"),
        .idle: ("空闲", "Idle"),
        .unavailable: ("暂缺", "Unavailable"),
        .gpuMissing: ("读不到：%@", "Unavailable: %@"),
        .noTerminalApp: ("已切到 pane，未找到终端应用", "Switched the pane; no terminal app found"),
        .noTmuxClient: ("没有连着的 tmux 客户端，先在终端里 attach", "No attached tmux client; attach in a terminal first"),
        .jumpFailed: ("跳转失败：%@", "Jump failed: %@"),
        .systemCard: ("怎么重启（whoate 不会执行）", "How to restart (whoate never runs it)"),
        .restartNotRun: ("没有可用的重启命令", "No restart command"),
        .facts: ("实测数据", "Measured facts"),
        .linuxNote: ("Docker 数字按 Linux 口径统计", "Docker figures use Linux accounting"),
        .confirmSummary: ("会结束 %@ 个进程，预计腾出约 %@ 物理内存。", "Ends %@ processes and frees about %@ of physical memory."),
        .confirmSummaryUnknown: ("会结束 %@ 个进程，腾出多少内存无法预估。", "Ends %@ processes; cannot estimate the memory freed."),
        .paneSessions: ("这个 pane 里的 AI & Agent 会话", "AI & Agent sessions in this pane"),
        .paneSessionsLine: ("会话：%@", "Sessions: %@"),
        .paneOwn: ("pane 自己 %@", "pane alone %@"),
        .paneExpand: ("展开 %@ 个会话", "Show %@ sessions"),
        .paneCollapse: ("收起会话", "Hide sessions"),
        .andMore: ("等 %@ 个", "%@ in all"),
        .codexSession: ("Codex 会话", "Codex session"),
        .byFolder: ("按工作目录分组", "By working folder"),
        .other: ("其他", "Other"),
        // R10 (owner 2026-10-24): plain words only; no variable names, pane ids or bundle ids.
        .relationHow: ("怎么判断的：%@", "How whoate decided: %@"),
        .relationGuess: ("这是推测，可能不准。", "This is a guess and may be wrong."),
        .relationRest: ("其余 %@ 个进程 共 %@", "%@ more processes, %@ in all"),
        .relationStarter: ("启动它的进程", "The process that started it"),
        .relationMarked: ("← 就是它", "← this one"),
        .relationPane: ("tmux 分屏 %@", "tmux split %@"),
        .relationPaneOnly: ("tmux 分屏", "tmux split"),
        .relationWindow: ("（%@ 窗口）", " (%@ window)"),
        .relationPaneClosed: ("tmux 分屏（已关闭）", "tmux split (closed)"),
        .relationApp: ("%@（桌面应用）", "%@ (app)"),
        .relationSession: ("「%@」", "“%@”"),
        .relationMCP: ("外接小工具 %@", "MCP tool %@"),
        .relationExited: ("已退出", "exited"),
        .copyEvidence: ("原始证据", "Raw evidence"),
        .howOwnApp: ("%@ 自己的进程。", "%@'s own processes."),
        .howOpenedFromPane: ("它是在 tmux 分屏里打开的，但由 macOS 启动，不归分屏管。",
                             " It was opened from a tmux split, but macOS launched it, so the split does not own it."),
        .howSession: ("这些进程都是这个 %@ 会话启动的。", "This %@ session started these processes."),
        .howCodex: ("Codex 给这些进程标记了这个会话。", "Codex marked these processes with this session."),
        .howPane: ("这些进程都是在这个分屏里启动的。", "These processes were all started in this split."),
        .howLauncher: ("启动它的进程已经退出，macOS 记录是 %@ 让它运行的。",
                       "The process that started it has exited; macOS records that %@ had it run."),
        .howNoSession: ("这些进程是 %@ 启动的，但没对上具体会话。", "%@ started these processes, but no session matched."),
        .howPaneClosed: ("它原来所在的分屏已经关闭。", " The split it ran in is closed."),
        .howOrphan: ("启动它的程序已经退出，macOS 收养了这些进程。",
                     "The program that started it has exited; macOS adopted these processes."),
        .howResponsible: ("macOS 记录是 %@ 让它运行的。", "macOS records that %@ had it run."),
        .howOtherUser: ("属于系统账户的进程。", "Processes of a system account."),
        .howService: ("macOS 的后台服务，归不到具体软件。", "A macOS background service that belongs to no app."),
        .howLaunchdJob: ("登记在 macOS 里的后台服务，由系统按登记启动，不是没人管的进程。",
                         "A background service registered with macOS and started by it; not a stray process."),
        .gitMonitor: ("git 文件监视", "git fsmonitor"),
        .gitMonitorOf: ("git 文件监视 · %@", "git fsmonitor · %@"),
        .gitMonitorCopies: ("×%@（含工作树）", "×%@ (incl. worktrees)"),
        .gitMonitorNoRepo: ("仓库读不到", "repository unreadable"),
        .gitMonitorAdvice: ("git 自带的后台程序，让 git status 更快。关了也会在下次用 git 时自动重开，一般不用管。",
                            "git's own background helper that makes git status faster. If closed, git starts it again the next time it runs; usually nothing to do."),
        .howGitMonitor: ("这是 git 为 %@ 开的文件监视后台，git 故意让它脱离终端运行。",
                         "git started this file-watching helper for %@ and detached it from the terminal on purpose."),
        .howGitMonitorNoRepo: ("这是 git 开的文件监视后台（仓库读不到），git 故意让它脱离终端运行。",
                               "git started this file-watching helper (repository unreadable) and detached it from the terminal on purpose."),
        .howDefault: ("按进程的父子关系归到这里。", "Grouped here by parent and child processes."),
        .howLaunchedFrom: ("启动位置：%@。", " Started from %@."),
        .launchTerminal: ("终端", "Terminal"),
        .launchPaneClosed: ("tmux（分屏已关闭）", "tmux (split closed)"),
        .launchDetached: ("%@（未连接）", "%@ (not attached)"),
        .launchInApp: ("%@ 桌面版", "%@ desktop app"),
        .copyHeader: ("whoate 归属信息 · %@ · 帮我判断保留还是关闭。不含对话内容。",
                      "whoate owner info · %@ · Help me decide whether to keep or close it. No conversation content."),
        .copyOwner: ("软件/会话", "Software/session"),
        .copySession: ("%@ 会话「%@」", "%@ session “%@”"),
        .copyKind: ("种类", "Kind"),
        .copyKindAgent: ("AI & Agent 会话（%@）", "AI & Agent session (%@)"),
        .copyMemory: ("内存", "Memory"),
        .copyUnknown: ("（%@ 个进程读不到内存，只计读得到的）", " (%@ processes unreadable; counted the rest)"),
        .copyCwd: ("工作目录", "Working folder"),
        .copyTmux: ("tmux", "tmux"),
        .copyWindow: ("窗口「%@」", "window “%@”"),
        .copyReason: ("归属理由", "Why grouped here"),
        .copySuggestion: ("建议", "Suggestion"),
        .copyProcesses: ("进程（%@ 个）", "Processes (%@)"),
        .copyMore: ("另有 %@ 个未列出", "%@ more not listed"),
        .copyNoArgv: ("命令行不可用", "Command lines unavailable"),
        .lastActive: ("最近活动", "Last active"),
        // Phase 11.
        .settingsMenu: ("设置…", "Settings…"),
        .settingsTitle: ("设置", "Settings"),
        .tabGeneral: ("通用", "General"),
        .tabMenuBar: ("菜单栏", "Menu Bar"),
        .tabNotifications: ("通知", "Notifications"),
        .tabCLI: ("命令行", "Command Line"),
        .tabAbout: ("关于", "About"),
        .openAtLogin: ("开机启动", "Open at login"),
        .loginOn: ("已开启", "On"),
        .loginOff: ("已关闭", "Off"),
        .loginNeedsApproval: ("需要你在系统设置里批准", "Needs your approval in System Settings"),
        .loginFailed: ("没能更改开机启动：%@", "Could not change open at login: %@"),
        .loginMoveNote: ("移动 whoate 后需要重新打开这个开关", "After moving whoate, turn this on again"),
        .loginTranslocated: ("先把 whoate 移到「应用程序」文件夹", "Move whoate to the Applications folder first"),
        .loginOnlyApp: ("只有打包的 whoate.app 能设置开机启动", "Only the packaged whoate.app can open at login"),
        .openSystemSettings: ("打开系统设置", "Open System Settings"),
        .appearance: ("颜色模式", "Appearance"),
        .followSystem: ("跟随系统", "System"),
        .appearanceLight: ("浅色", "Light"),
        .appearanceDark: ("深色", "Dark"),
        .interfaceLanguage: ("界面语言", "Language"),
        .languageZh: ("中文", "Chinese"),
        .languageEn: ("English", "English"),
        .menuBarShows: ("菜单栏显示", "Menu bar shows"),
        .displayIconAndNumber: ("图标 + 数字", "Icon and number"),
        .displayIconOnly: ("只显示图标", "Icon only"),
        .backgroundRefresh: ("后台刷新", "Background refresh"),
        .profileStandard: ("标准", "Standard"),
        .profilePowerSaving: ("省电", "Power saving"),
        .profileNote: ("窗口开着时每 %@ 秒刷新；收起后每 %@ 秒看一次内存，每 %@ 秒完整采样一次", "Every %@ s while a window is open; when hidden, memory every %@ s and a full sample every %@ s"),
        .notifyEnabled: ("发送通知", "Send notifications"),
        .notifyPressureToggle: ("内存变得偏紧或紧张", "Memory gets tight or critical"),
        .notifyGrowingToggle: ("某一行持续在涨", "A row keeps growing"),
        .notifyDenied: ("系统没有允许 whoate 发通知，可以在系统设置里打开。", "whoate is not allowed to send notifications. You can allow it in System Settings."),
        .notifyNote: ("每类、每个对象 30 分钟内最多提醒一次。通知只在本机，不联网。", "At most one notification per kind and item every 30 minutes. Notifications stay on this Mac."),
        .notifyTightTitle: ("内存偏紧", "Memory is getting tight"),
        .notifyCriticalTitle: ("内存紧张", "Memory is critical"),
        .notifyPressureBody: ("已用 %@，共 %@，点开查看", "%@ used of %@. Click to see."),
        .notifyGrowingTitle: ("%@ 还在涨", "%@ is still growing"),
        .notifyGrowingBody: ("现在 %@，点开查看", "Now %@. Click to see."),
        .cliInstalled: ("已安装", "Installed"),
        .cliPathLabel: ("路径", "Path"),
        .cliSourceLabel: ("来源", "Source"),
        .cliVersionLabel: ("版本", "Version"),
        .cliSourceApp: ("来自 whoate.app", "From whoate.app"),
        .cliSourceBrew: ("Homebrew", "Homebrew"),
        .cliSourceOther: ("其他", "Other"),
        .cliBroken: ("链接失效：%@", "Broken link: %@"),
        .cliReinstall: ("重新安装", "Reinstall"),
        .cliNotInstalled: ("未安装", "Not installed"),
        .cliInstall: ("安装", "Install"),
        .cliNoBundled: ("这个 whoate.app 里没有命令行工具", "This whoate.app has no command line tool"),
        .cliConflict: ("已有别的 whoate：%@，没有覆盖", "Another whoate is already at %@; left as is"),
        .cliManual: ("没有可写、又在 PATH 里的目录。在终端里运行：", "No folder on your PATH is writable. Run this in Terminal:"),
        .cliManualPath: ("然后把 ~/.local/bin 加进 PATH", "Then add ~/.local/bin to your PATH"),
        .cliInstalledAt: ("已安装到 %@", "Installed at %@"),
        .cliBrewNote: ("以后用 Homebrew 安装 whoate 时，先运行 brew link --overwrite whoate", "If you later install whoate with Homebrew, run brew link --overwrite whoate first"),
        .cliNoShell: ("没读到你的 shell 环境，按默认 PATH 判断", "Could not read your shell's PATH; using the default one"),
        .cliAgentUsage: ("给 AI agent：让它运行 whoate top --json 看谁占内存，whoate why <pid> 看某个进程归谁。", "For AI agents: have them run whoate top --json to see what uses memory, and whoate why <pid> for one process."),
        .cliCopyForAI: ("复制给 AI", "Copy for AI"),
        .cliCopyCommand: ("复制命令", "Copy command"),
        .aboutVersion: ("版本 %@ · 构建 %@", "Version %@ · build %@"),
        .aboutDevBuild: ("开发版", "development build"),
        .aboutLicense: ("MIT 许可", "Released under the MIT license"),
        .aboutRepository: ("GitHub 仓库", "GitHub repository"),
        .aboutReportIssue: ("报告问题", "Report an issue"),
        .versionFeedback: ("反馈问题：打开 GitHub Issues", "Report an issue on GitHub"),
        .aboutUpdateFormula: ("用 Homebrew 更新：brew upgrade whoate", "Update with Homebrew: brew upgrade whoate"),
        .aboutUpdateCask: ("只装了 app 的用：brew upgrade --cask whoate", "App only: brew upgrade --cask whoate"),
        .aboutSupport: ("支持 whoate", "Support whoate"),
        .firstLaunchHint: ("whoate 在菜单栏这里", "whoate lives here in the menu bar"),
        .firstLaunchBanner: ("whoate 在屏幕右上角的菜单栏里；如果看不到，可能被刘海挡住了。", "whoate is in the menu bar at the top right of the screen; if you cannot see it, the notch may be hiding it."),
        .gotIt: ("知道了", "Got it"),
    ]

    public static func text(_ key: L10nKey, _ language: Language) -> String {
        guard let pair = table[key] else { return key.rawValue }
        return language == .zh ? pair.zh : pair.en
    }
    public static func format(_ key: L10nKey, _ language: Language, _ args: String...) -> String {
        format(key, language, args)
    }
    static func format(_ key: L10nKey, _ language: Language, _ args: [String]) -> String {
        var result = text(key, language)
        for arg in args {
            guard let range = result.range(of: "%@") else { break }
            result.replaceSubrange(range, with: arg)
            // Owner 2026-11-16: "1 owners" read wrong. A count of exactly 1 takes the
            // singular of the noun right after it; only the text after this argument is read.
            if language == .en, arg == "1" {
                let after = result.index(range.lowerBound, offsetBy: 1)
                result.replaceSubrange(after..<result.endIndex, with: singular(String(result[after...])))
            }
        }
        return result
    }

    /// English plurals that follow a count in the strings above; "are" agrees with "process".
    private static let singulars: [(String, String)] = [
        (" processes are ", " process is "), (" processes", " process"), (" copies", " copy"),
        (" owners", " owner"), (" sessions", " session"), (" suggestions", " suggestion"),
        (" cores", " core"), (" apps", " app"), (" tabs", " tab"), (" minutes", " minute"),
    ]

    private static func singular(_ tail: String) -> String {
        for (plural, one) in singulars where tail.hasPrefix(plural) {
            let rest = tail.dropFirst(plural.count)
            // A whole word only: " cores" but not " coresident".
            guard one.hasSuffix(" ") || rest.first.map({ !$0.isLetter }) ?? true else { continue }
            return one + rest
        }
        return tail
    }
}
