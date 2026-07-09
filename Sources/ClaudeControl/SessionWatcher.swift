import Foundation
import AppKit
import Combine

// MARK: - Live Activity (fallback stats from JSONL when stats-cache is stale)

private struct LiveActivity: Sendable {
    var todayMessages: Int = 0
    var todaySessions: Int = 0
    var todayToolCalls: Int = 0
    var sevenDayMessages: Int = 0
    var sevenDaySessions: Int = 0
    var sevenDayToolCalls: Int = 0
}

// MARK: - Session Cache Entry

private struct CacheEntry: Sendable {
    let session: ClaudeSession
    let modDate: Date
    let maxSubagentModDate: Date
}

// MARK: - Cost Entry (statusline-costs.jsonl)

private struct CostEntry: Sendable {
    let sessionId: String
    let date: String       // "YYYY-MM-DD"
    let month: String      // "YYYY-MM"
    let monthCost: Double  // net cost for this day = cost_usd − cost_at_day_start
}

// MARK: - Watcher

@MainActor
final class SessionWatcher: ObservableObject {
    @Published private(set) var sessions: [ClaudeSession] = []
    @Published var notificationsAuthorized: Bool = false
    /// All sessions in the 2-hour cache window (including idle). Shown in the panel.
    @Published private(set) var activeSessions: [ClaudeSession] = []
    /// Only non-idle sessions, used for the menu-bar badge count.
    @Published private(set) var nonIdleSessions: [ClaudeSession] = []
    @Published private(set) var usageSummary = UsageSummary()

    var notificationManager: NotificationManager?

    private var timer: Timer?
    private var cache: [URL: CacheEntry] = [:]
    private var notifiedWaitingStates: [String: Date] = [:]   // sessionId → lastActivity when notified

    // Live activity scan (fallback when stats-cache.json is stale)
    private var liveActivityScanDate: String = ""
    private var cachedLiveActivity: LiveActivity = LiveActivity()

    nonisolated private static let projectsDir = URL(fileURLWithPath: NSHomeDirectory())
        .appendingPathComponent(".claude/projects")
    nonisolated private static let costsFile = URL(fileURLWithPath: NSHomeDirectory())
        .appendingPathComponent(".claude/statusline-costs.jsonl")
    nonisolated private static let statsFile = URL(fileURLWithPath: NSHomeDirectory())
        .appendingPathComponent(".claude/stats-cache.json")

    // MARK: - Lifecycle

    func start() {
        poll()
        timer = Timer.scheduledTimer(withTimeInterval: 2.0, repeats: true) { [weak self] _ in
            Task { @MainActor [weak self] in self?.poll() }
        }
    }

    func stop() {
        timer?.invalidate()
        timer = nil
    }

    func refreshUsageNow() {
        Task.detached(priority: .background) { [weak self] in
            let summary = Self.computeUsage()
            await MainActor.run { [weak self] in self?.usageSummary = summary }
        }
    }

    // MARK: - Poll

    private func poll() {
        let snapshot = cache
        let projectsURL = Self.projectsDir
        let todayStr = Self.isoDateStr(Date())
        let needsActivityScan = liveActivityScanDate != todayStr
        let liveActivity = cachedLiveActivity

        Task.detached(priority: .userInitiated) { [weak self] in
            let result = Self.refresh(snapshot: snapshot, projectsDir: projectsURL)
            var summary = Self.computeUsage()

            // Kick off live JSONL scan once per day when stats-cache is stale
            var freshActivity: LiveActivity? = nil
            if needsActivityScan && summary.todayMessages == 0 && summary.sevenDayMessages == 0 {
                freshActivity = Self.scanLiveActivity(projectsDir: projectsURL)
            }

            // Merge live activity into summary when stats-cache has no data
            let activity = freshActivity ?? liveActivity
            if summary.todayMessages == 0 && summary.sevenDayMessages == 0 {
                summary.todayMessages    = activity.todayMessages
                summary.todaySessions    = activity.todaySessions
                summary.todayToolCalls   = activity.todayToolCalls
                summary.sevenDayMessages = activity.sevenDayMessages
                summary.sevenDaySessions = activity.sevenDaySessions
                summary.sevenDayToolCalls = activity.sevenDayToolCalls
                summary.activityFromLiveScan = true
            }

            // Bind vars to lets before crossing into MainActor to silence concurrency warnings
            let finalSummary = summary
            let finalActivity = freshActivity

            await MainActor.run { [weak self] in
                guard let self else { return }
                self.cache = result.newCache
                let all = result.sessions.sorted { $0.lastActivity > $1.lastActivity }
                self.sessions = all
                self.activeSessions = all
                self.nonIdleSessions = all.filter { $0.status != .idle }
                self.usageSummary = finalSummary
                if let fa = finalActivity {
                    self.cachedLiveActivity = fa
                    self.liveActivityScanDate = todayStr
                }
                self.fireNotificationsIfNeeded(for: all)
            }
        }
    }

