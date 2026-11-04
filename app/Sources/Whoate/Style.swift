// Direction A's elements (U-BEH-12, app/DESIGN.md R29), in one place: the kinds' colours,
// the two-part pill, the rank circle, cards, small tags and the primary button. System
// colours and built-in text styles only, so light and dark are the system's job.
import SwiftUI
import WhoateKit

enum Style {
    /// Which colour a kind takes. Process groups, "other" and "unattributed" have none.
    static func tint(_ category: MainCategory?) -> Color {
        switch category {
        case .system: .indigo
        case .apps: .blue
        case .agents: .teal
        case .tmux: .green
        case .orphans: .orange
        default: .secondary
        }
    }

    /// The words on a kind's solid colour. Teal, green and orange are too light for white in either
    /// appearance. Primary is the system's label colour, kept dark by CategoryPill's light scheme.
    static func kindLabel(_ category: MainCategory) -> AnyShapeStyle {
        switch category {
        case .agents, .tmux, .orphans: AnyShapeStyle(.primary)
        default: AnyShapeStyle(.white)
        }
    }

    static let cardRadius: CGFloat = 12
    static let cardBackground = Color(nsColor: .controlBackgroundColor)
    static let pageBackground = Color(nsColor: .windowBackgroundColor)
    /// The pill and the tag share this.
    fileprivate static let chipRadius: CGFloat = 6
}

/// Kind on the left in solid colour, name on the right on a 15% tint of it. One line;
/// a long name loses its middle, never the kind.
struct CategoryPill: View {
    let category: MainCategory
    let name: String
    let language: Language

    var body: some View {
        let tint = Style.tint(category)
        HStack(spacing: 0) {
            Text(category.title(language))
                .foregroundStyle(Style.kindLabel(category))
                .environment(\.colorScheme, .light)
                .fixedSize()
                .padding(.horizontal, 8).padding(.vertical, 2)
                .background(tint)
            Text(name)
                .foregroundStyle(.primary)
                .lineLimit(1).truncationMode(.middle)
                .padding(.horizontal, 8).padding(.vertical, 2)
                .background(tint.opacity(0.15))
        }
        .font(.subheadline.weight(.semibold))
        .clipShape(RoundedRectangle(cornerRadius: Style.chipRadius))
        .overlay(RoundedRectangle(cornerRadius: Style.chipRadius).stroke(.separator))
    }
}

/// A list row's name: the pill, or plain text for a process group, which has no kind.
struct RowName: View {
    let category: MainCategory?
    let title: String
    let language: Language

    var body: some View {
        if let category {
            CategoryPill(category: category, name: title, language: language)
        } else {
            Text(title).font(.headline).lineLimit(1).truncationMode(.middle)
        }
    }
}

/// What to do first: red and solid, then light orange, then gray.
struct RankCircle: View {
    let number: Int
    let size: CGFloat
    let font: Font

    var body: some View {
        Text("\(number)")
            .font(font).monospacedDigit()
            .foregroundStyle(foreground)
            .frame(width: size, height: size)
            .background(background, in: Circle())
    }

    private var foreground: AnyShapeStyle {
        switch number {
        case 1: AnyShapeStyle(.white)
        case 2: AnyShapeStyle(.orange)
        default: AnyShapeStyle(.secondary)
        }
    }

    private var background: AnyShapeStyle {
        switch number {
        case 1: AnyShapeStyle(.red)
        case 2: AnyShapeStyle(Color.orange.opacity(0.15))
        default: AnyShapeStyle(.quaternary)
        }
    }
}

/// What else a suggestion brings: its colour on a 15% tint of it.
struct SmallTag: View {
    let tag: WhySuggestionLook.Tag

    var body: some View {
        let (text, tint): (String, Color) = switch tag {
        case .release(let text): (text, .orange)
        case .recoverable(let text): (text, .green)
        }
        Text(text)
            .font(.subheadline.weight(.medium)).monospacedDigit()
            .foregroundStyle(tint)
            .lineLimit(1)
            .padding(.horizontal, 8).padding(.vertical, 2)
            .background(tint.opacity(0.15), in: RoundedRectangle(cornerRadius: Style.chipRadius))
    }
}

/// A card with a title, for the details.
struct StyleBox<Content: View>: View {
    let title: String
    let content: Content

    init(_ title: String, @ViewBuilder content: () -> Content) {
        self.title = title
        self.content = content()
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(title).font(.headline)
            content
        }
        .styleCard(padding: 12)
    }
}

extension View {
    /// A card on the window background: control background, separator outline, radius 12.
    func styleCard(padding: CGFloat = 16) -> some View {
        self.padding(padding)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(Style.cardBackground, in: RoundedRectangle(cornerRadius: Style.cardRadius))
            .overlay(RoundedRectangle(cornerRadius: Style.cardRadius).stroke(.separator))
    }

    func stylePrimaryButton() -> some View {
        buttonStyle(.borderedProminent).tint(.blue)
    }

    /// A restart command: selectable text on a gray block (the text itself says what to do with it).
    func styleCommand() -> some View {
        padding(8)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(.quaternary, in: RoundedRectangle(cornerRadius: 8))
    }
}
