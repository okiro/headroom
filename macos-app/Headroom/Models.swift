import Foundation

/// Utilisation read from the `anthropic-ratelimit-unified-*` response headers.
struct RateLimits: Codable, Equatable, Sendable {
    var status: String
    /// Nil when the plan has no 5-hour limit (Ultra): the API then sends no `5h-*` headers.
    var fiveHourUtil: Double?
    /// Epoch seconds at which the 5-hour window resets.
    var fiveHourReset: Double?
    var sevenDayUtil: Double
    /// Epoch seconds at which the 7-day window resets.
    var sevenDayReset: Double?
    var overageUtil: Double
    var fetchedAt: Date
}

/// Tokens summed from local JSONL entries inside one rate-limit window.
struct WindowTokens: Codable, Equatable, Sendable {
    var input = 0
    var output = 0
    var cacheRead = 0
    var cacheWrite = 0
    /// Input plus output tokens per model, most first.
    var models: [ModelTokens] = []

    var total: Int { input + output }
}

extension WindowTokens {
    /// Tolerates a dashboard cache written before `models` existed.
    init(from decoder: any Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        input = try container.decode(Int.self, forKey: .input)
        output = try container.decode(Int.self, forKey: .output)
        cacheRead = try container.decode(Int.self, forKey: .cacheRead)
        cacheWrite = try container.decode(Int.self, forKey: .cacheWrite)
        models = try container.decodeIfPresent([ModelTokens].self, forKey: .models) ?? []
    }
}

/// Input plus output tokens of one model, keyed by its display name ("Opus 5.5").
struct ModelTokens: Codable, Equatable, Identifiable, Sendable {
    var name: String
    var tokens: Int

    var id: String { name }
}

struct TimeWindow: Sendable {
    var start: Date
    var end: Date

    func contains(_ date: Date) -> Bool { date >= start && date <= end }
}

struct UsageTotals: Codable, Equatable, Sendable {
    var cost = 0.0
    var inputTokens = 0
    var outputTokens = 0
    var cacheRead = 0
    var cacheWrite = 0
    var sessions = 0
    var todayCost = 0.0
    var monthCost = 0.0
}

struct ProjectSummary: Codable, Equatable, Identifiable, Sendable {
    /// The encoded directory name under ~/.claude/projects.
    var id: String
    var name: String
    var cost: Double
    var firstSeen: Date?
    var lastSeen: Date?
    var totalTokens: Int
    /// Time spent working in the project; see `UsageStore.idleCutoff`.
    var activeSeconds = 0.0
}

extension ProjectSummary {
    /// Tolerates a dashboard cache written before `activeSeconds` existed.
    init(from decoder: any Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        id = try container.decode(String.self, forKey: .id)
        name = try container.decode(String.self, forKey: .name)
        cost = try container.decode(Double.self, forKey: .cost)
        firstSeen = try container.decodeIfPresent(Date.self, forKey: .firstSeen)
        lastSeen = try container.decodeIfPresent(Date.self, forKey: .lastSeen)
        totalTokens = try container.decode(Int.self, forKey: .totalTokens)
        activeSeconds = try container.decodeIfPresent(Double.self, forKey: .activeSeconds) ?? 0
    }
}

/// One local calendar day of spend, for the popover's bar chart.
struct DailySpend: Codable, Equatable, Identifiable, Sendable {
    /// Start of the day in the local time zone.
    var date: Date
    var cost: Double
    /// Input plus output tokens; nil for a day recorded before per-day detail was
    /// kept whose transcripts are gone.
    var tokens: Int?
    /// Spend per model, highest first; empty when not recorded.
    var models: [ModelSpend] = []

    var id: Date { date }
}

extension DailySpend {
    /// Tolerates a dashboard cache written before `tokens` and `models` existed.
    init(from decoder: any Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        date = try container.decode(Date.self, forKey: .date)
        cost = try container.decode(Double.self, forKey: .cost)
        tokens = try container.decodeIfPresent(Int.self, forKey: .tokens)
        models = try container.decodeIfPresent([ModelSpend].self, forKey: .models) ?? []
    }
}

/// All-time spend on one model, keyed by its display name ("Opus 5.5").
struct ModelSpend: Codable, Equatable, Identifiable, Sendable {
    var name: String
    var cost: Double

    var id: String { name }
}

struct UsageSummary: Codable, Equatable, Sendable {
    var totals = UsageTotals()
    var recentProjects: [ProjectSummary] = []
    var topProjects: [ProjectSummary] = []
    var mostTimeProjects: [ProjectSummary] = []
    /// Every project with any spend, of which the two lists show the first few.
    var projectCount = 0
    /// Every day from the first of the earliest month with usage through today,
    /// oldest first, today last; days without usage are zero.
    var dailySpend: [DailySpend] = []
    /// Highest spend first.
    var modelSpend: [ModelSpend] = []
}

extension UsageSummary {
    /// Tolerates a dashboard cache written before `projectCount`, `dailySpend`,
    /// `modelSpend` and `mostTimeProjects` existed.
    init(from decoder: any Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        totals = try container.decode(UsageTotals.self, forKey: .totals)
        recentProjects = try container.decode([ProjectSummary].self, forKey: .recentProjects)
        topProjects = try container.decode([ProjectSummary].self, forKey: .topProjects)
        mostTimeProjects = try container.decodeIfPresent([ProjectSummary].self, forKey: .mostTimeProjects) ?? []
        projectCount = try container.decodeIfPresent(Int.self, forKey: .projectCount) ?? 0
        dailySpend = try container.decodeIfPresent([DailySpend].self, forKey: .dailySpend) ?? []
        modelSpend = try container.decodeIfPresent([ModelSpend].self, forKey: .modelSpend) ?? []
    }
}