    private func fireNotificationsIfNeeded(for sessions: [ClaudeSession]) {
        guard let nm = notificationManager else { return }
        for session in sessions {
            if session.isWaitingForUser {
                if notifiedWaitingStates[session.id] == nil {
                    notifiedWaitingStates[session.id] = session.lastActivity
                    nm.send(
                        title: "\(session.projectName) – needs your input",
                        body: session.pendingQuestion ?? session.displayTitle,
                        identifier: "cc-ask-\(session.id)"
                    )
                }
            } else {
                // Clear when live (Claude processing) or user has responded
                notifiedWaitingStates.removeValue(forKey: session.id)
            }
        }
    }

    // MARK: - Background parsing

    private struct RefreshResult: Sendable {
        let sessions: [ClaudeSession]
        let newCache: [URL: CacheEntry]
    }

    private nonisolated static func refresh(snapshot: [URL: CacheEntry], projectsDir: URL) -> RefreshResult {
        let fm = FileManager.default
        let now = Date()
        var newCache = snapshot

        newCache = newCache.filter { now.timeIntervalSince($0.value.modDate) < 7200 }

        guard let projects = try? fm.contentsOfDirectory(
            at: projectsDir,
            includingPropertiesForKeys: [.isDirectoryKey]
        ) else {
            return RefreshResult(sessions: Array(newCache.values.map(\.session)), newCache: newCache)
        }

        for projectDir in projects {
            guard (try? projectDir.resourceValues(forKeys: [.isDirectoryKey]).isDirectory) == true else { continue }

            guard let files = try? fm.contentsOfDirectory(
                at: projectDir,
                includingPropertiesForKeys: [.contentModificationDateKey]
            ) else { continue }

            for file in files where file.pathExtension == "jsonl" {
                let attrs = try? fm.attributesOfItem(atPath: file.path)
                let modDate = attrs?[.modificationDate] as? Date ?? .distantPast
                let age = now.timeIntervalSince(modDate)

                if age > 7200 {
                    newCache.removeValue(forKey: file)
                    continue
                }

                let sessionId = file.deletingPathExtension().lastPathComponent
                let currentSubagentDate = latestSubagentModDate(sessionId: sessionId, projectDir: projectDir, fm: fm)

                if let entry = newCache[file], entry.modDate == modDate,
                   currentSubagentDate <= entry.maxSubagentModDate {
                    let newStatus = SessionStatus.from(modDate: modDate, now: now)
                    if entry.session.status != newStatus {
                        let updated = rebuildStatus(entry.session, status: newStatus)
                        newCache[file] = CacheEntry(session: updated, modDate: modDate, maxSubagentModDate: entry.maxSubagentModDate)
                    }
                    continue
                }

                let childAgents = loadChildAgents(sessionId: sessionId, projectDir: projectDir, fm: fm, now: now)
                if let session = parseFile(file, projectDirName: projectDir.lastPathComponent, modDate: modDate, now: now, childAgents: childAgents) {
                    newCache[file] = CacheEntry(session: session, modDate: modDate, maxSubagentModDate: currentSubagentDate)
                }
            }
        }

        return RefreshResult(sessions: newCache.values.map(\.session), newCache: newCache)
    }

