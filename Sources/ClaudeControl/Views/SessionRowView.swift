import SwiftUI

// MARK: - Circular context ring

struct ContextRing: View {
    let fraction: Double

    var body: some View {
        ZStack {
            Circle()
                .stroke(Color.white.opacity(0.12), lineWidth: 3)
                .frame(width: 36, height: 36)
            Circle()
                .trim(from: 0, to: fraction)
                .stroke(ringColor, style: StrokeStyle(lineWidth: 3, lineCap: .round))
                .rotationEffect(.degrees(-90))
                .frame(width: 36, height: 36)
                .animation(.easeInOut(duration: 0.5), value: fraction)
            Text("\(Int(fraction * 100))")
                .font(.system(size: 10, weight: .semibold, design: .monospaced))
                .foregroundColor(.white.opacity(0.75))
        }
    }

    var ringColor: Color {
        switch fraction {
        case 0.8...: return Color(red: 1.0, green: 0.30, blue: 0.30)
        case 0.6...: return Color(red: 1.0, green: 0.65, blue: 0.20)
        default:     return Color(red: 0.85, green: 0.60, blue: 0.15)
        }
    }
}

// MARK: - Pulsing dot

struct StatusDot: View {
    let status: SessionStatus
    @State private var pulsing = false

    var body: some View {
        ZStack {
            if status.isPulsing {
                Circle()
                    .fill(status.color.opacity(0.3))
                    .frame(width: 12, height: 12)
                    .scaleEffect(pulsing ? 1.6 : 1.0)
                    .opacity(pulsing ? 0 : 1)
                    .animation(.easeOut(duration: 1.2).repeatForever(autoreverses: false), value: pulsing)
            }
            Circle()
                .fill(status.color)
                .frame(width: 7, height: 7)
        }
        .onAppear { pulsing = status.isPulsing }
    }
}

// MARK: - Mode Badge

struct ModeBadge: View {
    let mode: String
    var body: some View {
        Text(mode.uppercased())
            .font(.system(size: 9, weight: .bold, design: .rounded))
            .foregroundColor(badgeColor)
            .padding(.horizontal, 5)
            .padding(.vertical, 2)
            .background(Capsule().fill(badgeColor.opacity(0.18)))
    }
    var badgeColor: Color {
        switch mode {
        case "plan": return .orange
        case "auto": return Color(red: 0.6, green: 0.4, blue: 1.0)
        default:     return Color.white.opacity(0.4)
        }
    }
}

// MARK: - Agent Row (child subagent)

struct AgentRowView: View {
    let agent: AgentSession
    let isLast: Bool

    var body: some View {
        HStack(spacing: 6) {
            Text(isLast ? "└" : "├")
                .font(.system(size: 10, design: .monospaced))
                .foregroundColor(.white.opacity(0.20))
                .frame(width: 8, alignment: .leading)
            StatusDot(status: agent.status)
            Text(agent.agentType)
                .font(.system(size: 11, weight: .medium))
                .foregroundColor(.white.opacity(0.70))
            if let lastTool = agent.recentTools.last {
                Text("·")
                    .font(.system(size: 10))
                    .foregroundColor(.white.opacity(0.20))
                Text(lastTool.displayLabel)
                    .font(.system(size: 10))
                    .foregroundColor(.white.opacity(0.40))
                    .lineLimit(1)
                    .truncationMode(.tail)
            }
            Spacer(minLength: 4)
            if agent.usage.contextTokens > 0 {
                HStack(spacing: 2) {
                    Image(systemName: "arrow.down")
                        .font(.system(size: 8, weight: .medium))
                        .foregroundColor(.white.opacity(0.25))
                    Text(agent.usage.formattedContext)
                        .font(.system(size: 10, design: .monospaced))
                        .foregroundColor(.white.opacity(0.35))
                }
            }
        }
        .padding(.leading, 18)
        .padding(.trailing, 14)
        .padding(.vertical, 2)
    }
}

// MARK: - Session Row

