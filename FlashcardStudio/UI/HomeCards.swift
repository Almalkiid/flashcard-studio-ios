import SwiftUI

/// Each course keeps its own colour, so it is known at a glance. White text can be read on all of them, in light and dark mode.
struct CourseLook {
    let from: Color, to: Color
    /// "2" for "Law Part 2", otherwise the first letter
    let mark: String

    private static let pairs: [(UInt32, UInt32)] = [(0x5b48d9, 0x7f45cf), (0x0a5f73, 0x0d7a6b), (0x1d4ed8, 0x2d68dc), (0x9c2f6b, 0xbd3d6e), (0x8a4209, 0xad5410)]

    init(_ course: Course, at place: Int) {
        let pair = Self.pairs[place % Self.pairs.count]
        from = Color(hex: pair.0)
        to = Color(hex: pair.1)
        let last = course.title.split(separator: " ").last ?? ""
        mark = !last.isEmpty && last.count <= 2 && last.allSatisfy(\.isNumber) ? String(last) : String(course.title.prefix(1)).uppercased()
    }

    var fill: LinearGradient { LinearGradient(colors: [from, to], startPoint: .topLeading, endPoint: .bottomTrailing) }
}

/// The square with a course's number or letter.
struct CourseMark: View {
    let look: CourseLook

    var body: some View {
        Text(look.mark).font(.system(size: 22, weight: .heavy, design: .rounded)).foregroundStyle(.white)
            .frame(width: 46, height: 46)
            .background(look.fill, in: RoundedRectangle(cornerRadius: 13, style: .continuous))
            .accessibilityHidden(true)
    }
}

/// How much of a course has been started, as a ring on the coloured card.
struct ShareRing: View {
    let progress: Progress

    var body: some View {
        ZStack {
            Circle().stroke(.white.opacity(0.22), lineWidth: 9)
            // A first card already shows
            if progress.started > 0 {
                Circle().trim(from: 0, to: max(0.02, progress.share)).stroke(.white, style: StrokeStyle(lineWidth: 9, lineCap: .round)).rotationEffect(.degrees(-90))
            }
            Text(progress.started > 0 && progress.share < 0.01 ? "<1%" : "\(Int(progress.share * 100))%")
                .font(.system(size: 18, weight: .bold, design: .rounded)).foregroundStyle(.white)
        }
        .frame(width: 78, height: 78)
        .accessibilityHidden(true)
    }
}

/// The coloured surface of the first course, with two faint cards in the corner.
struct CoursePanel: ViewModifier {
    let look: CourseLook

    func body(content: Content) -> some View {
        let shape = RoundedRectangle(cornerRadius: 26, style: .continuous)
        content.padding(20).frame(maxWidth: .infinity, alignment: .leading)
            .background {
                look.fill.overlay(alignment: .bottomTrailing) {
                    ZStack {
                        RoundedRectangle(cornerRadius: 22, style: .continuous).fill(.white.opacity(0.07)).frame(width: 130, height: 175).rotationEffect(.degrees(-14)).offset(x: -26, y: 62)
                        RoundedRectangle(cornerRadius: 22, style: .continuous).fill(.white.opacity(0.07)).frame(width: 130, height: 175).rotationEffect(.degrees(12)).offset(x: 34, y: 54)
                    }
                    .accessibilityHidden(true)
                }
                .clipShape(shape)
            }
            .shadow(color: look.from.opacity(0.28), radius: 14, y: 7)
    }
}

/// White words on a see-through pill.
struct Pill: View {
    let text: String
    var symbol: String?

    var body: some View {
        HStack(spacing: 5) {
            if let symbol { Image(systemName: symbol).font(.caption.weight(.bold)).accessibilityHidden(true) }
            Text(text).font(.subheadline.weight(.semibold))
        }
        .foregroundStyle(.white)
        .padding(.horizontal, 12).padding(.vertical, 7)
        .background(.black.opacity(0.18), in: Capsule())
    }
}

/// Pills in a line, going on to the next line when there is no room.
struct Wrap: Layout {
    var gap: CGFloat = 8

    private func places(_ width: CGFloat, _ views: Subviews) -> (points: [CGPoint], size: CGSize) {
        var x: CGFloat = 0, y: CGFloat = 0, line: CGFloat = 0, widest: CGFloat = 0, points: [CGPoint] = []
        for view in views {
            let size = view.sizeThatFits(ProposedViewSize(width: width, height: nil))
            if x > 0, x + size.width > width { x = 0; y += line + gap; line = 0 }
            points.append(CGPoint(x: x, y: y))
            x += size.width + gap
            line = max(line, size.height)
            widest = max(widest, x - gap)
        }
        return (points, CGSize(width: widest, height: y + line))
    }
    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize { places(proposal.width ?? .infinity, subviews).size }
    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        for (view, point) in zip(subviews, places(bounds.width, subviews).points) {
            view.place(at: CGPoint(x: bounds.minX + point.x, y: bounds.minY + point.y), proposal: ProposedViewSize(width: bounds.width, height: nil))
        }
    }
}

/// The last seven days, with a tick on each day that was studied.
struct WeekCard: View {
    let stats: Statistics

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            Row(spacing: 8) {
                Label(stats.streak > 0 ? "\(stats.streak)-day streak" : "Your week", systemImage: "flame.fill")
                    .font(.headline).foregroundStyle(stats.streak > 0 ? Palette.orangeInk : Palette.text)
                Spacer(minLength: 0)
                Text(stats.today == 0 ? "Nothing yet today" : "\(stats.today) answered today").font(.subheadline).foregroundStyle(Palette.muted)
            }
            HStack(spacing: 0) {
                ForEach(Array(stats.recent.suffix(7).enumerated()), id: \.offset) { at, day in
                    VStack(spacing: 6) {
                        ZStack {
                            Circle().fill(day.count > 0 ? Palette.orange : Palette.track)
                            if day.count > 0 { Image(systemName: "checkmark").font(.system(size: 13, weight: .heavy)).foregroundStyle(.white) }
                            else if at == 6 { Circle().strokeBorder(Palette.orange, lineWidth: 2) }
                        }
                        .frame(width: 32, height: 32)
                        Text(letter(day.day)).font(.system(size: 12, weight: at == 6 ? .bold : .medium)).foregroundStyle(at == 6 ? Palette.text : Palette.muted)
                    }
                    .frame(maxWidth: .infinity)
                }
            }
            .accessibilityElement()
            .accessibilityLabel("Studied on \(stats.recent.suffix(7).filter { $0.count > 0 }.count) of the last 7 days")
        }
        .cardStyle()
    }

    private func letter(_ day: String) -> String {
        Day.start(day).map { Date(timeIntervalSince1970: $0 / 1000).formatted(.dateTime.weekday(.narrow)) } ?? ""
    }
}