    private nonisolated static func rebuildStatus(_ s: ClaudeSession, status: SessionStatus) -> ClaudeSession {
        ClaudeSession(
            id: s.id, projectDirName: s.projectDirName,
            aiTitle: s.aiTitle, lastPrompt: s.lastPrompt,
            mode: s.mode, status: status, lastActivity: s.lastActivity,
            sessionStart: s.sessionStart,
            lastTool: s.lastTool, model: s.model, usage: s.usage, hasSubagents: s.hasSubagents,
            recentTools: s.recentTools, isWaitingForUser: s.isWaitingForUser,
            pendingQuestion: s.pendingQuestion,
            lastAssistantText: s.lastAssistantText,
            lastAssistantHadToolUse: s.lastAssistantHadToolUse,
            childAgents: s.childAgents
        )
    }

    // MARK: - Subagent helpers

    private nonisolated static func latestSubagentModDate(sessionId: String, projectDir: URL, fm: FileManager) -> Date {
        let subDir = projectDir.appendingPathComponent(sessionId).appendingPathComponent("subagents")
        return enumerateAgentFiles(in: subDir, fm: fm).map(\.modDate).max() ?? .distantPast
    }

    private nonisolated static func loadChildAgents(sessionId: String, projectDir: URL, fm: FileManager, now: Date) -> [AgentSession] {
        let subDir = projectDir.appendingPathComponent(sessionId).appendingPathComponent("subagents")
        return enumerateAgentFiles(in: subDir, fm: fm)
            .compactMap { parseAgentFile($0.url, modDate: $0.modDate, now: now) }
            .sorted { $0.lastActivity > $1.lastActivity }
    }

    // Enumerate all agent-*.jsonl files and their mod dates under a subagents dir (up to 3 levels deep).
    // Both latestSubagentModDate and loadChildAgents use this so cache invalidation and file loading
    // always operate on the same set of files.
    private nonisolated static func enumerateAgentFiles(in dir: URL, fm: FileManager) -> [(url: URL, modDate: Date)] {
        guard let items = try? fm.contentsOfDirectory(at: dir, includingPropertiesForKeys: [.isDirectoryKey]) else {
            return []
        }
        var result: [(url: URL, modDate: Date)] = []

        func collect(_ url: URL) {
            guard url.pathExtension == "jsonl", url.lastPathComponent.hasPrefix("agent-"),
                  let d = (try? fm.attributesOfItem(atPath: url.path))?[.modificationDate] as? Date else { return }
            result.append((url: url, modDate: d))
        }

        for item in items {
            let isDir = (try? item.resourceValues(forKeys: [.isDirectoryKey]).isDirectory) == true
            if isDir {
                guard let mid = try? fm.contentsOfDirectory(at: item, includingPropertiesForKeys: [.isDirectoryKey]) else { continue }
                for midItem in mid {
                    let midIsDir = (try? midItem.resourceValues(forKeys: [.isDirectoryKey]).isDirectory) == true
                    if midIsDir {
                        if let deep = try? fm.contentsOfDirectory(at: midItem, includingPropertiesForKeys: nil) {
                            deep.forEach { collect($0) }
                        }
                    } else {
                        collect(midItem)
                    }
                }
            } else {
                collect(item)
            }
        }
        return result
    }