struct SessionRowView: View {
    let session: ClaudeSession
    @State private var isExpanded: Bool
    @State private var agentsExpanded: Bool = true
    @AppStorage("hideAgents") private var hideAgents: Bool = true
    // Tracks lastActivity at dismiss time — resets automatically for new questions
    @State private var dismissedActivity: Date? = nil

    init(session: ClaudeSession) {
        self.session = session
        _isExpanded = State(initialValue: session.status != .idle)
    }

    private var isNeedingInput: Bool {
        session.isWaitingForUser ||
        // Tool requested but no result for 30s+ → permission prompt
        (session.lastAssistantHadToolUse && session.status != .live) ||
        // Tool result received but no response yet in 30s–3min → AskUserQuestion blocking JSONL writes
        (!session.isWaitingForUser && !session.lastAssistantHadToolUse && session.status == .active)
    }

    private var showQuestion: Bool {
        isNeedingInput && dismissedActivity != session.lastActivity
    }

    var body: some View {
        HStack(spacing: 0) {
            // Orange left accent bar when waiting for input
            if showQuestion {
                Color.orange
                    .frame(width: 3)
                    .transition(.opacity)
            }

            VStack(alignment: .leading, spacing: 0) {

                // ── Row 1: tappable header ─────────────────────────────────────
                Button {
                    withAnimation(.easeInOut(duration: 0.18)) { isExpanded.toggle() }
                } label: {
                    HStack(spacing: 7) {
                        StatusDot(status: session.status)
                        if isNeedingInput {
                            Image(systemName: "hand.raised.fill")
                                .font(.system(size: 10))
                                .foregroundColor(.orange)
                                .symbolEffect(.pulse)
                        }
                        Text(session.projectName)
                            .font(.system(size: 13, weight: .bold))
                            .foregroundColor(.white)
                            .lineLimit(1)
                        if session.mode != "normal" { ModeBadge(mode: session.mode) }
                        if session.hasSubagents {
                            Image(systemName: "person.2.fill")
                                .font(.system(size: 9))
                                .foregroundColor(Color(red: 0.6, green: 0.4, blue: 1.0))
                        }
                        Spacer(minLength: 0)
                        if session.usage.contextTokens > 0 {
                            HStack(spacing: 3) {
                                Image(systemName: "arrow.down")
                                    .font(.system(size: 9, weight: .medium))
                                    .foregroundColor(.white.opacity(0.45))
                                Text("\(session.usage.formattedContext) tokens")
                                    .font(.system(size: 11, weight: .medium, design: .monospaced))
                                    .foregroundColor(.white.opacity(0.75))
                            }
                        }
                        Image(systemName: isExpanded ? "chevron.up" : "chevron.down")
                            .font(.system(size: 9, weight: .semibold))
                            .foregroundColor(.white.opacity(0.30))
                    }
                    .padding(.horizontal, 14)
                    .padding(.top, 12)
                    .padding(.bottom, 6)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)

                // ── Collapsible detail ─────────────────────────────────────────
                if isExpanded {

                    // ── Pending question strip ────────────────────────────────
                    if showQuestion, let q = session.pendingQuestion ?? session.lastAssistantText {
                        HStack(spacing: 8) {
                            Text(q)
                                .font(.system(size: 11))
                                .foregroundColor(.white.opacity(0.75))
                                .lineLimit(3)
                                .fixedSize(horizontal: false, vertical: true)
                            Spacer(minLength: 8)
                            Button {
                                withAnimation(.easeInOut(duration: 0.2)) {
                                    dismissedActivity = session.lastActivity
                                }
                            } label: {
                                Image(systemName: "xmark")
                                    .font(.system(size: 9, weight: .semibold))
                                    .foregroundColor(.white.opacity(0.3))
                                    .padding(6)
                                    .contentShape(Rectangle())
                            }
                            .buttonStyle(.plain)
                        }
                        .padding(.leading, 14)
                        .padding(.trailing, 6)
                        .padding(.bottom, 8)
                        .transition(.opacity.combined(with: .move(edge: .top)))
                    }

                    // ── Row 2: model + status + ring + elapsed time ───────────
                    HStack(spacing: 0) {
                        VStack(alignment: .leading, spacing: 3) {
                            if let model = session.model {
                                Text(shortModel(model))
                                    .font(.system(size: 11, design: .monospaced))
                                    .foregroundColor(.white.opacity(0.45))
                            }
                            Text(session.status.label)
                                .font(.system(size: 11))
                                .foregroundColor(session.status.color.opacity(0.9))
                        }
                        Spacer(minLength: 8)
                        if session.usage.contextTokens > 0 {
                            ContextRing(fraction: session.usage.contextFraction)
                        }
                        Spacer(minLength: 8)
                        Text(session.timeSince)
                            .font(.system(size: 11, design: .monospaced))
                            .foregroundColor(.white.opacity(0.40))
                    }
                    .padding(.horizontal, 14)
                    .padding(.bottom, session.recentTools.isEmpty ? 12 : 8)

                    // ── Tools list ────────────────────────────────────────────
                    if !session.recentTools.isEmpty {
                        VStack(alignment: .leading, spacing: 0) {
                            Text("TOOLS")
                                .font(.system(size: 9, weight: .semibold))
                                .foregroundColor(.white.opacity(0.25))
                                .padding(.horizontal, 14)
                                .padding(.bottom, 5)

                            ForEach(session.recentTools) { tool in
                                HStack(spacing: 7) {
                                    Image(systemName: "checkmark")
                                        .font(.system(size: 9, weight: .semibold))
                                        .foregroundColor(.white.opacity(0.30))
                                        .frame(width: 12)
                                    Text(tool.displayLabel)
                                        .font(.system(size: 11))
                                        .foregroundColor(.white.opacity(0.55))
                                        .lineLimit(1)
                                        .truncationMode(.tail)
                                }
                                .padding(.horizontal, 14)
                                .padding(.vertical, 2)
                            }
                        }
                        .padding(.bottom, session.childAgents.isEmpty ? 12 : 8)
                    }

                    // ── Agents tree ───────────────────────────────────────────
                    if !hideAgents && !session.childAgents.isEmpty {
                        VStack(alignment: .leading, spacing: 0) {
                            Button {
                                withAnimation(.easeInOut(duration: 0.18)) { agentsExpanded.toggle() }
                            } label: {
                                HStack(spacing: 5) {
                                    Text("AGENTS")
                                        .font(.system(size: 9, weight: .semibold))
                                        .foregroundColor(.white.opacity(0.25))
                                    Text("(\(session.childAgents.count))")
                                        .font(.system(size: 9, weight: .semibold, design: .monospaced))
                                        .foregroundColor(Color(red: 0.6, green: 0.4, blue: 1.0).opacity(0.7))
                                    Spacer(minLength: 0)
                                    Image(systemName: agentsExpanded ? "chevron.up" : "chevron.down")
                                        .font(.system(size: 9, weight: .semibold))
                                        .foregroundColor(.white.opacity(0.40))
                                }
                                .padding(.horizontal, 14)
                                .contentShape(Rectangle())
                            }
                            .buttonStyle(.plain)
                            .padding(.bottom, agentsExpanded ? 4 : 0)

                            if agentsExpanded {
                                ForEach(Array(session.childAgents.enumerated()), id: \.element.id) { idx, agent in
                                    AgentRowView(agent: agent, isLast: idx == session.childAgents.count - 1)
                                }
                            }
                        }
                        .padding(.bottom, 12)
                    }
                }
            }
        }
        .animation(.easeInOut(duration: 0.2), value: showQuestion)
        .onChange(of: session.status) { _, newStatus in
            if newStatus == .idle {
                withAnimation(.easeInOut(duration: 0.18)) { isExpanded = false }
            }
        }
    }

    private func shortModel(_ m: String) -> String {
        let parts = m.split(separator: "-")
        if parts.count > 4 && parts.last?.count == 8 {
            return parts.dropLast().joined(separator: "-")
        }
        return m
    }
}
