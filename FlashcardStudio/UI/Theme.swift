import SwiftUI

extension View {
    /// The app's card surface.
    func cardStyle(padding: CGFloat = 18, radius: CGFloat = 22) -> some View {
        self.padding(padding)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(Palette.card, in: RoundedRectangle(cornerRadius: radius, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: radius, style: .continuous).strokeBorder(Palette.edge, lineWidth: 2))
            .background(Palette.edge, in: RoundedRectangle(cornerRadius: radius, style: .continuous).offset(y: 2))
    }

    /// Small caps label above a title.
    func topicLine() -> some View {
        self.font(.caption.weight(.semibold)).textCase(.uppercase).kerning(0.5).foregroundStyle(Palette.muted)
    }

    /// A display size that still follows the text size setting.
    func heading(_ size: CGFloat) -> some View { modifier(Heading(size: size)) }

    /// A line limit that lifts at the accessibility text sizes, so nothing is cut off.
    func lines(_ most: Int) -> some View { modifier(Lines(most: most)) }
}

private struct Heading: ViewModifier {
    @ScaledMetric private var size: CGFloat
    init(size: CGFloat) { _size = ScaledMetric(wrappedValue: size, relativeTo: .largeTitle) }
    func body(content: Content) -> some View { content.font(.system(size: size, weight: .bold)) }
}

private struct Lines: ViewModifier {
    @Environment(\.dynamicTypeSize) private var type
    let most: Int
    func body(content: Content) -> some View { content.lineLimit(type.isAccessibilitySize ? nil : most) }
}

/// Side by side, or one under the other at the accessibility text sizes.
struct Row<Content: View>: View {
    @Environment(\.dynamicTypeSize) private var type
    var alignment: VerticalAlignment = .center
    var stacked: HorizontalAlignment = .leading
    var spacing: CGFloat = 12
    @ViewBuilder var content: Content

    var body: some View {
        let layout = type.isAccessibilitySize ? AnyLayout(VStackLayout(alignment: stacked, spacing: spacing))
            : AnyLayout(HStackLayout(alignment: alignment, spacing: spacing))
        layout { content }
            .frame(maxWidth: type.isAccessibilitySize ? .infinity : nil, alignment: Alignment(horizontal: stacked, vertical: .center))
    }
}

/// The small arrow at the end of a row. It goes when the row stacks at very large text.
struct RowArrow: View {
    @Environment(\.dynamicTypeSize) private var type
    var font: Font = .caption

    var body: some View {
        if !type.isAccessibilitySize { Image(systemName: "chevron.right").font(font.weight(.bold)).foregroundStyle(.tertiary) }
    }
}

/// The big raised button. It presses down when tapped.
struct MainButtonStyle: ButtonStyle {
    @Environment(\.isEnabled) private var enabled

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.headline).multilineTextAlignment(.center)
            .padding(.horizontal, 12).padding(.vertical, 8)
            .frame(maxWidth: .infinity, minHeight: 54)
            .foregroundStyle(Palette.mainInk)
            .background(Palette.main.opacity(enabled ? 1 : 0.3), in: RoundedRectangle(cornerRadius: 18, style: .continuous))
            .offset(y: configuration.isPressed ? 3 : 0)
            .background(Palette.mainEdge.opacity(enabled ? 1 : 0), in: RoundedRectangle(cornerRadius: 18, style: .continuous).offset(y: 4))
            .padding(.bottom, 4)
            .animation(.spring(duration: 0.2), value: configuration.isPressed)
    }
}

struct PlainButtonStyleSoft: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.headline).multilineTextAlignment(.center)
            .padding(.horizontal, 12).padding(.vertical, 8)
            .frame(maxWidth: .infinity, minHeight: 50)
            .foregroundStyle(Palette.text)
            .background(Palette.card, in: RoundedRectangle(cornerRadius: 18, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: 18, style: .continuous).strokeBorder(Palette.edge, lineWidth: 2))
            .background(Palette.edge, in: RoundedRectangle(cornerRadius: 18, style: .continuous).offset(y: 2))
            .scaleEffect(configuration.isPressed ? 0.97 : 1)
            .animation(.spring(duration: 0.2), value: configuration.isPressed)
    }
}

extension ButtonStyle where Self == MainButtonStyle { static var main: MainButtonStyle { MainButtonStyle() } }
extension ButtonStyle where Self == PlainButtonStyleSoft { static var soft: PlainButtonStyleSoft { PlainButtonStyleSoft() } }

/// A button whose label shrinks a little while pressed.
struct PressStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .scaleEffect(configuration.isPressed ? 0.97 : 1)
            .animation(.spring(duration: 0.2), value: configuration.isPressed)
    }
}