    private nonisolated static func parseAgentFile(_ url: URL, modDate: Date, now: Date) -> AgentSession? {
        guard let data = try? Data(contentsOf: url),
              let text = String(data: data, encoding: .utf8) else { return nil }

        let filename = url.deletingPathExtension().lastPathComponent
        let agentId = filename.hasPrefix("agent-") ? String(filename.dropFirst(6)) : filename

        var agentType = "Agent"
        var model: String?
        var usage = TokenUsage()
        var allToolCalls: [RecentTool] = []

        for line in text.utf8.split(separator: UInt8(ascii: "\n"), omittingEmptySubsequences: true) {
            guard let lineStr = String(bytes: line, encoding: .utf8),
                  let lineData = lineStr.data(using: .utf8),
                  let obj = try? JSONSerialization.jsonObject(with: lineData) as? [String: Any] else { continue }

            if let attr = obj["attributionAgent"] as? String, !attr.isEmpty {
                agentType = attr
            }

            guard obj["type"] as? String == "assistant",
                  let msg = obj["message"] as? [String: Any] else { continue }

            if let m = msg["model"] as? String, !m.hasPrefix("<") { model = m }
            if let u = msg["usage"] as? [String: Any] {
                usage.lastInput      = (u["input_tokens"] as? Int) ?? 0
                usage.lastCacheRead  = (u["cache_read_input_tokens"] as? Int) ?? 0
                usage.totalOutput    += (u["output_tokens"] as? Int) ?? 0
                usage.totalCacheWrite += (u["cache_creation_input_tokens"] as? Int) ?? 0
            }
            if let content = msg["content"] as? [[String: Any]] {
                for item in content {
                    guard item["type"] as? String == "tool_use",
                          let name = item["name"] as? String else { continue }
                    allToolCalls.append(RecentTool.make(name: name, input: item["input"] as? [String: Any] ?? [:]))
                }
            }
        }

        return AgentSession(
            id: agentId,
            agentType: agentType,
            status: .from(modDate: modDate, now: now),
            lastActivity: modDate,
            usage: usage,
            recentTools: Array(allToolCalls.suffix(3)),
            model: model
        )
    }

    // MARK: - JSONL Parsing

    private nonisolated static func parseFile(_ url: URL, projectDirName: String, modDate: Date, now: Date, childAgents: [AgentSession] = []) -> ClaudeSession? {
        guard let data = try? Data(contentsOf: url),
              let text = String(data: data, encoding: .utf8) else { return nil }

        let id = url.deletingPathExtension().lastPathComponent
        var aiTitle: String?
        var lastPrompt: String?
        var mode = "normal"
        var lastTool: String?
        var model: String?
        var usage = TokenUsage()
        var hasSubagents = false
        var allToolCalls: [RecentTool] = []
        var lastConversationEntryWasAssistant = false
        var lastAssistantHadToolUse = false
        var pendingQuestion: String?
        var lastAssistantText: String?
        var sessionStart: Date?

        let isoFormatter = ISO8601DateFormatter()
        isoFormatter.formatOptions = [.withInternetDateTime, .withFractionalSeconds]

        for line in text.utf8.split(separator: UInt8(ascii: "\n"), omittingEmptySubsequences: true) {
            guard let lineStr = String(bytes: line, encoding: .utf8),
                  let lineData = lineStr.data(using: .utf8),
                  let obj = try? JSONSerialization.jsonObject(with: lineData) as? [String: Any] else { continue }

            // Capture session start from first timestamped event
            if sessionStart == nil, let ts = obj["timestamp"] as? String {
                sessionStart = isoFormatter.date(from: ts)
            }

            switch obj["type"] as? String ?? "" {
            case "ai-title":
                aiTitle = obj["aiTitle"] as? String

            case "last-prompt":
                lastPrompt = obj["lastPrompt"] as? String

            case "mode":
                mode = obj["mode"] as? String ?? "normal"

            case "queue-operation":
                if obj["operation"] as? String == "enqueue" { hasSubagents = true }

            case "user":
                lastConversationEntryWasAssistant = false
                lastAssistantHadToolUse = false

            case "assistant":
                guard let msg = obj["message"] as? [String: Any] else { continue }
                if let m = msg["model"] as? String, !m.hasPrefix("<") { model = m }
                if let u = msg["usage"] as? [String: Any] {
                    usage.lastInput     = (u["input_tokens"] as? Int) ?? 0
                    usage.lastCacheRead = (u["cache_read_input_tokens"] as? Int) ?? 0
                    usage.totalOutput   += (u["output_tokens"] as? Int) ?? 0
                    usage.totalCacheWrite += (u["cache_creation_input_tokens"] as? Int) ?? 0
                }
                var hadToolUse = false
                var assistantTextParts: [String] = []
                if let content = msg["content"] as? [[String: Any]] {
                    for item in content {
                        if item["type"] as? String == "text", let t = item["text"] as? String, !t.isEmpty {
                            assistantTextParts.append(t)
                        }
                        guard item["type"] as? String == "tool_use",
                              let name = item["name"] as? String else { continue }
                        hadToolUse = true
                        let input = item["input"] as? [String: Any] ?? [:]
                        allToolCalls.append(RecentTool.make(name: name, input: input))
                        lastTool = name
                        if name == "AskUserQuestion" {
                            pendingQuestion = input["question"] as? String
                        }
                    }
                }
                lastAssistantHadToolUse = hadToolUse
                lastAssistantText = assistantTextParts.isEmpty ? nil : assistantTextParts.joined(separator: " ")
                lastConversationEntryWasAssistant = true

            default: break
            }
        }

        // If agents are more recent than the parent, use their most recent activity
        // (parent JSONL stops updating while a Workflow/Agent runs)
        let latestAgentActivity = childAgents.map(\.lastActivity).max()
        let effectiveActivity = latestAgentActivity.map { max(modDate, $0) } ?? modDate

        return ClaudeSession(
            id: id,
            projectDirName: projectDirName,
            aiTitle: aiTitle,
            lastPrompt: lastPrompt,
            mode: mode,
            status: .from(modDate: effectiveActivity, now: now),
            lastActivity: effectiveActivity,
            sessionStart: sessionStart,
            lastTool: lastTool,
            model: model,
            usage: usage,
            hasSubagents: hasSubagents || !childAgents.isEmpty,
            recentTools: Array(allToolCalls.suffix(6)),
            isWaitingForUser: lastConversationEntryWasAssistant && !lastAssistantHadToolUse,
            pendingQuestion: (lastConversationEntryWasAssistant && !lastAssistantHadToolUse) ? pendingQuestion : nil,
            lastAssistantText: (lastConversationEntryWasAssistant && !lastAssistantHadToolUse) ? lastAssistantText : nil,
            lastAssistantHadToolUse: lastAssistantHadToolUse,
            childAgents: childAgents
        )
    }

