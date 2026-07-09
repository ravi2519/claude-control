import SwiftUI

// MARK: - Size reporting key

struct PillSizeKey: PreferenceKey {
    static let defaultValue: CGSize = .zero
    static func reduce(value: inout CGSize, nextValue: () -> CGSize) { value = nextValue() }
}

// MARK: - Corporate budget constant

private let corporateBudget: Double = 1_000

// MARK: - Pulsing border

struct PulsingBorderView: View {
    let cornerRadius: CGFloat
    let color: Color
    @State private var on = false

    var body: some View {
        RoundedRectangle(cornerRadius: cornerRadius)
            .stroke(color.opacity(on ? 0.55 : 0.1), lineWidth: 1.5)
            .onAppear {
                withAnimation(.easeInOut(duration: 1.0).repeatForever(autoreverses: true)) {
                    on = true
                }
            }
    }
}

// MARK: - Budget banner

struct BudgetBannerView: View {
    let spent: Double

    private var fraction: Double { min(1.0, spent / corporateBudget) }
    private var pct: Int { Int(fraction * 100) }

    private var accentColor: Color {
        switch fraction {
        case ..<0.6: return Color(red: 0.18, green: 0.95, blue: 0.42)
        case ..<0.8: return Color(red: 1.00, green: 0.65, blue: 0.20)
        default:     return Color(red: 1.00, green: 0.35, blue: 0.35)
        }
    }

    private var resetLabel: String {
        var comps = Calendar.current.dateComponents([.year, .month], from: Date())
        comps.month = (comps.month ?? 1) + 1
        comps.day = 1
        if let d = Calendar.current.date(from: comps) {
            let f = DateFormatter()
            f.dateFormat = "MMM d"
            return "resets \(f.string(from: d))"
        }
        return "monthly"
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 7) {
            HStack(alignment: .firstTextBaseline, spacing: 4) {
                Text(String(format: "$%.2f", spent))
                    .font(.system(size: 22, weight: .bold, design: .monospaced))
                    .foregroundColor(.white)
                Text("/ $1,000")
                    .font(.system(size: 12))
                    .foregroundColor(.white.opacity(0.35))
                Spacer()
                Text("\(pct)% used")
                    .font(.system(size: 10, weight: .semibold, design: .monospaced))
                    .foregroundColor(accentColor)
                    .padding(.horizontal, 7)
                    .padding(.vertical, 3)
                    .background(Capsule().fill(accentColor.opacity(0.15)))
            }

            GeometryReader { geo in
                ZStack(alignment: .leading) {
                    RoundedRectangle(cornerRadius: 3)
                        .fill(Color.white.opacity(0.08))
                        .frame(height: 6)
                    RoundedRectangle(cornerRadius: 3)
                        .fill(accentColor)
                        .frame(width: max(4, geo.size.width * fraction), height: 6)
                        .animation(.spring(response: 0.5, dampingFraction: 0.8), value: fraction)
                }
            }
            .frame(height: 6)

            Text("Corporate budget · \(resetLabel)")
                .font(.system(size: 9))
                .foregroundColor(.white.opacity(0.25))
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 10)
    }
}

// MARK: - Settings popover

struct SettingsPopoverView: View {
    @AppStorage("hideIdleSessions") var hideIdleSessions: Bool = true
    @AppStorage("hideAgents") var hideAgents: Bool = true

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text("DISPLAY")
                .font(.system(size: 10, weight: .semibold))
                .foregroundColor(.white.opacity(0.35))

            VStack(alignment: .leading, spacing: 10) {
                Toggle(isOn: $hideIdleSessions) {
                    Text("Hide idle sessions")
                        .font(.system(size: 12))
                        .foregroundColor(.white.opacity(0.80))
                }
                .toggleStyle(.switch)
                .controlSize(.mini)

                Toggle(isOn: $hideAgents) {
                    Text("Hide agents")
                        .font(.system(size: 12))
                        .foregroundColor(.white.opacity(0.80))
                }
                .toggleStyle(.switch)
                .controlSize(.mini)
            }
        }
        .padding(16)
        .frame(minWidth: 200)
        .background(Color(red: 0.09, green: 0.09, blue: 0.10))
        .preferredColorScheme(.dark)
    }
}

// MARK: - Expanded panel

struct ExpandedPanelView: View {
    @ObservedObject var watcher: SessionWatcher
    @Binding var showUsage: Bool

    @AppStorage("hideIdleSessions") private var hideIdleSessions: Bool = true
    @State private var showSettings = false

    var sessions: [ClaudeSession] { watcher.activeSessions }

    var visibleSessions: [ClaudeSession] {
        hideIdleSessions ? sessions.filter { $0.status != .idle } : sessions
    }

