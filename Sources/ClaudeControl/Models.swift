import Foundation
import SwiftUI

// MARK: - Session Status

enum SessionStatus: Sendable {
    case live    // < 30s   – tokens streaming right now
    case active  // < 3min  – just finished a turn
    case recent  // < 15min – still warm
    case idle    // ≥ 15min

    var label: String {
        switch self {
        case .live:   return "Live"
        case .active: return "Active"
        case .recent: return "Recent"
        case .idle:   return "Idle"
        }
    }

    var color: Color {
        switch self {
        case .live:   return Color(red: 0.18, green: 0.95, blue: 0.42)
        case .active: return Color(red: 0.40, green: 0.80, blue: 1.00)
        case .recent: return Color(red: 1.00, green: 0.65, blue: 0.20)
        case .idle:   return Color(white: 0.40)
        }
    }

    var isPulsing: Bool { self == .live || self == .active }

    static func from(modDate: Date, now: Date) -> SessionStatus {
        let age = now.timeIntervalSince(modDate)
        switch age {
        case ..<30:  return .live
        case ..<180: return .active
        case ..<900: return .recent
        default:     return .idle
        }
    }
}

// MARK: - Token Usage

struct TokenUsage: Sendable {
    var lastInput: Int = 0
    var lastCacheRead: Int = 0
    var totalOutput: Int = 0
    var totalCacheWrite: Int = 0

    var contextTokens: Int { lastInput + lastCacheRead }

    static let contextWindowSize = 200_000

    var contextFraction: Double {
        min(1.0, Double(contextTokens) / Double(Self.contextWindowSize))
    }

    var formattedOutput: String { format(totalOutput) }
    var formattedContext: String { format(contextTokens) }

    private func format(_ t: Int) -> String {
        if t >= 1_000_000 { return String(format: "%.1fM", Double(t) / 1_000_000) }
        if t >= 1_000     { return String(format: "%.1fk", Double(t) / 1_000) }
        return "\(t)"
    }
}

// MARK: - Recent Tool

struct RecentTool: Sendable, Identifiable {
    let id: UUID = UUID()
    let name: String
    let displayLabel: String

    var icon: String {
        switch name {
        case _ where name.lowercased().contains("bash"):    return "terminal"
        case _ where name.lowercased().contains("read"):    return "doc.text"
        case _ where name.lowercased().contains("edit"):    return "pencil"
        case _ where name.lowercased().contains("write"):   return "square.and.pencil"
        case _ where name.lowercased().contains("search"):  return "magnifyingglass"
        case _ where name.lowercased().contains("web"):     return "globe"
        case _ where name.lowercased().contains("fetch"):   return "arrow.down.circle"
        case _ where name.lowercased().contains("agent"):   return "person.2"
        case _ where name.lowercased().contains("task"):    return "list.bullet"
        case "AskUserQuestion":                             return "questionmark.circle"
        default:                                            return "wrench"
        }
    }

    static func make(name: String, input: [String: Any]) -> RecentTool {
        let label: String
        switch name {
        case "Bash":
            let cmd = (input["command"] as? String ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
            label = "Running \(String(cmd.prefix(55)))"
        case "Read":
            let path = URL(fileURLWithPath: input["file_path"] as? String ?? "").lastPathComponent
            label = "Reading \(path)"
        case "Edit":
            let path = URL(fileURLWithPath: input["file_path"] as? String ?? "").lastPathComponent
            label = "Editing \(path)"
        case "Write":
            let path = URL(fileURLWithPath: input["file_path"] as? String ?? "").lastPathComponent
            label = "Writing \(path)"
        case "WebSearch":
            let q = String((input["query"] as? String ?? "").prefix(40))
            label = "Searching \(q)"
        case "WebFetch":
            let url = input["url"] as? String ?? ""
            let host = URL(string: url)?.host ?? url
            label = "Fetching \(host)"
        case "Agent":
            label = "Spawning agent"
        case "AskUserQuestion":
            let q = String((input["question"] as? String ?? "").prefix(50))
            label = q.isEmpty ? "Asking you a question" : q
        default:
            label = name
        }
        return RecentTool(name: name, displayLabel: label)
    }
}

// MARK: - Agent Session (subagent child)

struct AgentSession: Identifiable, Sendable {
    let id: String          // hex agentId from filename
    let agentType: String   // attributionAgent (e.g. "Explore")
    let status: SessionStatus
    let lastActivity: Date
    let usage: TokenUsage
    let recentTools: [RecentTool]
    let model: String?

    var timeSince: String {
        let s = Int(Date().timeIntervalSince(lastActivity))
        if s < 60    { return "\(s)s" }
        if s < 3600  { return "\(s / 60)m \(s % 60)s" }
        return "\(s / 3600)h \((s % 3600) / 60)m"
    }
}

// MARK: - Usage Summary

struct UsageSummary: Sendable {
    var todayCost: Double = 0
    var monthCost: Double = 0
    var sevenDayAvgCost: Double = 0       // avg daily cost over last 7 days with data
    var todayMessages: Int = 0
    var todaySessions: Int = 0
    var todayToolCalls: Int = 0
    var sevenDayMessages: Int = 0
    var sevenDayToolCalls: Int = 0
    var sevenDaySessions: Int = 0
    var activityFromLiveScan: Bool = false  // true when populated from JSONL scan (stats-cache stale)
}

// MARK: - Claude Session

struct ClaudeSession: Identifiable, Sendable {
    let id: String
    let projectDirName: String
    let aiTitle: String?
    let lastPrompt: String?
    let mode: String
    let status: SessionStatus
    let lastActivity: Date
    let sessionStart: Date?
    let lastTool: String?
    let model: String?
    let usage: TokenUsage
    let hasSubagents: Bool
    let recentTools: [RecentTool]
    let isWaitingForUser: Bool
    let pendingQuestion: String?
    let lastAssistantText: String?
    let lastAssistantHadToolUse: Bool
    let childAgents: [AgentSession]

    // MARK: Derived helpers

    var projectName: String {
        projectDirName
            .split(separator: "-")
            .dropFirst(4)
            .joined(separator: "-")
            .ifEmpty(projectDirName.split(separator: "-").last.map(String.init) ?? projectDirName)
    }

    var displayTitle: String {
        if let t = aiTitle, !t.isEmpty { return t }
        if let p = lastPrompt, !p.isEmpty { return String(p.prefix(70)) }
        return "Claude Code"
    }

    var timeSince: String {
        let s = Int(Date().timeIntervalSince(lastActivity))
        if s < 60    { return "\(s)s" }
        if s < 3600  { return "\(s / 60)m \(s % 60)s" }
        return "\(s / 3600)h \((s % 3600) / 60)m"
    }

    var toolIcon: String {
        guard let t = lastTool else { return "wrench" }
        switch t {
        case _ where t.lowercased().contains("bash"):   return "terminal"
        case _ where t.lowercased().contains("read"):   return "doc.text"
        case _ where t.lowercased().contains("edit"):   return "pencil"
        case _ where t.lowercased().contains("write"):  return "square.and.pencil"
        case _ where t.lowercased().contains("search"): return "magnifyingglass"
        case _ where t.lowercased().contains("web"):    return "globe"
        case _ where t.lowercased().contains("agent"):  return "person.2"
        case _ where t.lowercased().contains("fetch"):  return "arrow.down.circle"
        case _ where t.lowercased().contains("task"):   return "list.bullet"
        default: return "wrench"
        }
    }
}

// MARK: - Helpers

extension String {
    func ifEmpty(_ fallback: String) -> String { isEmpty ? fallback : self }
}