    // MARK: - Usage computation

    private nonisolated static func computeUsage() -> UsageSummary {
        var summary = UsageSummary()

        let cal = Calendar.current
        let now = Date()
        let todayStr = isoDateStr(now)
        let currentMonthStr = String(todayStr.prefix(7))  // "YYYY-MM"

        // ── Cost data from statusline-costs.jsonl ────────────────────────
        if let data = try? Data(contentsOf: costsFile),
           let text = String(data: data, encoding: .utf8) {

            // Key: "sessionId|date" → latest month_cost for that day
            var dailyCosts: [String: Double] = [:]

            for line in text.utf8.split(separator: UInt8(ascii: "\n"), omittingEmptySubsequences: true) {
                guard let lineStr = String(bytes: line, encoding: .utf8),
                      let lineData = lineStr.data(using: .utf8),
                      let obj = try? JSONSerialization.jsonObject(with: lineData) as? [String: Any],
                      let sid = obj["session_id"] as? String,
                      let date = obj["date"] as? String,
                      let monthCost = obj["month_cost"] as? Double else { continue }

                dailyCosts["\(sid)|\(date)"] = monthCost   // overwrite → keep latest
            }

            var monthlyCostDays: [String: Double] = [:]  // "YYYY-MM" → total cost

            for (key, cost) in dailyCosts {
                let parts = key.split(separator: "|", maxSplits: 1)
                guard parts.count == 2 else { continue }
                let date = String(parts[1])
                let month = String(date.prefix(7))

                if date == todayStr { summary.todayCost += cost }
                monthlyCostDays[month, default: 0] += cost
            }

            summary.monthCost = monthlyCostDays[currentMonthStr] ?? 0

            // 7-day average: sum costs for last 7 days, divide by days that have data
            var sevenDayCost = 0.0
            var activeDays = 0
            for dayOffset in 0..<7 {
                guard let day = cal.date(byAdding: .day, value: -dayOffset, to: now) else { continue }
                let dayStr = isoDateStr(day)
                let dayCost = dailyCosts.filter { $0.key.hasSuffix("|\(dayStr)") }.values.reduce(0, +)
                if dayCost > 0 { sevenDayCost += dayCost; activeDays += 1 }
            }
            summary.sevenDayAvgCost = activeDays > 0 ? sevenDayCost / Double(activeDays) : 0
        }

        // ── Activity stats from stats-cache.json ─────────────────────────
        if let data = try? Data(contentsOf: statsFile),
           let obj = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
           let daily = obj["dailyActivity"] as? [[String: Any]] {

            for entry in daily {
                guard let date = entry["date"] as? String else { continue }
                let msgs = entry["messageCount"] as? Int ?? 0
                let sess = entry["sessionCount"] as? Int ?? 0
                let tools = entry["toolCallCount"] as? Int ?? 0

                if date == todayStr {
                    summary.todayMessages = msgs
                    summary.todaySessions = sess
                }

                // Check if within last 7 days
                if let entryDate = dateFromISOString(date),
                   cal.dateComponents([.day], from: entryDate, to: now).day ?? 8 <= 6 {
                    summary.sevenDayMessages += msgs
                    summary.sevenDayToolCalls += tools
                    summary.sevenDaySessions += sess
                }
            }
        }

        return summary
    }