    var body: some View {
        VStack(spacing: 0) {
            // ── Header ──────────────────────────────────────────────────
            HStack(spacing: 8) {
                let hasActive = sessions.contains(where: { $0.status == .live || $0.status == .active })
                CPLogoView(isActive: hasActive)
                Text("Claude Control")
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundColor(.white)
                Spacer()
                if !visibleSessions.isEmpty {
                    let agentCount = visibleSessions.reduce(0) { $0 + $1.childAgents.count }
                    let sessionLabel = visibleSessions.count == 1 ? "1 session" : "\(visibleSessions.count) sessions"
                    let label = agentCount > 0 ? "\(sessionLabel) · \(agentCount) agents" : sessionLabel
                    Text(label)
                        .font(.system(size: 11))
                        .foregroundColor(.white.opacity(0.4))
                }
                Button {
                    withAnimation(.easeInOut(duration: 0.2)) { showUsage.toggle() }
                } label: {
                    Image(systemName: showUsage ? "chart.bar.fill" : "chart.bar")
                        .font(.system(size: 11))
                        .foregroundColor(showUsage ? Color(red: 1, green: 0.65, blue: 0.2) : .white.opacity(0.35))
                }
                .buttonStyle(.plain)
                Button {
                    withAnimation(.easeInOut(duration: 0.18)) { showSettings.toggle() }
                } label: {
                    Image(systemName: showSettings ? "gearshape.fill" : "gearshape")
                        .font(.system(size: 13))
                        .foregroundColor(showSettings ? .white.opacity(0.85) : .white.opacity(0.5))
                }
                .buttonStyle(.plain)
            }
            .padding(.horizontal, 14)
            .padding(.top, 12)
            .padding(.bottom, 10)

            // ── Settings panel (collapsible) ────────────────────────────
            if showSettings {
                SettingsPopoverView()
                divider
            }

            divider

            // ── Budget banner ────────────────────────────────────────────
            BudgetBannerView(spent: watcher.usageSummary.monthCost)

            divider

            // ── Usage panel (collapsible) ────────────────────────────────
            if showUsage {
                UsagePanelView(summary: watcher.usageSummary, onRefresh: {
                    watcher.refreshUsageNow()
                })
                divider
            }

            // ── Session rows ─────────────────────────────────────────────
            if visibleSessions.isEmpty {
                VStack(spacing: 6) {
                    Image(systemName: "moon.zzz")
                        .font(.system(size: 22))
                        .foregroundColor(.white.opacity(0.15))
                    Text(sessions.isEmpty ? "No sessions in the last 2 hours" : "All sessions are idle")
                        .font(.system(size: 12))
                        .foregroundColor(.white.opacity(0.30))
                }
                .frame(maxWidth: .infinity)
                .padding(.vertical, 24)
            } else {
                ForEach(visibleSessions) { session in
                    SessionRowView(session: session)
                    if session.id != visibleSessions.last?.id { divider }
                }
            }

            divider

            // ── Footer ───────────────────────────────────────────────────
            HStack(spacing: 6) {
                Image(systemName: "bolt.fill")
                    .font(.system(size: 9))
                    .foregroundColor(.white.opacity(0.25))
                let nonIdle = sessions.filter { $0.status != .idle }.count
                if nonIdle > 0 {
                    Text("\(nonIdle) active")
                        .font(.system(size: 10, design: .monospaced))
                        .foregroundColor(.white.opacity(0.35))
                }
                Spacer()
                Text("~2s refresh")
                    .font(.system(size: 9))
                    .foregroundColor(.white.opacity(0.20))
            }
            .padding(.horizontal, 14)
            .padding(.vertical, 8)
        }
    }

    var divider: some View {
        Rectangle()
            .fill(Color.white.opacity(0.07))
            .frame(height: 0.5)
    }
}

// MARK: - Root pill view

struct PillView: View {
    @ObservedObject var watcher: SessionWatcher
    var onSizeChange: ((CGSize) -> Void)?

    @State private var showUsage = false

    var displaySessions: [ClaudeSession] { watcher.activeSessions }
    let pillWidth: CGFloat = 360

    private var isWaitingForUser: Bool {
        displaySessions.contains(where: {
            // Claude finished its turn (no tool pending)
            $0.isWaitingForUser ||
            // Tool requested but no result for 30s+ → permission prompt
            ($0.lastAssistantHadToolUse && $0.status != .live) ||
            // Tool result received, no response in 30s–3min → AskUserQuestion blocking JSONL writes
            (!$0.isWaitingForUser && !$0.lastAssistantHadToolUse && $0.status == .active)
        })
    }

    var body: some View {
        ZStack {
            RoundedRectangle(cornerRadius: 16)
                .fill(Color(red: 0.06, green: 0.06, blue: 0.07).opacity(0.96))

            RoundedRectangle(cornerRadius: 16)
                .stroke(Color.white.opacity(0.09), lineWidth: 0.5)

            if isWaitingForUser {
                PulsingBorderView(cornerRadius: 16, color: .orange)
            } else if displaySessions.contains(where: { $0.status == .live || $0.status == .active }) {
                RoundedRectangle(cornerRadius: 16)
                    .stroke(Color(red: 0.18, green: 0.95, blue: 0.42).opacity(0.12), lineWidth: 1.5)
            }

            ExpandedPanelView(watcher: watcher, showUsage: $showUsage)
        }
        .frame(width: pillWidth)
        .fixedSize(horizontal: true, vertical: true)
        .background(
            GeometryReader { geo in
                Color.clear.preference(key: PillSizeKey.self, value: geo.size)
            }
        )
        .onPreferenceChange(PillSizeKey.self) { size in
            onSizeChange?(size)
        }
    }
}
