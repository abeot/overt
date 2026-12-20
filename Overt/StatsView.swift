import Charts
import SwiftData
import SwiftUI

/// Hours studied per subject over a chosen time range.
struct StatsView: View {
    enum Range: String, CaseIterable, Identifiable {
        case week = "7 days", month = "30 days", all = "All time"
        var id: Self { self }

        var start: Date {
            switch self {
            case .week: Calendar.current.date(byAdding: .day, value: -7, to: .now)!
            case .month: Calendar.current.date(byAdding: .day, value: -30, to: .now)!
            case .all: .distantPast
            }
        }
    }

    struct Total: Identifiable {
        let subject: String
        let seconds: Double
        var id: String { subject }
    }

    @Query private var sessions: [Session]
    @State private var range = Range.week

    private var totals: [Total] {
        let start = range.start
        let bySubject = Dictionary(grouping: sessions.filter { $0.startedAt >= start }, by: \.subject)
        return bySubject
            .map { Total(subject: $0.key, seconds: $0.value.reduce(0) { $0 + $1.studiedSeconds }) }
            .sorted { $0.seconds > $1.seconds }
    }

    var body: some View {
        let totals = self.totals
        NavigationStack {
            List {
                Picker("Range", selection: $range) {
                    ForEach(Range.allCases) { Text($0.rawValue).tag($0) }
                }
                .pickerStyle(.segmented)
                .listRowBackground(Color.clear)

                if totals.isEmpty {
                    ContentUnavailableView("No study time", systemImage: "chart.bar",
                                           description: Text("Nothing recorded in this range."))
                } else {
                    Section("Total \(formatStudyTime(totals.reduce(0) { $0 + $1.seconds }))") {
                        Chart(totals) { total in
                            BarMark(x: .value("Hours", total.seconds / 3600),
                                    y: .value("Subject", total.subject),
                                    height: .fixed(16))
                                .cornerRadius(4)
                        }
                        .chartXAxisLabel("Hours")
                        .frame(height: CGFloat(totals.count) * 32 + 40)
                        .padding(.vertical, 8)
                    }
                    Section {
                        ForEach(totals) { total in
                            LabeledContent(total.subject, value: formatStudyTime(total.seconds))
                        }
                    }
                }
            }
            .navigationTitle("Stats")
        }
    }
}
