import Charts
import SwiftUI

struct StatsView: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        ScrollView {
            if let stats = model.stats {
                VStack(alignment: .leading, spacing: 14) {
                    LazyVGrid(columns: [GridItem(.adaptive(minimum: 100), spacing: 10)], spacing: 10) {
                        tile("\(stats.today)", "answered today")
                        tile("\(stats.streak)", stats.streak == 1 ? "day in a row" : "days in a row")
                        tile(stats.remembered.map { "\(Int(($0 * 100).rounded()))%" } ?? "–", "remembered, last 30 days")
                    }
                    DayChart(title: "Answers in the last 14 days", days: stats.recent)
                    DayChart(title: "Cards due in the next 7 days", days: stats.coming)
                    VStack(alignment: .leading, spacing: 10) {
                        Text("Your cards").font(.headline).foregroundStyle(Palette.text)
                        line("New", stats.new)
                        line("Learning", stats.learning)
                        line("Known less than 3 weeks", stats.young)
                        line("Known 3 weeks or more", stats.mature)
                        if stats.setAside > 0 {
                            NavigationLink { SetAsideView() } label: {
                                HStack { line("Set aside", stats.setAside); RowArrow() }
                            }
                            .accessibilityIdentifier("set aside")
                        }
                    }
                    .cardStyle()
                }
                .padding(18).frame(maxWidth: 640).frame(maxWidth: .infinity)
            }
        }
        .background(Palette.bg.ignoresSafeArea())
        .navigationTitle("Statistics").navigationBarTitleDisplayMode(.inline)
        .toolbar { ToolbarItem(placement: .confirmationAction) { Button("Done") { dismiss() } } }
    }

    private func tile(_ value: String, _ label: String) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(value).font(.title.bold()).foregroundStyle(Palette.text)
            Text(label).font(.caption).foregroundStyle(Palette.muted)
        }
        .cardStyle(padding: 14, radius: 16)
        .accessibilityElement(children: .combine)
    }
    private func line(_ label: String, _ value: Int) -> some View {
        HStack { Text(label).foregroundStyle(Palette.muted); Spacer(); Text("\(value)").bold().foregroundStyle(Palette.text) }
            .font(.subheadline).accessibilityElement(children: .combine)
    }
}

/// The cards that were set aside, to bring them back.
private struct SetAsideView: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        let cards = model.setAside
        List(cards, id: \.self.key) { card in
            VStack(alignment: .leading, spacing: 8) {
                CardTextView(card.front, size: .headline)
                Button("Bring back") { model.bringBack(card) }.buttonStyle(.bordered)
            }
            .padding(.vertical, 4)
        }
        .overlay { if cards.isEmpty { Text("No cards are set aside.").foregroundStyle(Palette.muted) } }
        .navigationTitle("Set aside").navigationBarTitleDisplayMode(.inline)
    }
}

private extension Card {
    var key: ObjectIdentifier { ObjectIdentifier(self) }
}

/// One bar a day. Touching a bar shows its day and number.
private struct DayChart: View {
    let title: String
    let days: [(day: String, count: Int)]
    @State private var touched: Int?

    private static func name(_ day: String) -> String {
        guard let time = Day.start(day) else { return day }
        return Date(timeIntervalSince1970: time / 1000).formatted(.dateTime.day().month(.abbreviated))
    }

    var body: some View {
        let shown = touched.flatMap { days.indices.contains($0) ? days[$0] : nil }
        VStack(alignment: .leading, spacing: 10) {
            HStack(alignment: .firstTextBaseline) {
                Text(title).font(.headline).foregroundStyle(Palette.text)
                Spacer()
                Text(shown.map { "\(Self.name($0.day)): \($0.count)" } ?? "\(days.reduce(0) { $0 + $1.count }) in all").font(.subheadline).foregroundStyle(Palette.muted)
            }
            Chart(Array(days.enumerated()), id: \.offset) { at, day in
                BarMark(x: .value("Day", at), y: .value("Cards", day.count), width: .fixed(days.count > 7 ? 12 : 18))
                    .foregroundStyle(Palette.main.opacity(shown == nil || touched == at ? 1 : 0.4))
                    .clipShape(UnevenRoundedRectangle(topLeadingRadius: 4, topTrailingRadius: 4))
                    .accessibilityLabel(Self.name(day.day)).accessibilityValue("\(day.count)")
            }
            .chartXSelection(value: $touched)
            .chartXAxis {
                AxisMarks(values: Array(stride(from: 0, to: days.count, by: days.count > 7 ? 4 : 2))) { value in
                    AxisValueLabel { if let at = value.as(Int.self) { Text(Self.name(days[at].day)).foregroundStyle(Palette.muted) } }
                }
            }
            .chartYAxis {
                AxisMarks(values: .automatic(desiredCount: 3)) { _ in
                    AxisGridLine().foregroundStyle(Palette.edge)
                    AxisValueLabel().foregroundStyle(Palette.muted)
                }
            }
            .chartXScale(domain: -0.6...Double(days.count) - 0.4)
            .chartYScale(domain: 0...max(4, days.map(\.count).max() ?? 0))
            .frame(height: 150)
        }
        .cardStyle()
    }
}
