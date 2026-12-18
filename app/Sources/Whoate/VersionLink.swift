// The version at the bottom of the left column and at the top of the panel (owner
// 2026-10-28). Owner 2026-11-07: it is a link; hovering says it reports an issue and a
// click opens the GitHub issues page. The About tab keeps the full build line.
import AppKit
import SwiftUI
import WhoateKit

struct VersionLink: View {
    let language: Language

    var body: some View {
        let hint = L10n.text(.versionFeedback, language)
        Button {
            if let url = URL(string: Links.issues) { NSWorkspace.shared.open(url) }
        } label: {
            Text(AboutInfo.make(info: AboutInfo.bundleInfo(), language: language).short)
                .font(.caption).monospacedDigit().foregroundStyle(.secondary).lineLimit(1).truncationMode(.middle)
        }
        .buttonStyle(.plain)
        .onHover { inside in if inside { NSCursor.pointingHand.push() } else { NSCursor.pop() } }
        .help(hint)
        .accessibilityHint(hint)
    }
}
