import SwiftUI

struct PopoverView: View {
    let model: AppModel
    let updater: Updater
    let presentation: PopoverPresentation
    @State private var showsErrors = false
    @AppStorage("projectSort") private var projectSort = ProjectSort.recent
    @AppStorage("popoverTab") private var tab = Tab.spend

    private enum Tab: String {
        case spend, projects
    }

    enum ProjectSort: String {
        case recent, cost, time
    }

    var body: some View {
        content
            .frame(width: 320)
    }

    /// Re-renders `content` every second while the popover is shown, and never while
    /// it is closed. Only the text that depends on the time goes in here, so the rest
    /// of the popover renders only when the model changes.
    private func ticking(@ViewBuilder _ content: @escaping (Date) -> some View) -> some View {
        TimelineView(PopoverClock(isActive: presentation.isShown)) { context in
            content(context.date)
        }
    }

    private var content: some View {
        VStack(alignment: .leading, spacing: 0) {
            header
                .padding(.horizontal, 16)
                .padding(.vertical, 12)
            if let version = updater.pendingVersion {
                updateBanner(version: version)
                    .padding(.horizontal, 12)
                    .padding(.bottom, 10)
            }
            Divider()
            limits
                .padding(.horizontal, 16)
                .padding(.vertical, 14)
            Divider()
            tabs
            if !model.errors.isEmpty {
                Divider()
                errorList
                    .padding(.horizontal, 16)
                    .padding(.vertical, 8)
            }
            Divider()
            footer
                .padding(.horizontal, 10)
                .padding(.vertical, 6)
        }
    }

    // ─── Header ─────────────────────────────────────────────────────────────────

