// Owner 2026-11-07: the version at the bottom of the left column and at the top of the
// panel is a link. Hovering says it reports an issue; a click opens the GitHub issues page.
import Foundation
@testable import WhoateKit

enum VersionLinkTests {
    typealias R3 = Phase10Round3Tests

    static func versionOpensTheIssuesPage() throws {
        expect(Links.issues == "https://github.com/ZhenningLang/whoate/issues")
        expect(L10n.text(.versionFeedback, .zh) == "反馈问题：打开 GitHub Issues", L10n.text(.versionFeedback, .zh))
        expect(L10n.text(.versionFeedback, .en) == "Report an issue on GitHub", L10n.text(.versionFeedback, .en))
        let link = try R3.source("VersionLink.swift")
        expect(link.contains("NSWorkspace.shared.open(url)") && link.contains("Links.issues"), "opens the issues page")
        expect(link.contains(".help(hint)") && link.contains(".accessibilityHint(hint)"), "says what a click does")
        for file in ["MainWindowView.swift", "PanelView.swift"] {
            let view = try R3.source(file)
            expect(view.contains("VersionLink(language: language)"), "\(file) shows the link")
            expect(!view.contains("Text(AboutInfo.make(info: AboutInfo.bundleInfo(), language: language).short)"), "\(file) has no plain version")
        }
    }
}
