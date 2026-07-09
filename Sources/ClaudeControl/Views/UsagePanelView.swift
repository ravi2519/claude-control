import SwiftUI

struct UsagePanelView: View {
    let summary: UsageSummary
    var onRefresh: (() -> Void)?

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            // Header
            HStack {
                Text("USAGE")
                    .font(.system(size: 10, weight: .semibold))
                    .foregroundColor(.white.opacity(0.35))
                Spacer()
                Button {
                    onRefresh?()
                } label: {
                    Image(systemName: "arrow.clockwise")
                        .font(.system(size: 10))
                        .foregroundColor(.white.opacity(0.35))
                }
                .buttonStyle(.plain)
            }
            .padding(.horizontal, 14)
            .padding(.top, 10)
            .padding(.bottom, 8)

            // Cost rows
            costRow(label: "Today", value: formatCost(summary.todayCost))
            costRow(label: "This month", value: formatCost(summary.monthCost))
            if summary.sevenDayAvgCost > 0 {
                costRow(label: "7-day avg", value: "\(formatCost(summary.sevenDayAvgCost))/d")
            }

            thinDivider

            // Activity rows
            activityRow(
                label: "Messages",
                today: summary.todayMessages,
                week: summary.sevenDayMessages
            )
            activityRow(
                label: "Tool calls",
                today: summary.todayToolCalls > 0 ? summary.todayToolCalls : nil,
                week: summary.sevenDayToolCalls
            )
            activityRow(
                label: "Sessions",
                today: summary.todaySessions,
                week: summary.sevenDaySessions
            )
            if summary.activityFromLiveScan {
                Text("~ computed from session files")
                    .font(.system(size: 9))
                    .foregroundColor(.white.opacity(0.20))
                    .padding(.horizontal, 14)
                    .padding(.bottom, 4)
            }

            // Budget progress bar
            if summary.monthCost > 0 {
                thinDivider
                VStack(alignment: .leading, spacing: 4) {
                    let fraction = min(1.0, summary.monthCost / 1_000)
                    GeometryReader { geo in
                        ZStack(alignment: .leading) {
                            Capsule()
                                .fill(Color.white.opacity(0.08))
                                .frame(height: 4)
                            Capsule()
                                .fill(fraction < 0.6
                                      ? Color(red: 0.18, green: 0.95, blue: 0.42)
                                      : fraction < 0.8
                                          ? Color(red: 1, green: 0.65, blue: 0.2)
                                          : Color(red: 1, green: 0.35, blue: 0.35))
                                .frame(width: max(4, geo.size.width * fraction), height: 4)
                        }
                    }
                    .frame(height: 4)
                    HStack {
                        Text("\(formatCost(summary.monthCost)) spent")
                        Spacer()
                        Text("$1,000 budget")
                    }
                    .font(.system(size: 9))
                    .foregroundColor(.white.opacity(0.25))
                }
                .padding(.horizontal, 14)
                .padding(.vertical, 8)
            } else {
                Spacer().frame(height: 8)
            }
        }
    }

    @ViewBuilder
    private func costRow(label: String, value: String) -> some View {
        HStack {
            Text(label)
                .font(.system(size: 11))
                .foregroundColor(.white.opacity(0.55))
            Spacer()
            Text(value)
                .font(.system(size: 12, weight: .semibold, design: .monospaced))
                .foregroundColor(.white.opacity(0.85))
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 3)
    }

    @ViewBuilder
    private func activityRow(label: String, today: Int?, week: Int) -> some View {
        HStack {
            Text(label)
                .font(.system(size: 11))
                .foregroundColor(.white.opacity(0.55))
            Spacer()
            if let today {
                Text("today: \(today)")
                    .font(.system(size: 10, design: .monospaced))
                    .foregroundColor(.white.opacity(0.35))
                    .padding(.trailing, 6)
            }
            Text("7d: \(week)")
                .font(.system(size: 10, design: .monospaced))
                .foregroundColor(.white.opacity(0.45))
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 3)
    }

    private var thinDivider: some View {
        Rectangle()
            .fill(Color.white.opacity(0.06))
            .frame(height: 0.5)
            .padding(.vertical, 4)
    }

    private func formatCost(_ v: Double) -> String {
        if v == 0 { return "$0" }
        if v < 0.01 { return String(format: "$%.4f", v) }
        if v < 1 { return String(format: "$%.3f", v) }
        return String(format: "$%.2f", v)
    }
}