    private var header: some View {
        HStack(spacing: 10) {
            Image(nsImage: NSApp.applicationIconImage)
                .resizable()
                .frame(width: 30, height: 30)
            VStack(alignment: .leading, spacing: 1) {
                Text("Headroom")
                    .font(.headline)
                Text(model.plan.map { "Claude Code · \($0.capitalized) plan" } ?? "Claude Code usage")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            Spacer()
            if let status = connectionStatus {
                StatusPill(label: status.label, color: status.color)
            }
        }
    }

    /// nil while the first rate-limit request is still in flight.
    private var connectionStatus: (label: String, color: Color)? {
        if !model.isConnected { return ("Not connected", .gray) }
        if let limits = model.rateLimits { return (Self.statusLabel(limits.status), Self.statusColor(limits.status)) }
        if model.rateLimitError != nil { return ("Unavailable", .gray) }
        return nil
    }

    private static func statusLabel(_ status: String) -> String {
        switch status {
        case "allowed": "Within limits"
        case "allowed_warning": "Approaching limit"
        case "rejected": "Rate limited"
        default: status
        }
    }

    private static func statusColor(_ status: String) -> Color {
        switch status {
        case "allowed_warning": .orange
        case "rejected": .red
        default: .green
        }
    }

    // ─── Usage limits ───────────────────────────────────────────────────────────

    @ViewBuilder
    private var limits: some View {
        if model.isConnected, model.rateLimitError == nil, let limits = model.rateLimits {
            VStack(alignment: .leading, spacing: 10) {
                HStack {
                    sectionTitle(limits.fiveHourUtil == nil ? "7-day window" : "5-hour window")
                    Spacer()
                    ticking { now in peakHours(now: now) }
                }
                if let fiveHourUtil = limits.fiveHourUtil {
                    window(
                        utilization: fiveHourUtil, reset: limits.fiveHourReset,
                        tokens: model.fiveHourTokens, name: "5-hour"
                    )
                    sevenDay(limits)
                        .padding(.top, 4)
                } else {
                    // No 5-hour limit (Ultra): the 7-day window is the headline.
                    window(
                        utilization: limits.sevenDayUtil, reset: limits.sevenDayReset,
                        tokens: model.sevenDayTokens, name: "7-day"
                    )
                }
                if limits.overageUtil != 0 {
                    HStack(spacing: 6) {
                        Text("OVERAGE")
                            .font(.system(size: 9, weight: .semibold))
                            .foregroundStyle(.orange)
                            .padding(.horizontal, 5)
                            .padding(.vertical, 1)
                            .background(.orange.opacity(0.15), in: .capsule)
                        Text("\(Format.percent(limits.overageUtil)) used")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                }
            }
        } else {
            VStack(alignment: .leading, spacing: 8) {
                HStack {
                    sectionTitle("Usage Limits")
                    Spacer()
                    ticking { now in peakHours(now: now) }
                }
                if !model.isConnected {
                    connectPrompt
                } else if let rateLimitError = model.rateLimitError {
                    message(Text(verbatim: rateLimitError), isError: true)
                } else {
                    message(Text("Loading…"))
                }
            }
        }
    }

    private func window(
        utilization: Double, reset: Double?, tokens: WindowTokens?, name: String
    ) -> some View {
        let left = Headroom(utilization: utilization)
        return VStack(alignment: .leading, spacing: 10) {
            HStack(alignment: .bottom) {
                HStack(alignment: .firstTextBaseline, spacing: 4) {
                    Text("\(left.percent)%")
                        .font(.system(size: 32, weight: .semibold))
                        .monospacedDigit()
                        .foregroundStyle(left.textColor)
                    Text("left")
                        .font(.callout)
                        .foregroundStyle(.secondary)
                }
                Spacer()
                VStack(alignment: .trailing, spacing: 1) {
                    ticking { now in
                        if let reset = Self.resetText(reset, now: now) {
                            Text(reset)
                                .font(.caption.weight(.medium))
                                .monospacedDigit()
                        }
                    }
                    if let tokens = Format.tokens(tokens?.total) {
                        Text("\(tokens) tokens used")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                }
            }
            HeadroomBar(headroom: left, height: 8)
                .accessibilityLabel("\(left.percent) percent of the \(name) window left")
            if let models = tokens?.models, !models.isEmpty {
                WindowModelRows(models: ModelTokens.folded(models, limit: 3), palette: palette)
                    .accessibilityLabel("Tokens used in the \(name) window, by model")
            }
        }
    }

    private func sevenDay(_ limits: RateLimits) -> some View {
        let left = Headroom(utilization: limits.sevenDayUtil)
        let tokens = Format.tokens(model.sevenDayTokens?.total).map { "\($0) tokens used" }
        return VStack(alignment: .leading, spacing: 5) {
            HStack(alignment: .firstTextBaseline) {
                sectionTitle("7-day window")
                Spacer()
                Text("\(left.percent)% left")
                    .font(.callout.weight(.semibold))
                    .monospacedDigit()
                    .foregroundStyle(left.textColor)
            }
            HeadroomBar(headroom: left, height: 4)
                .accessibilityLabel("\(left.percent) percent of the 7-day window left")
            ticking { now in
                let details = [
                    tokens,
                    Self.resetText(limits.sevenDayReset, now: now).map { $0.prefix(1).lowercased() + $0.dropFirst() },
                ].compactMap { $0 }
                if !details.isEmpty {
                    Text(details.joined(separator: " · "))
                        .font(.caption)
                        .monospacedDigit()
                        .foregroundStyle(.secondary)
                }
            }
            if let models = model.sevenDayTokens?.models, !models.isEmpty {
                WindowModelLine(models: ModelTokens.folded(models, limit: 3), palette: palette)
                    .accessibilityLabel("Tokens used in the 7-day window, by model")
            }
        }
    }

    /// One color per model throughout the popover.
    private var palette: ModelPalette {
        ModelPalette(model.usage?.modelSpend ?? [])
    }

    /// "Resets in 2h 14m", or "Resets now" once the window has rolled over.
    private static func resetText(_ epoch: Double?, now: Date) -> String? {
        guard let countdown = Format.countdown(to: epoch, now: now) else { return nil }
        return countdown == "now" ? "Resets now" : "Resets in \(countdown)"
    }

    @ViewBuilder
    private func peakHours(now: Date) -> some View {
        let peak = PeakHours.status(at: now)
        if peak.isActive {
            Text(peak.text)
                .font(.caption2.weight(.medium))
                .foregroundStyle(.orange)
                .padding(.horizontal, 7)
                .padding(.vertical, 2)
                .background(.orange.opacity(0.14), in: .capsule)
        } else {
            Text(peak.text)
                .font(.caption2)
                .foregroundStyle(.secondary)
        }
    }

    private var connectPrompt: some View {
        VStack(spacing: 8) {
            Image(nsImage: GaugeIcon.image(fill: 0))
                .renderingMode(.template)
                .resizable()
                .frame(width: 22, height: 27)
                .foregroundStyle(Color.accentColor)
                .frame(width: 48, height: 48)
                .background(Color.accentColor.opacity(0.12), in: .rect(cornerRadius: 11))
            Text("See how much room you have left")
                .font(.headline)
            Text("Headroom reads Claude Code's sign-in from your keychain to check your 5-hour and 7-day limits. The token is never written to disk.")
                .font(.caption)
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
                .fixedSize(horizontal: false, vertical: true)
            Button("Connect to Claude Code") {
                Task { await model.connect() }
            }
            .buttonStyle(.borderedProminent)
            .padding(.top, 2)
            if let connectError = model.connectError {
                message(Text(verbatim: connectError), isError: true)
                    .multilineTextAlignment(.center)
            }
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 6)
    }

    // ─── Spend and Projects tabs ────────────────────────────────────────────────

    private var tabs: some View {
        VStack(spacing: 12) {
            Picker("Show", selection: $tab) {
                Text("Spend").tag(Tab.spend)
                Text("Projects").tag(Tab.projects)
            }
            .pickerStyle(.segmented)
            .labelsHidden()
            // Both tabs are laid out so the taller one sets the height and the popover
            // doesn't resize on every switch.
            ZStack(alignment: .top) {
                tabContent(.spend) { spend }
                tabContent(.projects) { projects }
            }
        }
        .padding(.horizontal, 16)
        .padding(.top, 10)
        .padding(.bottom, 12)
    }

    private func tabContent(_ tab: Tab, @ViewBuilder content: () -> some View) -> some View {
        let isSelected = self.tab == tab
        return content()
            .opacity(isSelected ? 1 : 0)
            .allowsHitTesting(isSelected)
            .accessibilityHidden(!isSelected)
    }

    // ─── Spend ──────────────────────────────────────────────────────────────────

    private var spend: some View {
        let totals = model.usage?.totals
        return VStack(alignment: .leading, spacing: 12) {
            HStack(alignment: .bottom) {
                VStack(alignment: .leading, spacing: 2) {
                    sectionTitle("Today")
                    Text(Format.cost(totals?.todayCost))
                        .font(.title2.weight(.semibold))
                        .monospacedDigit()
                }
                Spacer()
                HStack(spacing: 14) {
                    ticking { now in costColumn(now.formatted(.dateTime.month(.wide)), totals?.monthCost) }
                    costColumn("All time", totals?.cost)
                }
            }
            if let days = model.usage?.dailySpend, !days.isEmpty {
                MonthChart(days: days, palette: palette, isShown: presentation.isShown)
            }
            if let models = model.usage?.modelSpend, !models.isEmpty {
                VStack(alignment: .leading, spacing: 5) {
                    sectionTitle("By model · all time")
                    ModelList(models: models, palette: palette)
                }
            }
        }
    }

    private func costColumn(_ title: String, _ value: Double?) -> some View {
        VStack(alignment: .trailing, spacing: 2) {
            Text(title)
                .font(.caption)
                .foregroundStyle(.secondary)
            Text(Format.cost(value))
                .font(.callout.weight(.semibold))
                .monospacedDigit()
        }
    }

    // ─── Projects ───────────────────────────────────────────────────────────────

    private var projects: some View {
        let projects = switch projectSort {
        case .recent: model.usage?.recentProjects
        case .cost: model.usage?.topProjects
        case .time: model.usage?.mostTimeProjects
        }
        // The bar compares what the list is sorted by; recent projects compare cost.
        let metric: (ProjectSummary) -> Double = projectSort == .time ? { $0.activeSeconds } : { $0.cost }
        let largest = projects?.map(metric).max() ?? 0
        return VStack(alignment: .leading, spacing: 6) {
            HStack {
                if let projects, let count = model.usage?.projectCount, count > projects.count {
                    Text("\(projects.count) of \(count) projects")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
                Spacer()
                Picker("Projects", selection: $projectSort) {
                    Text("Recent").tag(ProjectSort.recent)
                    Text("Cost").tag(ProjectSort.cost)
                    Text("Time").tag(ProjectSort.time)
                }
                .pickerStyle(.segmented)
                .labelsHidden()
                .controlSize(.small)
                .fixedSize()
            }
            if let projects, !projects.isEmpty {
                ticking { now in
                    ForEach(projects) { project in
                        ProjectRow(project: project, share: largest > 0 ? metric(project) / largest : 0, sort: projectSort, now: now)
                    }
                }
            } else {
                message(Text(model.usage == nil ? "—" : "No projects found"))
            }
        }
    }

    // ─── Update, errors and footer ──────────────────────────────────────────────

    private func updateBanner(version: String) -> some View {
        HStack(spacing: 8) {
            Image(systemName: "arrow.down.circle.fill")
                .foregroundStyle(Color.accentColor)
            Text("Headroom \(version) is available")
                .font(.caption)
            Spacer(minLength: 0)
            Button("Update") { updater.checkForUpdates() }
                .buttonStyle(.borderedProminent)
                .controlSize(.small)
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 7)
        .background(Color.accentColor.opacity(0.1), in: .rect(cornerRadius: 8))
    }

    private var errorList: some View {
        DisclosureGroup(isExpanded: $showsErrors) {
            VStack(alignment: .leading, spacing: 4) {
                ForEach(model.errors, id: \.self) { error in
                    Text(error)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .textSelection(.enabled)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.top, 4)
        } label: {
            Label(
                model.errors.count == 1 ? "1 issue detected" : "\(model.errors.count) issues detected",
                systemImage: "exclamationmark.triangle.fill"
            )
            .font(.caption.weight(.medium))
            .foregroundStyle(.red)
        }
    }

    private var footer: some View {
        HStack(spacing: 6) {
            Button {
                Task { await model.refresh() }
            } label: {
                Image(systemName: "arrow.clockwise")
                    .frame(width: 24, height: 24)
                    .contentShape(.rect)
            }
            .buttonStyle(.borderless)
            .keyboardShortcut("r")
            .disabled(model.isRefreshing)
            .help("Refresh (⌘R)")
            .accessibilityLabel("Refresh")
            if model.isRefreshing {
                ProgressView()
                    .controlSize(.small)
            } else {
                ticking { now in
                    if let freshness = freshness(now: now) {
                        Text(freshness)
                            .font(.caption)
                            .monospacedDigit()
                            .foregroundStyle(.secondary)
                    }
                }
            }
            Spacer()
            moreMenu
        }
        // ⌘Q while the popover is key; the visible Quit lives in the ⋯ menu.
        .background {
            Button("Quit Headroom") { NSApp.terminate(nil) }
                .keyboardShortcut("q")
                .opacity(0)
                .frame(width: 0, height: 0)
                .accessibilityHidden(true)
        }
    }

    /// Rate limits are what the popover leads with, and they refresh only every 15
    /// minutes, so their age is the one worth showing.
    private func freshness(now: Date) -> String? {
        if model.isConnected, let limits = model.rateLimits {
            return "Limits checked \(Format.ago(limits.fetchedAt, now: now))"
        }
        return model.updatedAt.map { "Updated \(Format.ago($0, now: now))" }
    }

    /// Mirrors the menu bar item's right-click menu.
    private var moreMenu: some View {
        Menu {
            Text("Headroom \(model.appVersion)")
            Divider()
            Button("Check for Updates…") { updater.checkForUpdates() }
            Toggle("Update Automatically", isOn: Binding(
                get: { updater.updatesAutomatically },
                set: { updater.updatesAutomatically = $0 }
            ))
            Toggle("Open at Login", isOn: Binding(
                get: { LoginItem.shared.isEnabled },
                set: { LoginItem.shared.setEnabled($0) }
            ))
            Picker("Appearance", selection: Binding(
                get: { model.appearance },
                set: { model.appearance = $0 }
            )) {
                ForEach(Appearance.allCases) { Text($0.title).tag($0) }
            }
            .pickerStyle(.menu)
            Divider()
            if model.isConnected {
                Button("Disconnect from Claude Code") {
                    Task { await model.disconnect() }
                }
            } else {
                Button("Connect to Claude Code") {
                    Task { await model.connect() }
                }
            }
            Divider()
            Button("Quit Headroom") { NSApp.terminate(nil) }
        } label: {
            Image(systemName: "ellipsis.circle")
        }
        .menuStyle(.borderlessButton)
        .menuIndicator(.hidden)
        .fixedSize()
        .help("Version, updates and settings")
        .accessibilityLabel("More")
    }

    // ─── Pieces ─────────────────────────────────────────────────────────────────

    private func sectionTitle(_ title: String) -> some View {
        Text(title)
            .font(.caption.weight(.semibold))
            .foregroundStyle(.secondary)
    }

    private func message(_ text: Text, isError: Bool = false) -> some View {
        text
            .font(.caption)
            .foregroundStyle(isError ? Color.red : Color.secondary)
            .fixedSize(horizontal: false, vertical: true)
    }
}

/// The share of a rate-limit window still available, and how alarming that is.
private struct Headroom {
    /// 0...1. Utilisation can exceed 1.0 (overage) or be NaN from a garbage header.
    let fraction: Double

    init(utilization: Double) {
        fraction = utilization.isFinite ? 1 - min(1, max(0, utilization)) : 1
    }

    var percent: Int { Int((fraction * 100).rounded()) }

    var barColor: Color {
        fraction > 0.5 ? .accentColor : fraction > 0.2 ? .orange : .red
    }

    var textColor: Color {
        fraction > 0.5 ? .primary : fraction > 0.2 ? .orange : .red
    }
}

private struct HeadroomBar: View {
    let headroom: Headroom
    let height: CGFloat

    var body: some View {
        GeometryReader { proxy in
            ZStack(alignment: .leading) {
                Capsule()
                    .fill(.quaternary)
                Capsule()
                    .fill(headroom.barColor)
                    .frame(width: proxy.size.width * headroom.fraction)
            }
        }
        .frame(height: height)
        .accessibilityElement()
    }
}

private struct StatusPill: View {
    let label: String
    let color: Color

    var body: some View {
        HStack(spacing: 5) {
            Circle()
                .fill(color)
                .frame(width: 6, height: 6)
            Text(label)
                .font(.caption.weight(.medium))
        }
        .padding(.horizontal, 8)
        .padding(.vertical, 3)
        .background(color.opacity(0.14), in: .capsule)
        .accessibilityElement(children: .combine)
    }
}

/// Daily spend for one calendar month. Hovering a day shows its detail in the strip
/// under the bars; the month menu and arrows step through months with usage.
private struct MonthChart: View {
    /// Every day from the first of the earliest month with usage; today last.
    let days: [DailySpend]
    let palette: ModelPalette
    let isShown: Bool
    /// Start of the month shown; nil for the latest.
    @State private var selection: Date?
    @State private var hovered: Date?

    private struct Month: Identifiable {
        let start: Date
        var days: [DailySpend] = []
        var id: Date { start }
        var total: Double { days.reduce(0) { $0 + $1.cost } }
    }

    private static let barHeight: CGFloat = 62

    /// Months with any spend, plus the current one.
    private var months: [Month] {
        let calendar = Calendar.current
        var months: [Month] = []
        for day in days {
            let start = calendar.dateInterval(of: .month, for: day.date)?.start ?? day.date
            if months.last?.start != start { months.append(Month(start: start)) }
            months[months.count - 1].days.append(day)
        }
        return months.enumerated().filter { $0.element.total > 0 || $0.offset == months.count - 1 }.map(\.element)
    }

    var body: some View {
        let months = months
        let index = months.firstIndex { $0.start == selection } ?? months.count - 1
        let month = months[index]
        let length = Calendar.current.range(of: .day, in: .month, for: month.start)?.count ?? month.days.count
        let hoveredDay = month.days.first { $0.date == hovered }
        VStack(alignment: .leading, spacing: 6) {
            header(months: months, index: index)
            VStack(spacing: 3) {
                bars(month: month, length: length)
                HStack {
                    Text(Self.dayLabel(month.start, day: 1))
                    Spacer()
                    Text(Self.dayLabel(month.start, day: 15))
                    Spacer()
                    Text(Self.dayLabel(month.start, day: length))
                }
                .font(.caption2)
                .monospacedDigit()
                .foregroundStyle(.secondary)
                .accessibilityHidden(true)
            }
            detail(month: month, day: hoveredDay)
        }
        .onChange(of: isShown) { _, shown in
            // Opens on the current month every time.
            if !shown {
                selection = nil
                hovered = nil
            }
        }
    }

    private func header(months: [Month], index: Int) -> some View {
        HStack(spacing: 2) {
            Menu {
                Picker("Month", selection: Binding(
                    get: { months[index].start },
                    set: { select($0) }
                )) {
                    ForEach(months.reversed()) { month in
                        Text("\(Self.title(month.start)) · \(Format.cost(month.total))").tag(month.start)
                    }
                }
                .pickerStyle(.inline)
                .labelsHidden()
            } label: {
                Text(Self.title(months[index].start))
                    .font(.caption.weight(.semibold))
            }
            .menuStyle(.borderlessButton)
            .fixedSize()
            .help("Choose a month")
            Spacer()
            stepButton("chevron.left", label: "Previous month", to: index > 0 ? months[index - 1].start : nil)
            stepButton("chevron.right", label: "Next month", to: index < months.count - 1 ? months[index + 1].start : nil)
        }
    }

    private func stepButton(_ symbol: String, label: String, to target: Date?) -> some View {
        Button {
            if let target { select(target) }
        } label: {
            Image(systemName: symbol)
                .font(.caption.weight(.semibold))
                .frame(width: 22, height: 22)
                .contentShape(.rect)
        }
        .buttonStyle(.borderless)
        .disabled(target == nil)
        .help(label)
        .accessibilityLabel(label)
    }

    private func select(_ start: Date) {
        selection = start
        hovered = nil
    }

    private func bars(month: Month, length: Int) -> some View {
        let scale = max(month.days.map(\.cost).max() ?? 0, 0.01)
        let today = days.last?.date
        return HStack(alignment: .bottom, spacing: 2) {
            ForEach(Array(0..<length), id: \.self) { offset in
                // Days still to come in the current month have no entry.
                let day = offset < month.days.count ? month.days[offset] : nil
                let isHovered = day != nil && day?.date == hovered
                let isToday = day != nil && day?.date == today
                let color: Color = if day == nil {
                    Color.secondary.opacity(0.12)
                } else if isHovered || (isToday && hovered == nil) {
                    Color.accentColor
                } else {
                    Color.secondary.opacity((day?.cost ?? 0) > 0 ? 0.35 : 0.2)
                }
                ZStack(alignment: .bottom) {
                    RoundedRectangle(cornerRadius: 3)
                        .fill(isHovered ? Color.accentColor.opacity(0.1) : .clear)
                    RoundedRectangle(cornerRadius: 2)
                        .fill(color)
                        .frame(height: max(2, Self.barHeight * (day?.cost ?? 0) / scale))
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .contentShape(.rect)
                .onHover { inside in
                    if inside { hovered = day?.date }
                }
            }
        }
        .frame(height: Self.barHeight + 2)
        .onHover { inside in
            if !inside { hovered = nil }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(accessibilityText(month: month))
    }

    /// The hovered day, or else the month: two lines in a fixed-height strip, so the
    /// popover doesn't change size while the pointer moves.
    private func detail(month: Month, day: DailySpend?) -> some View {
        let title: String
        let value: String
        let lead: String
        var models: [ModelSpend] = []
        if let day {
            let isToday = day.date == days.last?.date
            title = day.date.formatted(.dateTime.weekday(.abbreviated).month(.abbreviated).day()) + (isToday ? " · today" : "")
            value = Format.cost(day.cost)
            if day.cost <= 0 {
                lead = "No usage"
            } else if day.tokens == nil && day.models.isEmpty {
                lead = "No model detail recorded"
            } else {
                lead = Format.tokens(day.tokens).map { "\($0) tokens" } ?? ""
                models = Array(day.models.prefix(2))
            }
        } else {
            let isCurrent = month.start == months.last?.start
            let name = month.start.formatted(.dateTime.month(.wide))
            title = isCurrent ? "\(name) so far" : "\(name) total"
            value = Format.cost(month.total)
            let active = month.days.filter { $0.cost > 0 }
            if let peak = active.max(by: { $0.cost < $1.cost }) {
                let average = Format.cost(month.total / Double(active.count))
                let count = active.count == 1 ? "1 day" : "\(active.count) days"
                lead = "\(count) · avg \(average) · peak \(Format.cost(peak.cost)) on \(Format.shortDate(peak.date) ?? "")"
            } else {
                lead = "No usage"
            }
        }
        return VStack(alignment: .leading, spacing: 2) {
            HStack(alignment: .firstTextBaseline) {
                Text(title)
                Spacer(minLength: 6)
                Text(value)
                    .monospacedDigit()
            }
            .font(.callout.weight(.semibold))
            HStack(spacing: 7) {
                if !lead.isEmpty {
                    Text(lead)
                        .monospacedDigit()
                }
                ForEach(models) { model in
                    HStack(spacing: 4) {
                        ModelSwatch(color: palette.color(model.name))
                        Text(model.name)
                        Text(Format.cost(model.cost))
                            .monospacedDigit()
                            .foregroundStyle(.primary)
                    }
                }
            }
            .font(.caption)
            .foregroundStyle(.secondary)
        }
        .lineLimit(1)
        .padding(.horizontal, 8)
        .frame(maxWidth: .infinity, minHeight: 38, alignment: .leading)
        .background(Color.primary.opacity(0.045), in: .rect(cornerRadius: 6))
        .accessibilityElement(children: .combine)
    }

    private func accessibilityText(month: Month) -> String {
        let name = Self.title(month.start)
        guard let peak = month.days.max(by: { $0.cost < $1.cost }), peak.cost > 0 else { return "No spend in \(name)" }
        return "Daily spend in \(name), \(Format.cost(month.total)) in total, highest \(Format.cost(peak.cost)) on \(Format.shortDate(peak.date) ?? "")"
    }

    /// "December 2026"
    private static func title(_ start: Date) -> String {
        start.formatted(.dateTime.month(.wide).year())
    }

    /// "Dec 15"
    private static func dayLabel(_ start: Date, day: Int) -> String {
        let date = Calendar.current.date(byAdding: .day, value: day - 1, to: start)
        return Format.shortDate(date) ?? ""
    }
}

/// One color per model across the popover, by all-time spend rank: the top three
/// get their own, the rest share grey. Orange is left out: it means "approaching
/// a limit" in the same popover.
private struct ModelPalette {
    private static let colors: [Color] = [.accentColor, .accentColor.opacity(0.45), .purple]
    private let ranks: [String: Int]

    init(_ models: [ModelSpend]) {
        var ranks: [String: Int] = [:]
        for (rank, model) in models.prefix(Self.colors.count).enumerated() {
            ranks[model.name] = rank
        }
        self.ranks = ranks
    }

    func color(_ name: String) -> Color {
        ranks[name].map { Self.colors[$0] } ?? .gray
    }
}

private struct ModelSwatch: View {
    let color: Color
    var size: CGFloat = 7

    var body: some View {
        RoundedRectangle(cornerRadius: 2)
            .fill(color)
            .frame(width: size, height: size)
    }
}

extension ModelTokens {
    /// At most `limit` entries; when there are more models, the last one sums the
    /// rest as "Other".
    static func folded(_ models: [ModelTokens], limit: Int) -> [ModelTokens] {
        guard models.count > limit else { return models }
        let rest = models.dropFirst(limit - 1).reduce(0) { $0 + $1.tokens }
        return models.prefix(limit - 1) + [ModelTokens(name: "Other", tokens: rest)]
    }
}

/// Tokens per model under a window's bar, one row each, with a bar against the
/// top model.
private struct WindowModelRows: View {
    let models: [ModelTokens]
    let palette: ModelPalette

    var body: some View {
        let largest = Double(models.map(\.tokens).max() ?? 0)
        VStack(alignment: .leading, spacing: 3) {
            ForEach(models) { model in
                let tokens = Format.tokens(model.tokens) ?? "0"
                HStack(spacing: 7) {
                    ModelSwatch(color: palette.color(model.name))
                    Text(model.name)
                        .lineLimit(1)
                    Spacer(minLength: 4)
                    ZStack(alignment: .leading) {
                        Capsule()
                            .fill(.quaternary)
                        Capsule()
                            .fill(palette.color(model.name))
                            .frame(width: max(2, 64 * (largest > 0 ? Double(model.tokens) / largest : 0)))
                    }
                    .frame(width: 64, height: 3)
                    Text(tokens)
                        .fontWeight(.medium)
                        .monospacedDigit()
                        .frame(minWidth: 44, alignment: .trailing)
                }
                .font(.caption)
                .accessibilityElement(children: .ignore)
                .accessibilityLabel("\(model.name): \(tokens) tokens")
            }
        }
        .accessibilityElement(children: .contain)
    }
}

/// Tokens per model on one line, for the 7-day window under the 5-hour one.
private struct WindowModelLine: View {
    let models: [ModelTokens]
    let palette: ModelPalette

    var body: some View {
        HStack(spacing: 9) {
            ForEach(models) { model in
                let tokens = Format.tokens(model.tokens) ?? "0"
                HStack(spacing: 4) {
                    ModelSwatch(color: palette.color(model.name))
                    Text(model.name)
                    Text(tokens)
                        .fontWeight(.medium)
                        .monospacedDigit()
                }
                .lineLimit(1)
                .accessibilityElement(children: .ignore)
                .accessibilityLabel("\(model.name): \(tokens) tokens")
            }
        }
        .font(.caption)
        .accessibilityElement(children: .contain)
    }
}

/// All-time spend by model: the top three, then everything else.
private struct ModelList: View {
    let models: [ModelSpend]
    let palette: ModelPalette

    private var rows: [(name: String, cost: Double, share: Double)] {
        let total = models.reduce(0) { $0 + $1.cost }
        guard total > 0 else { return [] }
        var rows = models.prefix(3).map { (name: $0.name, cost: $0.cost, share: $0.cost / total) }
        let rest = models.dropFirst(3).reduce(0) { $0 + $1.cost }
        if rest > 0 { rows.append((name: "Other", cost: rest, share: rest / total)) }
        return rows
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 5) {
            ForEach(Array(rows.enumerated()), id: \.offset) { _, row in
                HStack(spacing: 8) {
                    ModelSwatch(color: palette.color(row.name), size: 8)
                    Text(row.name)
                        .font(.caption)
                    Spacer(minLength: 4)
                    Text(Self.percent(row.share))
                        .font(.caption)
                        .monospacedDigit()
                        .foregroundStyle(.secondary)
                    Text(Format.cost(row.cost))
                        .font(.caption.weight(.medium))
                        .monospacedDigit()
                        .frame(minWidth: 52, alignment: .trailing)
                }
                .accessibilityElement(children: .combine)
            }
        }
    }

    private static func percent(_ share: Double) -> String {
        share < 0.005 ? "<1%" : "\(Int((share * 100).rounded()))%"
    }
}

private struct ProjectRow: View {
    let project: ProjectSummary
    /// The sorted-by value relative to the list's largest, 0...1.
    let share: Double
    /// Recent projects show when they were last active, the others when they started.
    let sort: PopoverView.ProjectSort
    let now: Date

    var body: some View {
        VStack(spacing: 3) {
            HStack(spacing: 8) {
                VStack(alignment: .leading, spacing: 1) {
                    Text(project.name)
                        .font(.callout)
                        .lineLimit(1)
                        .truncationMode(.tail)
                    if !detail.isEmpty {
                        Text(detail)
                            .font(.caption)
                            .foregroundStyle(.secondary)
                            .lineLimit(1)
                    }
                }
                Spacer(minLength: 4)
                VStack(alignment: .trailing, spacing: 1) {
                    Text(Format.cost(project.cost))
                        .font(.callout.weight(.medium))
                        .monospacedDigit()
                    if let time {
                        Text(time)
                            .font(.caption)
                            .foregroundStyle(.secondary)
                            .monospacedDigit()
                            .lineLimit(1)
                            .help(timeHelp)
                    }
                }
                .fixedSize()
            }
            GeometryReader { proxy in
                ZStack(alignment: .leading) {
                    Capsule()
                        .fill(.quaternary)
                    Capsule()
                        .fill(Color.accentColor.opacity(0.55))
                        .frame(width: max(2, proxy.size.width * share))
                }
            }
            .frame(height: 2)
            .accessibilityHidden(true)
        }
        .padding(.vertical, 2)
    }

    /// Active time and the calendar span it fell in: "38h 20m in 26d".
    private var time: String? {
        guard project.activeSeconds > 0 else { return nil }
        let active = Format.duration(project.activeSeconds)
        guard let first = project.firstSeen, let last = project.lastSeen else { return active }
        return "\(active) in \(Format.span(from: first, to: last))"
    }

    private var timeHelp: String {
        let active = Format.duration(project.activeSeconds)
        guard let first = Format.shortDate(project.firstSeen), let last = Format.shortDate(project.lastSeen) else {
            return "\(active) of active time"
        }
        return "\(active) of active time between \(first) and \(last)"
    }

    private var detail: String {
        let date = sort != .recent
            ? project.firstSeen.flatMap(Format.shortDate).map { "since \($0)" }
            : project.lastSeen.map { "active \(Format.lastActive($0, now: now))" }
        return [Format.tokens(project.totalTokens).map { "\($0) tokens" }, date]
            .compactMap { $0 }
            .joined(separator: " · ")
    }
}

/// Ticks every second while active. Inactive, it has just the one entry it starts
/// with, so nothing re-renders while the popover is closed; turning it back on
/// restarts it from the current time.
private struct PopoverClock: TimelineSchedule {
    let isActive: Bool

    func entries(from startDate: Date, mode: TimelineScheduleMode) -> AnyIterator<Date> {
        guard isActive else { return AnyIterator(CollectionOfOne(startDate).makeIterator()) }
        return AnyIterator(PeriodicTimelineSchedule(from: startDate, by: 1).entries(from: startDate, mode: mode))
    }
}