    // MARK: - Live Activity Scanner (fallback when stats-cache.json is stale)

    private nonisolated static func scanLiveActivity(projectsDir: URL) -> LiveActivity {
        let fm = FileManager.default
        let now = Date()
        let cal = Calendar.current
        let todayStr = isoDateStr(now)
        var result = LiveActivity()

        guard let projects = try? fm.contentsOfDirectory(
            at: projectsDir,
            includingPropertiesForKeys: [.isDirectoryKey]
        ) else { return result }

        for project in projects {
            guard (try? project.resourceValues(forKeys: [.isDirectoryKey]).isDirectory) == true else { continue }
            guard let files = try? fm.contentsOfDirectory(
                at: project,
                includingPropertiesForKeys: [.contentModificationDateKey]
            ) else { continue }

            for file in files where file.pathExtension == "jsonl" {
                guard let attrs = try? fm.attributesOfItem(atPath: file.path),
                      let modDate = attrs[.modificationDate] as? Date else { continue }
                let ageDays = cal.dateComponents([.day], from: modDate, to: now).day ?? 99
                guard ageDays <= 7 else { continue }

                guard let data = try? Data(contentsOf: file),
                      let text = String(data: data, encoding: .utf8) else { continue }

                var fileMsgs = 0
                var fileTools = 0
                for line in text.split(separator: "\n", omittingEmptySubsequences: true) {
                    let s = String(line)
                    // Each JSONL line with "assistant" type = one message turn
                    guard s.contains("\"type\":\"assistant\"") || s.contains("\"type\": \"assistant\"") else { continue }
                    fileMsgs += 1
                    // Count tool_use blocks within the assistant turn
                    var search = s
                    while let range = search.range(of: "\"type\":\"tool_use\"") {
                        fileTools += 1
                        search = String(search[range.upperBound...])
                    }
                    // Handle space variant
                    search = s
                    while let range = search.range(of: "\"type\": \"tool_use\"") {
                        fileTools += 1
                        search = String(search[range.upperBound...])
                    }
                }

                let isToday = isoDateStr(modDate) == todayStr
                result.sevenDaySessions += 1
                result.sevenDayMessages += fileMsgs
                result.sevenDayToolCalls += fileTools
                if isToday {
                    result.todaySessions += 1
                    result.todayMessages += fileMsgs
                    result.todayToolCalls += fileTools
                }
            }
        }
        return result
    }

    private nonisolated static func isoDateStr(_ date: Date) -> String {
        let f = DateFormatter()
        f.dateFormat = "yyyy-MM-dd"
        f.timeZone = TimeZone.current
        return f.string(from: date)
    }

    private nonisolated static func dateFromISOString(_ s: String) -> Date? {
        let f = DateFormatter()
        f.dateFormat = "yyyy-MM-dd"
        f.timeZone = TimeZone.current
        return f.date(from: s)
    }
}
