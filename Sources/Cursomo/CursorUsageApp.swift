import SwiftUI
import Charts
import AppKit
import Combine
import Security

// MARK: - App

/// Owns the menu bar item and a popover anchored to it. The popover centers under the icon.
@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate {
    private let model = UsageModel()
    private var statusItem: NSStatusItem!
    private let popover = NSPopover()
    private var cancellables = Set<AnyCancellable>()

    func applicationDidFinishLaunching(_ notification: Notification) {
        Updater.shared.start()

        statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
        if let button = statusItem.button {
            button.target = self
            button.action = #selector(togglePopover(_:))
            button.imagePosition = .imageLeading
        }

        let hosting = NSHostingController(rootView: UsageView(model: model))
        hosting.sizingOptions = [.preferredContentSize]
        popover.contentViewController = hosting
        popover.behavior = .transient

        Publishers.CombineLatest3(model.$menuIcon, model.$snapshot, model.$errorMessage)
            .receive(on: RunLoop.main)
            .sink { [weak self] _ in self?.updateStatusItem() }
            .store(in: &cancellables)
        updateStatusItem()
    }

    private func updateStatusItem() {
        guard let button = statusItem.button else { return }
        button.image = model.menuIcon
        button.title = model.menuTitle
    }

    @objc private func togglePopover(_ sender: AnyObject?) {
        guard let button = statusItem.button else { return }
        if popover.isShown {
            popover.performClose(sender)
        } else {
            model.layout = PanelLayout.from(screen: button.window?.screen ?? NSScreen.main)
            popover.show(relativeTo: button.bounds, of: button, preferredEdge: .minY)
            popover.contentViewController?.view.window?.makeKey()
            NSApp.activate(ignoringOtherApps: true)
            DispatchQueue.main.async { [weak self] in
                self?.clampPopoverSize()
            }
        }
    }

    private func clampPopoverSize() {
        guard popover.isShown else { return }
        let width = model.layout.width
        let cap = model.layout.maxHeight
        let fitting = popover.contentViewController?.view.fittingSize.height ?? cap
        popover.contentSize = NSSize(width: width, height: min(max(fitting, 160), cap))
    }
}

/// Sizes the popover from the current display so it stays on-screen on a laptop
/// and opens wider on a large monitor.
struct PanelLayout: Equatable {
    let width: CGFloat
    let maxHeight: CGFloat
    let wide: Bool
    let tight: Bool
    let tileColumns: Int
    let chartHeight: CGFloat
    let gaugeSize: CGFloat
    let gaugeOuter: CGFloat
    let gaugeInner: CGFloat
    let spacing: CGFloat
    let padding: CGFloat

    static let fallback = PanelLayout(
        width: 400, maxHeight: 560, wide: false, tight: true, tileColumns: 2,
        chartHeight: 88, gaugeSize: 164, gaugeOuter: 14, gaugeInner: 10,
        spacing: 8, padding: 10)

    static func from(screen: NSScreen?) -> PanelLayout {
        let visible = screen?.visibleFrame ?? NSRect(x: 0, y: 0, width: 1280, height: 800)
        let screenW = visible.width
        let screenH = visible.height

        let width = min(max(screenW * 0.36, 360), min(780, screenW - 40))
        let tight = screenH < 960
        let maxHeight = min(screenH - 40, screenH * (tight ? 0.78 : 0.88))
        let wide = width >= 520 && screenH >= 900

        return PanelLayout(
            width: width.rounded(),
            maxHeight: maxHeight.rounded(),
            wide: wide,
            tight: tight,
            tileColumns: 2,
            chartHeight: tight ? 88 : (wide ? 148 : 110),
            gaugeSize: tight ? 164 : (wide ? 248 : 200),
            gaugeOuter: tight ? 14 : (wide ? 19 : 16),
            gaugeInner: tight ? 10 : (wide ? 13 : 11),
            spacing: tight ? 8 : 12,
            padding: tight ? 10 : 14)
    }
}

private enum CompactLayoutKey: EnvironmentKey {
    static let defaultValue = false
}

extension EnvironmentValues {
    var compactLayout: Bool {
        get { self[CompactLayoutKey.self] }
        set { self[CompactLayoutKey.self] = newValue }
    }
}

// MARK: - Colors and formatting

enum Palette {
    /// Usage ring: green at 0%, yellow around 60%, red at 100%.
    static func usage(_ fraction: Double) -> Color {
        let f = min(max(fraction, 0), 1)
        return Color(hue: (1 - f) * 0.33, saturation: 0.9, brightness: 1)
    }

    /// Inner ring: how far through the month we are.
    static let month = Color(hue: 0.73, saturation: 0.85, brightness: 1)
    static let track = Color.primary.opacity(0.1)

    static func series(_ i: Int) -> Color {
        let hues: [Double] = [0.73, 0.52, 0.36, 0.12, 0.85, 0.05]
        return Color(hue: hues[i % hues.count], saturation: 0.88, brightness: 1)
    }

    /// White filament down the middle of a neon tube, with a dark rim so the bar reads as a cylinder.
    static func tube(_ color: Color, verticalBar: Bool) -> LinearGradient {
        LinearGradient(
            colors: [color.opacity(0.55), color, Color.white.opacity(0.8), color, color.opacity(0.5)],
            startPoint: verticalBar ? .leading : .top,
            endPoint: verticalBar ? .trailing : .bottom
        )
    }
}

enum Money {
    static func fmt(_ value: Double) -> String {
        value.rounded() == value ? String(format: "$%.0f", value) : String(format: "$%.2f", value)
    }

    static func cents(_ cents: Double) -> String {
        fmt(cents / 100)
    }
}

enum Dates {
    static func iso(_ s: String?) -> Date? {
        guard let s else { return nil }
        let f = ISO8601DateFormatter()
        f.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        return f.date(from: s) ?? ISO8601DateFormatter().date(from: s)
    }

    static let shortDate: DateFormatter = {
        let f = DateFormatter()
        f.dateStyle = .medium
        return f
    }()

    static let stamp: DateFormatter = {
        let f = DateFormatter()
        f.dateStyle = .short
        f.timeStyle = .short
        return f
    }()

    static let clock: DateFormatter = {
        let f = DateFormatter()
        f.timeStyle = .short
        return f
    }()

    static let day: DateFormatter = {
        let f = DateFormatter()
        f.dateStyle = .medium
        f.doesRelativeDateFormatting = true
        return f
    }()
}

enum Counts {
    static func short(_ n: Int) -> String {
        if n >= 1_000_000 { return String(format: "%.1fM", Double(n) / 1_000_000) }
        if n >= 1000 { return String(format: "%.1fk", Double(n) / 1000) }
        return "\(n)"
    }
}

enum Labels {
    static func kind(_ raw: String?) -> String {
        switch raw {
        case "USAGE_EVENT_KIND_INCLUDED_IN_BUSINESS",
             "USAGE_EVENT_KIND_INCLUDED_IN_ULTRA",
             "USAGE_EVENT_KIND_INCLUDED_IN_PRO": return "Included"
        case "USAGE_EVENT_KIND_FREE_CREDIT": return "Credit"
        case "USAGE_EVENT_KIND_USAGE_BASED": return "On demand"
        default: return raw?.replacingOccurrences(of: "USAGE_EVENT_KIND_", with: "")
            .replacingOccurrences(of: "_", with: " ")
            .capitalized ?? "Other"
        }
    }

    static func model(_ raw: String?) -> String {
        guard let raw, !raw.isEmpty else { return "Unknown" }
        return raw
            .replacingOccurrences(of: "cursor-", with: "")
            .replacingOccurrences(of: "-thinking", with: "")
    }
}

// MARK: - Popover

struct UsageView: View {
    @ObservedObject var model: UsageModel
    @StateObject private var launchAtLogin = LaunchAtLogin()
    @State private var showDollars = false

    var body: some View {
        TimelineView(.everyMinute) { ctx in
            ViewThatFits(in: .vertical) {
                panel(now: ctx.date)
                ScrollView {
                    panel(now: ctx.date)
                }
                .scrollIndicators(.hidden)
            }
        }
        .environment(\.compactLayout, model.layout.tight)
        .frame(width: model.layout.width)
        .frame(maxHeight: model.layout.maxHeight)
    }

    @ViewBuilder
    private func panel(now: Date) -> some View {
        VStack(alignment: .leading, spacing: model.layout.spacing) {
            toolbar
            if launchAtLogin.needsApproval {
                Button(action: launchAtLogin.openLoginItems) {
                    Text("Allow Cursomo in Login Items")
                        .font(.caption2.weight(.medium))
                        .foregroundStyle(Palette.usage(0))
                }
                .buttonStyle(.plain)
            }
            if let loginErr = launchAtLogin.errorMessage {
                Text(loginErr)
                    .font(.caption2)
                    .foregroundStyle(.red)
            }
            if let s = model.snapshot {
                details(s, now: now)
            } else if model.errorMessage == nil {
                ProgressView().frame(maxWidth: .infinity)
            }
            if let err = model.errorMessage {
                Text(err)
                    .font(.callout)
                    .foregroundStyle(.red)
            }
        }
        .padding(model.layout.padding)
    }

    private var toolbar: some View {
        HStack(alignment: .center, spacing: 10) {
            HStack(alignment: .firstTextBaseline, spacing: 8) {
                Text("Usage")
                    .font(.headline)
                if let s = model.snapshot {
                    Text(headerBadge(s))
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
                if let updated = model.snapshot?.updatedAt {
                    Text("Updated \(Dates.clock.string(from: updated))")
                        .font(.caption)
                        .foregroundStyle(.tertiary)
                }
            }
            Spacer(minLength: 8)
            LaunchAtLoginCompact(launch: launchAtLogin)
            HStack(spacing: 8) {
                Button { model.refresh() } label: { Image(systemName: "arrow.clockwise") }
                    .help("Refresh")
                Button { model.signIn() } label: { Image(systemName: "person.crop.circle") }
                    .help("Sign in")
                Button { Updater.shared.checkForUpdates() } label: { Image(systemName: "arrow.down.circle") }
                    .help("Check for Updates")
                Button { NSApplication.shared.terminate(nil) } label: { Image(systemName: "power") }
                    .help("Quit")
            }
            .buttonStyle(.borderless)
        }
    }

    private func headerBadge(_ s: UsageSnapshot) -> String {
        [s.plan?.capitalized, s.limitType.map { $0.capitalized + " limit" }]
            .compactMap { $0 }
            .joined(separator: " · ")
    }

    private func details(_ s: UsageSnapshot, now: Date) -> some View {
        let pct = s.percent
        let color = Palette.usage(min(pct, 100) / 100)
        let remaining = s.remaining ?? (s.limit - s.used)
        let projected = s.projected(at: now)
        let month = s.timeFraction(at: now)
        let stats = model.stats

        let lines: [String] = {
            if s.isUnlimited { return ["∞"] }
            return showDollars
                ? [Money.fmt(s.used), "of \(Money.fmt(s.limit))"]
                : ["\(Int(pct.rounded()))%"]
        }()

        let layout = model.layout
        let gap: CGFloat = layout.tight ? 6 : 8

        return VStack(spacing: layout.spacing) {
            HStack(alignment: .center, spacing: layout.tight ? 10 : 14) {
                gauge(percent: min(pct, 100), month: month, lines: lines, color: color)
                LazyVGrid(columns: [
                    GridItem(.flexible(), spacing: gap),
                    GridItem(.flexible(), spacing: gap)
                ], spacing: gap) {
                    tiles(s: s, remaining: remaining, projected: projected, month: month, now: now, stats: stats)
                    if s.onDemandEnabled {
                        StatTile(title: "On-demand",
                                 value: s.onDemandUsed.map(Money.fmt) ?? "—",
                                 detail: s.onDemandLimit.map { "of \(Money.fmt($0))" } ?? "no cap")
                    }
                }
            }

            if let stats, stats.cycleEventCount > 0 {
                Text("\(stats.cycleEventCount) requests this cycle · showing last \(stats.sampleCount)")
                    .font(.caption2)
                    .foregroundStyle(.secondary)
            }

            if let stats {
                chartGrid(stats: stats, layout: layout)
            }
        }
    }

    @ViewBuilder
    private func tiles(s: UsageSnapshot, remaining: Double, projected: Double?, month: Double?, now: Date, stats: EventStats?) -> some View {
        StatTile(title: "Remaining",
                 value: s.isUnlimited ? "Unlimited" : Money.fmt(remaining),
                 detail: s.isUnlimited ? nil : "of \(Money.fmt(s.limit))")
        StatTile(title: "Resets in",
                 value: s.resetsIn(at: now),
                 detail: s.resetDate)
        StatTile(title: "Projected",
                 value: projected.map(Money.fmt) ?? "—",
                 detail: s.projectedDetail(at: now),
                 valueColor: projected.map { $0 > s.limit ? .red : .primary } ?? .primary)
        StatTile(title: "Cycle",
                 value: s.dayText(at: now),
                 detail: month.map { "\(Int($0 * 100))% of the month" })
        if let stats {
            StatTile(title: "Today",
                     value: Money.fmt(stats.todayCost),
                     detail: "\(stats.todayCount) requests")
            StatTile(title: "Last 10",
                     value: Money.fmt(stats.lastTenCost),
                     detail: stats.lastTenDetail)
            StatTile(title: "Avg request",
                     value: Money.fmt(stats.avgCost),
                     detail: "of \(stats.sampleCount) sampled")
            StatTile(title: "Cache hit",
                     value: stats.cachePercent.map { "\(Int($0.rounded()))%" } ?? "—",
                     detail: "of prompt tokens")
        }
    }

    @ViewBuilder
    private func chartGrid(stats: EventStats, layout: PanelLayout) -> some View {
        let h = layout.chartHeight
        let dayCard = {
            ChartCard(title: "Spend by day",
                      detail: Money.fmt(stats.sampleCost) + " sampled") {
                DailySpendChart(days: stats.days, height: h)
            }
        }
        let requestCard = {
            ChartCard(title: "Today",
                      detail: "\(stats.todayCount) requests · \(Money.fmt(stats.todayCost)) billed") {
                RequestSparkline(points: stats.todayPoints, height: h,
                                 externalHighlight: model.hoverEventId ?? model.highlightedEventId) { id in
                    model.jumpToEvent(id: id)
                }
            }
        }
        let modelCard = {
            ChartCard(title: "By model",
                      detail: "\(stats.models.count) models") {
                ModelSpendChart(models: stats.models, height: h)
            }
        }
        let recentCard = {
            RecentPager(model: model, height: h)
        }

        let gap: CGFloat = layout.tight ? 8 : 10
        Grid(horizontalSpacing: gap, verticalSpacing: gap) {
            GridRow {
                if !stats.days.isEmpty { dayCard() }
                requestCard()
            }
            GridRow {
                if !stats.models.isEmpty { modelCard() }
                recentCard()
            }
        }
    }

    private func gauge(percent: Double, month: Double?, lines: [String], color: Color) -> some View {
        let layout = model.layout
        return VStack(spacing: layout.tight ? 6 : 12) {
            UsageGauge(percent: percent, month: month, lines: lines, color: color,
                       size: layout.gaugeSize,
                       outerWidth: layout.gaugeOuter,
                       innerWidth: layout.gaugeInner)
                .padding(.bottom, layout.tight ? 0 : 6)
                .contentShape(Rectangle())
                .onTapGesture { showDollars.toggle() }
                .help("Click to switch between percent and dollars")
            HStack(spacing: layout.tight ? 10 : 14) {
                legend(color, "Usage")
                legend(Palette.month, "Month progress")
            }
            .font(.caption)
            .foregroundStyle(.secondary)
        }
        .frame(width: layout.gaugeSize + (layout.tight ? 8 : 16))
    }

    private func legend(_ color: Color, _ text: String) -> some View {
        HStack(spacing: 5) {
            Circle()
                .fill(color)
                .frame(width: 7, height: 7)
            Text(text)
        }
    }

}

/// Outer neon ring = usage. Inner neon ring (indigo) = progress through the month.
struct UsageGauge: View {
    let percent: Double
    let month: Double?
    let lines: [String]
    let color: Color
    var size: CGFloat = 220
    var outerWidth: CGFloat = 18
    var innerWidth: CGFloat = 12

    /// Edge-to-edge channel between the two neon tubes. Same all the way around.
    private var innerPad: CGFloat { (outerWidth + innerWidth) / 2 + size * 0.055 }
    private var percentFont: CGFloat { size * 0.22 }
    private var tilt: (angle: Double, axis: (x: CGFloat, y: CGFloat, z: CGFloat)) {
        (12, (1, 0, 0))
    }

    var body: some View {
        ZStack {
            Ellipse()
                .fill(Color.black.opacity(0.42))
                .frame(width: size * 0.72, height: size * 0.11)
                .blur(radius: 8)
                .offset(y: size * 0.46)

            ZStack {
                groove(width: outerWidth)
                NeonArc(fraction: percent / 100, color: color, lineWidth: outerWidth, glow: outerWidth * 0.7)
                // Clock-style ticks embedded in the outer track (every 2%, longer every 10%),
                // drawn over the glow so they stay readable on the filled part too.
                GaugeTicks(radius: size / 2 + outerWidth / 2 - 1.5, side: size, filled: percent / 100)

                if let month {
                    groove(width: innerWidth).padding(innerPad)
                    NeonArc(fraction: month, color: Palette.month, lineWidth: innerWidth, glow: innerWidth * 0.7)
                        .padding(innerPad)
                    GaugeTicks(radius: size / 2 - innerPad + innerWidth / 2 - 1.5,
                               side: size - 2 * innerPad, filled: month)
                }

                VStack(spacing: 2) {
                    ForEach(lines, id: \.self) { line in
                        Text(line)
                            .font(lines.count > 1
                                  ? .title2.weight(.semibold)
                                  : .system(size: percentFont, weight: .semibold))
                            .monospacedDigit()
                    }
                }
                .foregroundStyle(lines.count > 1 ? Color.secondary : Color.primary)
                .rotation3DEffect(.degrees(-tilt.angle), axis: tilt.axis, perspective: 0)
            }
            .frame(width: size, height: size)
            // Orthographic tilt so the rings stay concentric. Perspective was
            // squeezing the gap at the top and widening it at the bottom.
            .rotation3DEffect(.degrees(tilt.angle), axis: tilt.axis, perspective: 0)
        }
        // Stroke is centered on the path and the neon blur paints outside it.
        .padding(outerWidth * 0.9)
        .padding(.bottom, size < 180 ? 2 : 8)
        .animation(.easeInOut(duration: 0.4), value: percent)
    }

    /// One channel per ring, same width as the neon tube.
    private func groove(width: CGFloat) -> some View {
        Circle()
            .stroke(
                LinearGradient(
                    colors: [Color.white.opacity(0.16), Color.black.opacity(0.45)],
                    startPoint: .top,
                    endPoint: .bottom
                ),
                lineWidth: width
            )
    }
}

/// Subtle tick marks embedded in a gauge track, starting at 12 o'clock and running clockwise.
/// 40 ticks, one every 2.5%. The four hour ticks (12, 3, 6, 9) are longer. Lit ticks are dark, empty-track ticks are light.
struct GaugeTicks: View {
    /// Outer edge of the track; ticks point inward from here.
    let radius: CGFloat
    /// Layout size of the gauge. The ticks are drawn in an overlay so they never change the layout.
    let side: CGFloat
    /// Fraction (0...1) of the ring that is lit.
    var filled: Double = 0
    var ticks: Int = 40

    var body: some View {
        Color.clear
            .frame(width: side, height: side)
            .overlay {
                // Bigger than the gauge on purpose: a Canvas clips to its frame, which would cut off ticks.
                Canvas { ctx, sz in
                    let c = CGPoint(x: sz.width / 2, y: sz.height / 2)
                    for i in 0..<ticks {
                        // Hour ticks (12, 3, 6, 9 o'clock) are longer and 1 px wider; the rest stay short and thin.
                        let length: CGFloat = i % 10 == 0 ? 11 : 6
                        let angle = Double(i) / Double(ticks) * 2 * .pi - .pi / 2
                        let dx = CGFloat(cos(angle)), dy = CGFloat(sin(angle))
                        var path = Path()
                        path.move(to: CGPoint(x: c.x + dx * radius, y: c.y + dy * radius))
                        path.addLine(to: CGPoint(x: c.x + dx * (radius - length),
                                                 y: c.y + dy * (radius - length)))
                        let lit = Double(i) / Double(ticks) < filled
                        let color: Color = lit ? Color.black.opacity(0.1) : Color.white.opacity(0.14)
                        ctx.stroke(path, with: .color(color), lineWidth: i % 10 == 0 ? 2 : 1)
                    }
                }
                .frame(width: radius * 2 + 24, height: radius * 2 + 24)
            }
            .allowsHitTesting(false)
    }
}

/// A neon tube: a bright white core inside a colored glow.
struct NeonArc: View {
    let fraction: Double
    let color: Color
    let lineWidth: CGFloat
    let glow: CGFloat

    var body: some View {
        ZStack {
            arc(color, width: lineWidth).blur(radius: glow).opacity(0.9)
            arc(color, width: lineWidth).blur(radius: glow / 3).opacity(0.8)
            arc(color, width: lineWidth)
            arc(.white, width: lineWidth * 0.3).opacity(0.85)
        }
    }

    private func arc(_ c: Color, width: CGFloat) -> some View {
        Circle()
            .trim(from: 0, to: max(min(fraction, 1), 0))
            .stroke(c, style: StrokeStyle(lineWidth: width, lineCap: .round))
            .rotationEffect(.degrees(-90))
    }
}

struct ChartCard<Content: View>: View {
    let title: String
    let detail: String
    @ViewBuilder var content: Content
    @Environment(\.compactLayout) private var compact

    var body: some View {
        VStack(alignment: .leading, spacing: compact ? 5 : 8) {
            HStack {
                Text(title)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                Spacer()
                Text(detail)
                    .font(.caption2)
                    .foregroundStyle(.tertiary)
                    .lineLimit(1)
            }
            content
                .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
        .padding(compact ? 8 : 10)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .background(RoundedRectangle(cornerRadius: 10).fill(Color.primary.opacity(0.05)))
        // Clip the neon glow (shadows/blur) so it can't bleed into neighboring cards.
        .clipShape(RoundedRectangle(cornerRadius: 10))
    }
}

struct DailySpendChart: View {
    let days: [DaySpend]
    var height: CGFloat = 140

    /// Width of one day slot; the number of visible days is derived from the available width.
    private let slotWidth: CGFloat = 44

    var body: some View {
        GeometryReader { geo in
            chartView(visibleDays(width: geo.size.width))
        }
        .frame(height: height)
    }

    private func chartView(_ data: [DaySpend]) -> some View {
        Chart(data) { day in
            BarMark(
                x: .value("Day", day.date, unit: .day),
                y: .value("Cost", day.cost),
                width: .ratio(0.55)
            )
            .cornerRadius(12) // about half the bar width, so the tip is fully round like a tube
            .foregroundStyle(Palette.tube(Palette.month, verticalBar: true))
            .shadow(color: Palette.month.opacity(0.95), radius: 8)
        }
        .chartYAxis {
            AxisMarks(position: .leading, values: .automatic(desiredCount: 3)) { value in
                AxisGridLine(stroke: StrokeStyle(lineWidth: 0.5))
                AxisValueLabel {
                    if let v = value.as(Double.self) {
                        Text(Money.fmt(v)).font(.caption2)
                    }
                }
            }
        }
        .chartXAxis {
            AxisMarks(values: .stride(by: .day, count: 1)) { _ in
                AxisValueLabel(format: .dateTime.month(.abbreviated).day(), centered: true)
                    .font(.caption2)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    /// The most recent days ending today, as many as fit the width (missing days are zero).
    private func visibleDays(width: CGFloat) -> [DaySpend] {
        let cal = Calendar.current
        let today = cal.startOfDay(for: Date())
        let byDay = Dictionary(days.map { (cal.startOfDay(for: $0.date), $0) },
                               uniquingKeysWith: { a, _ in a })
        let plotWidth = max(width - 50, slotWidth) // leave room for the y-axis labels
        let count = max(3, Int(plotWidth / slotWidth))
        return (0..<count).reversed().compactMap { offset -> DaySpend? in
            guard let d = cal.date(byAdding: .day, value: -offset, to: today) else { return nil }
            return byDay[d] ?? DaySpend(date: d, cost: 0, count: 0)
        }
    }
}

struct ModelSpendChart: View {
    let models: [NamedCost]
    var height: CGFloat = 150
    @Environment(\.compactLayout) private var compact

    var body: some View {
        let maxCost = self.maxCost
        let barH: CGFloat = compact ? 7 : 9
        // Scroll instead of overflowing: on short windows the rows used to spill over the card title.
        ScrollView(.vertical, showsIndicators: false) {
        VStack(alignment: .leading, spacing: compact ? 5 : 8) {
            ForEach(Array(models.enumerated()), id: \.element.name) { index, row in
                VStack(alignment: .leading, spacing: compact ? 2 : 4) {
                    HStack(alignment: .firstTextBaseline, spacing: 6) {
                        Text(Labels.model(row.name))
                            .font(.caption2)
                            .lineLimit(1)
                            .truncationMode(.middle)
                        Spacer(minLength: 4)
                        Text(Money.fmt(row.cost))
                            .font(.caption2.monospacedDigit().weight(.medium))
                            .foregroundStyle(.secondary)
                    }
                    GeometryReader { geo in
                        let w = max(8, geo.size.width * CGFloat(row.cost / maxCost))
                        Capsule()
                            .fill(Palette.tube(Palette.series(index), verticalBar: false))
                            .frame(width: w, height: barH)
                            .shadow(color: Palette.series(index).opacity(0.7), radius: compact ? 4 : 5)
                    }
                    .frame(height: barH)
                }
            }
            Spacer(minLength: 0)
        }
        .frame(maxWidth: .infinity, alignment: .top)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .frame(minHeight: height)
    }

    private var maxCost: Double {
        max(models.map(\.cost).max() ?? 1, 0.01)
    }
}

struct RequestSparkline: View {
    let points: [RequestPoint]
    var height: CGFloat = 90
    var onSelect: (String) -> Void = { _ in }
    /// Event id highlighted from elsewhere (e.g. hovering a row in "Recent requests").
    var externalHighlight: String? = nil
    @State private var hovered: RequestPoint?

    var body: some View {
        Chart(points) { point in
            LineMark(
                x: .value("Time", point.date),
                y: .value("Cost", point.cost)
            )
            .interpolationMethod(.catmullRom)
            .lineStyle(StrokeStyle(lineWidth: 2.5, lineCap: .round, lineJoin: .round))
            .foregroundStyle(Palette.month)
            PointMark(
                x: .value("Time", point.date),
                y: .value("Cost", point.cost)
            )
            .foregroundStyle(activeId == point.id ? Color.white : Palette.month)
            .symbolSize(activeId == point.id ? 80 : 32)
            .shadow(color: activeId == point.id ? Palette.month : .clear, radius: 6)
        }
        .chartYAxis {
            AxisMarks(position: .leading, values: .automatic(desiredCount: 3)) { value in
                AxisGridLine(stroke: StrokeStyle(lineWidth: 0.5))
                AxisValueLabel {
                    if let v = value.as(Double.self) {
                        Text(Money.fmt(v)).font(.caption2)
                    }
                }
            }
        }
        .chartXAxis {
            AxisMarks(values: .automatic(desiredCount: 4)) { _ in
                AxisValueLabel(format: .dateTime.hour().minute())
                    .font(.caption2)
            }
        }
        .chartYScale(domain: 0...yMax)
        .chartOverlay { proxy in
            GeometryReader { geo in
                let plot = proxy.plotFrame.map { geo[$0] } ?? geo.frame(in: .local)
                Rectangle()
                    .fill(Color.clear)
                    .contentShape(Rectangle())
                    .onContinuousHover { phase in
                        switch phase {
                        case .active(let loc):
                            // Only react when the pointer is actually near a dot. Otherwise the
                            // active dot and tooltip jump around while moving across empty space.
                            // Same rule as the click: the nearest dot within 20 pt of the pointer.
                            let next = point(near: loc, origin: plot.origin, proxy: proxy, maxDistance: 20)
                            if next?.id != hovered?.id { hovered = next }
                        case .ended:
                            hovered = nil
                        }
                    }
                    .gesture(
                        SpatialTapGesture().onEnded { value in
                            // Generous radius so a slightly-off click still lands on a dot.
                            if let hit = point(near: value.location, origin: plot.origin, proxy: proxy, maxDistance: 18) {
                                onSelect(hit.id)
                            }
                        }
                    )
                    .overlay(alignment: .topLeading) {
                        if let hovered, let x = proxy.position(forX: hovered.date) {
                            tooltip(for: hovered)
                                .allowsHitTesting(false)
                                .offset(
                                    x: min(max(plot.origin.x + x - 70, 4), max(4, plot.maxX - 144)),
                                    y: plot.origin.y + 6
                                )
                        }
                    }
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .frame(minHeight: height)
    }

    private var yMax: Double {
        max((points.map(\.cost).max() ?? 0) * 1.15, 0.5)
    }

    /// The dot to show as active: the one under the pointer, otherwise the one hovered in the request list.
    private var activeId: String? { hovered?.id ?? externalHighlight }

    /// Nearest dot in 2D (not just by time), so dense clusters resolve to the dot actually clicked.
    private func point(near loc: CGPoint, origin: CGPoint, proxy: ChartProxy, maxDistance: CGFloat) -> RequestPoint? {
        let target = CGPoint(x: loc.x - origin.x, y: loc.y - origin.y)
        var best: (point: RequestPoint, distance: CGFloat)?
        for p in points {
            guard let x = proxy.position(forX: p.date), let y = proxy.position(forY: p.cost) else { continue }
            let d = hypot(x - target.x, y - target.y)
            guard d <= maxDistance else { continue }
            if best == nil || d < best!.distance { best = (p, d) }
        }
        return best?.point
    }

    private func tooltip(for point: RequestPoint) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(point.model)
                .font(.caption.weight(.semibold))
            Text(point.free ? "Free · \(Dates.clock.string(from: point.date))" : "\(Money.fmt(point.cost)) · \(Dates.clock.string(from: point.date))")
                .font(.caption2)
                .foregroundStyle(.secondary)
        }
        .padding(.horizontal, 8)
        .padding(.vertical, 5)
        .background(.thinMaterial, in: RoundedRectangle(cornerRadius: 6))
        .overlay(RoundedRectangle(cornerRadius: 6).stroke(Color.primary.opacity(0.12), lineWidth: 1))
        .frame(width: 140, alignment: .leading)
    }
}

struct RecentPager: View {
    @ObservedObject var model: UsageModel
    var height: CGFloat
    @Environment(\.compactLayout) private var compact

    var body: some View {
        VStack(alignment: .leading, spacing: compact ? 5 : 8) {
            HStack(spacing: 8) {
                Text("Recent requests")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                Spacer()
                Button {
                    model.pageNewer()
                } label: {
                    Image(systemName: "chevron.left")
                }
                .disabled(!model.canPageNewer)
                .help("Newer")
                Text(model.pageLabel)
                    .font(.caption2.monospacedDigit())
                    .foregroundStyle(.secondary)
                Button {
                    model.pageOlder()
                } label: {
                    Image(systemName: "chevron.right")
                }
                .disabled(!model.canPageOlder)
                .help("Older")
            }
            .buttonStyle(.borderless)

            if model.pagedEvents.isEmpty {
                Text("No recent requests yet.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            } else {
                VStack(spacing: compact ? 4 : 6) {
                    ForEach(model.pagedEvents, id: \.eventId) { event in
                        RecentRow(event: event, highlighted: event.eventId == model.highlightedEventId)
                            .onHover { hovering in
                                model.hoverEventId = hovering ? event.eventId : nil
                            }
                    }
                }
            }
            Spacer(minLength: 0)
        }
        .padding(compact ? 8 : 10)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .frame(minHeight: height + (compact ? 24 : 36))
        .background(RoundedRectangle(cornerRadius: 10).fill(Color.primary.opacity(0.05)))
    }
}

struct StatTile: View {
    let title: String
    let value: String
    let detail: String?
    var valueColor: Color = .primary
    @Environment(\.compactLayout) private var compact

    var body: some View {
        VStack(alignment: .leading, spacing: compact ? 1 : 3) {
            Text(title)
                .font(compact ? .caption2 : .caption)
                .foregroundStyle(.secondary)
            Text(value)
                .font(compact ? .callout.weight(.semibold) : .title3.weight(.semibold))
                .monospacedDigit()
                .foregroundStyle(valueColor)
                .minimumScaleFactor(0.7)
                .lineLimit(1)
            if let detail {
                Text(detail)
                    .font(.caption2)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(compact ? 6 : 10)
        .background(RoundedRectangle(cornerRadius: 8).fill(Color.primary.opacity(0.05)))
    }
}

struct BreakdownRow: View {
    let title: String
    let detail: String
    let value: String
    let fraction: Double

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack {
                Text(title)
                    .font(.caption.weight(.medium))
                    .lineLimit(1)
                    .truncationMode(.middle)
                Spacer(minLength: 6)
                Text(detail)
                    .font(.caption2)
                    .foregroundStyle(.secondary)
                Text(value)
                    .font(.caption.weight(.semibold))
                    .monospacedDigit()
            }
            GeometryReader { geo in
                ZStack(alignment: .leading) {
                    Capsule().fill(Color.primary.opacity(0.08))
                    Capsule()
                        .fill(Palette.month.opacity(0.85))
                        .frame(width: max(4, geo.size.width * min(max(fraction, 0), 1)))
                }
            }
            .frame(height: 4)
        }
        .padding(.vertical, 2)
    }
}

/// One row in the recent-requests list: model, tokens, cost, and time.
struct RecentRow: View {
    let event: UsageEvent
    var highlighted = false
    @Environment(\.compactLayout) private var compact

    var body: some View {
        HStack(alignment: compact ? .center : .top, spacing: compact ? 6 : 8) {
            VStack(alignment: .leading, spacing: 2) {
                HStack(spacing: 6) {
                    Text(Labels.model(event.model))
                        .font(.caption.weight(.medium))
                        .lineLimit(1)
                        .truncationMode(.middle)
                    if !compact {
                        Text(Labels.kind(event.kind))
                            .font(.system(size: 9, weight: .medium))
                            .padding(.horizontal, 5)
                            .padding(.vertical, 1)
                            .background(Capsule().fill(Color.primary.opacity(0.08)))
                            .foregroundStyle(.secondary)
                    }
                    if event.isHeadless == true {
                        Image(systemName: "moon.zzz")
                            .font(.system(size: 9))
                            .foregroundStyle(.secondary)
                            .help("Background agent")
                    }
                }
                if !compact {
                    Text(tokenLine)
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                }
            }
            Spacer(minLength: 4)
            VStack(alignment: .trailing, spacing: 2) {
                Text(cost)
                    .font(.caption.weight(.semibold))
                    .monospacedDigit()
                if let date = event.date {
                    Text(Dates.stamp.string(from: date))
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                }
            }
        }
        .padding(compact ? 5 : 8)
        .background(
            RoundedRectangle(cornerRadius: 8)
                .fill(highlighted ? Palette.month.opacity(0.22) : Color.primary.opacity(0.05))
        )
        .overlay(
            RoundedRectangle(cornerRadius: 8)
                .stroke(highlighted ? Palette.month : Color.clear, lineWidth: 1.5)
        )
        .animation(.easeInOut(duration: 0.2), value: highlighted)
    }

    private var cost: String {
        if event.billedCents > 0 { return Money.cents(event.billedCents) }
        return event.isFree ? "Free" : "$0.00"
    }

    /// Anthropic (and others) put most of the prompt in cacheReadTokens.
    /// inputTokens is only the new, uncached tokens — often a handful.
    private var tokenLine: String {
        let tu = event.tokenUsage
        let input = tu?.inputTokens ?? 0
        let output = tu?.outputTokens ?? 0
        let cache = tu?.cacheReadTokens ?? 0
        if cache > 0 {
            return "in \(Counts.short(input)) · cache \(Counts.short(cache)) · out \(Counts.short(output))"
        }
        return "in \(Counts.short(input)) · out \(Counts.short(output))"
    }
}

// MARK: - Menu bar

/// Small two-ring icon for the menu bar: outer = usage, inner = month progress.
struct MenuRing: View {
    let usage: Double
    let month: Double?

    var body: some View {
        ZStack {
            Circle().stroke(Color.gray.opacity(0.35), lineWidth: 2)
            NeonArc(fraction: usage, color: Palette.usage(usage), lineWidth: 2, glow: 1)

            if let month {
                Circle().stroke(Color.gray.opacity(0.35), lineWidth: 1.6).padding(3.2)
                NeonArc(fraction: month, color: Palette.month, lineWidth: 1.6, glow: 1)
                    .padding(3.2)
            }
        }
        .frame(width: 18, height: 18)
    }
}

enum MenuIcon {
    @MainActor
    static func image(usage: Double, month: Double?) -> NSImage? {
        let renderer = ImageRenderer(content: MenuRing(usage: usage, month: month))
        renderer.scale = 2
        let image = renderer.nsImage
        image?.isTemplate = false
        return image
    }
}

// MARK: - Model

struct UsageSnapshot {
    let used: Double        // dollars
    let limit: Double       // dollars
    let remaining: Double?  // dollars
    let cycleStart: Date?
    let cycleEnd: Date?
    let plan: String?
    let limitType: String?
    let isUnlimited: Bool
    let statusMessage: String?
    let onDemandEnabled: Bool
    let onDemandUsed: Double?
    let onDemandLimit: Double?
    let updatedAt: Date

    var percent: Double {
        if isUnlimited { return 0 }
        return limit > 0 ? used / limit * 100 : 0
    }

    var resetDate: String? { cycleEnd.map { Dates.shortDate.string(from: $0) } }

    func timeFraction(at now: Date) -> Double? {
        guard let s = cycleStart, let e = cycleEnd, e > s else { return nil }
        return min(max(now.timeIntervalSince(s) / e.timeIntervalSince(s), 0), 1)
    }

    /// Whole days into the cycle, counting today as day 1.
    func elapsedDays(at now: Date) -> (elapsed: Int, total: Int)? {
        guard let s = cycleStart, let e = cycleEnd, e > s else { return nil }
        let total = max(Int(e.timeIntervalSince(s) / 86400), 1)
        let elapsed = min(max(Int(now.timeIntervalSince(s) / 86400) + 1, 1), total)
        return (elapsed, total)
    }

    /// End-of-cycle spend if every remaining day looks like the days so far.
    /// Uses calendar days, not wall-clock hours, so day 1 does not get multiplied
    /// by a 2% time fraction into a nonsense number.
    func projected(at now: Date) -> Double? {
        guard !isUnlimited, let days = elapsedDays(at: now) else { return nil }
        return used / Double(days.elapsed) * Double(days.total)
    }

    func projectedDetail(at now: Date) -> String {
        guard let projected = projected(at: now), let days = elapsedDays(at: now) else {
            return "Need more data"
        }
        if days.elapsed <= 2 {
            return projected > limit ? "if every day is like today" : "at today's pace"
        }
        return projected > limit ? "Over pace" : "On track"
    }

    func resetsIn(at now: Date) -> String {
        guard let e = cycleEnd else { return "—" }
        let secs = max(Int(e.timeIntervalSince(now)), 0)
        let d = secs / 86400
        let h = (secs % 86400) / 3600
        let m = (secs % 3600) / 60
        return d > 0 ? "\(d)d \(h)h" : "\(h)h \(m)m"
    }

    func dayText(at now: Date) -> String {
        guard let s = cycleStart, let e = cycleEnd else { return "—" }
        let total = max(Int(e.timeIntervalSince(s) / 86400), 1)
        let day = min(max(Int(now.timeIntervalSince(s) / 86400) + 1, 1), total)
        return "Day \(day) of \(total)"
    }
}

struct NamedCost {
    let name: String
    let cost: Double
    let count: Int
}

struct DaySpend: Identifiable {
    let date: Date
    let cost: Double
    let count: Int
    var id: Date { date }
    var label: String { Dates.day.string(from: date) }
}

struct RequestPoint: Identifiable {
    let id: String
    let date: Date
    let cost: Double
    let model: String
    let free: Bool
}

struct ChatCost {
    let id: String
    let title: String
    let cost: Double
    let count: Int
}

struct EventStats {
    let sampleCount: Int
    let cycleEventCount: Int
    let todayCost: Double
    let todayCount: Int
    let lastTenCost: Double
    let lastTenDetail: String
    let avgCost: Double
    let cachePercent: Double?
    let sampleCost: Double
    let creditCost: Double
    let tokenFee: Double
    let headlessCount: Int
    let models: [NamedCost]
    let kinds: [NamedCost]
    let chats: [ChatCost]
    let days: [DaySpend]
    let requestPoints: [RequestPoint]
    let todayPoints: [RequestPoint]

    var maxModelCost: Double { models.map(\.cost).max() ?? 0 }
    var maxChatCost: Double { chats.map(\.cost).max() ?? 0 }
    var maxDayCost: Double { days.map(\.cost).max() ?? 0 }

    static func build(events: [UsageEvent], totalCount: Int, cycleStart: Date?, cycleEnd: Date?) -> EventStats {
        let recent = Array(events.prefix(10))
        let lastTenCharged = recent.reduce(0.0) { $0 + $1.billedCents } / 100
        let today = events.filter { $0.date.map { Calendar.current.isDateInToday($0) } ?? false }

        var inTok = 0, cacheTok = 0
        var credit = 0.0, fee = 0.0
        var headless = 0
        var byModel: [String: (Double, Int)] = [:]
        var byKind: [String: (Double, Int)] = [:]
        var byChat: [String: (Double, Int, String)] = [:]
        var byDay: [Date: (Double, Int)] = [:]
        let calendar = Calendar.current

        for e in events {
            let dollars = e.billedCents / 100
            inTok += e.tokenUsage?.inputTokens ?? 0
            cacheTok += e.tokenUsage?.cacheReadTokens ?? 0
            credit += e.creditConsumedCents ?? 0
            fee += e.cursorTokenFee ?? 0
            if e.isHeadless == true { headless += 1 }

            // Include free-credit calls too: they still draw down the plan's usage.
            let model = e.model ?? "Unknown"
            let m = byModel[model] ?? (0, 0)
            byModel[model] = (m.0 + e.consumedCents / 100, m.1 + 1)

            let kind = Labels.kind(e.kind)
            let k = byKind[kind] ?? (0, 0)
            byKind[kind] = (k.0 + dollars, k.1 + 1)

            if let cid = e.conversationId, cid != "null", !cid.isEmpty {
                let c = byChat[cid] ?? (0, 0, model)
                byChat[cid] = (c.0 + dollars, c.1 + 1, c.2)
            }

            if let day = e.date.map({ calendar.startOfDay(for: $0) }) {
                let d = byDay[day] ?? (0, 0)
                byDay[day] = (d.0 + dollars, d.1 + 1)
            }
        }

        let sampleCost = events.reduce(0.0) { $0 + $1.billedCents } / 100
        let cachePct: Double? = {
            let den = inTok + cacheTok
            return den > 0 ? Double(cacheTok) / Double(den) * 100 : nil
        }()

        let models = byModel
            .map { NamedCost(name: $0.key, cost: $0.value.0, count: $0.value.1) }
            .sorted { $0.cost > $1.cost }
            .filter { $0.cost > 0 }
            .prefix(6)

        let kinds = byKind
            .map { NamedCost(name: $0.key, cost: $0.value.0, count: $0.value.1) }
            .sorted { $0.cost > $1.cost }

        let chats = byChat
            .map { ChatCost(id: $0.key,
                            title: Labels.model($0.value.2),
                            cost: $0.value.0,
                            count: $0.value.1) }
            .sorted { $0.cost > $1.cost }
            .prefix(5)

        let firstDay = byDay.keys.min() ?? calendar.startOfDay(for: cycleStart ?? Date())
        var cursor = firstDay
        let lastPad = calendar.date(byAdding: .day, value: 6, to: firstDay) ?? firstDay
        while cursor <= lastPad {
            if byDay[cursor] == nil { byDay[cursor] = (0, 0) }
            guard let next = calendar.date(byAdding: .day, value: 1, to: cursor) else { break }
            cursor = next
        }

        let daysChronological = byDay.keys.sorted().map { day in
            let v = byDay[day]!
            return DaySpend(date: day, cost: v.0, count: v.1)
        }

        let requestPoints = recent.reversed().compactMap { event -> RequestPoint? in
            guard let date = event.date else { return nil }
            return RequestPoint(id: event.eventId, date: date, cost: event.billedCents / 100,
                                model: Labels.model(event.model), free: event.isFree)
        }

        let todayChronological = today.reversed()
        let todayPoints = todayChronological.compactMap { event -> RequestPoint? in
            guard let date = event.date else { return nil }
            return RequestPoint(id: event.eventId, date: date, cost: event.billedCents / 100,
                                model: Labels.model(event.model), free: event.isFree)
        }

        return EventStats(
            sampleCount: events.count,
            cycleEventCount: totalCount,
            todayCost: today.reduce(0.0) { $0 + $1.billedCents } / 100,
            todayCount: today.count,
            lastTenCost: lastTenCharged,
            lastTenDetail: recent.isEmpty ? "no data" : "\(recent.count) requests",
            avgCost: events.isEmpty ? 0 : sampleCost / Double(events.count),
            cachePercent: cachePct,
            sampleCost: sampleCost,
            creditCost: credit / 100,
            tokenFee: fee / 100,
            headlessCount: headless,
            models: Array(models),
            kinds: kinds,
            chats: Array(chats),
            days: daysChronological,
            requestPoints: requestPoints,
            todayPoints: todayPoints)
    }
}

@MainActor
final class UsageModel: ObservableObject {
    @Published var snapshot: UsageSnapshot?
    @Published var errorMessage: String?
    @Published private(set) var menuIcon: NSImage?
    @Published var recentEvents: [UsageEvent] = []
    @Published var stats: EventStats?
    @Published var layout = PanelLayout.fallback
    @Published var requestPage = 0
    @Published var highlightedEventId: String?
    /// Set while the pointer is over a row in "Recent requests"; lights up its chart dot.
    @Published var hoverEventId: String?
    @Published private(set) var token: String = Keychain.load() ?? ""
    private var highlightToken = 0

    private var pageSize: Int { layout.tight ? 3 : 5 }

    /// Recent requests with log-only companion records removed.
    var visibleRecentEvents: [UsageEvent] { recentEvents.filter { !$0.isLogOnly } }

    var pagedEvents: [UsageEvent] {
        Array(visibleRecentEvents.dropFirst(requestPage * pageSize).prefix(pageSize))
    }

    var pageCount: Int { max(1, Int(ceil(Double(visibleRecentEvents.count) / Double(pageSize)))) }
    var pageLabel: String { "\(requestPage + 1)/\(pageCount)" }
    var canPageOlder: Bool { requestPage + 1 < pageCount }
    var canPageNewer: Bool { requestPage > 0 }

    func pageOlder() {
        if canPageOlder { requestPage += 1 }
    }

    func pageNewer() {
        if canPageNewer { requestPage -= 1 }
    }

    func jumpToEvent(id: String) {
        guard let idx = visibleRecentEvents.firstIndex(where: { $0.eventId == id }) else { return }
        requestPage = idx / pageSize
        highlightToken += 1
        let token = highlightToken
        highlightedEventId = id
        Task { @MainActor in
            try? await Task.sleep(nanoseconds: 2_000_000_000)
            if highlightToken == token { highlightedEventId = nil }
        }
    }

    let login = LoginController()
    private var timer: Timer?

    var menuTitle: String {
        if let s = snapshot {
            if s.isUnlimited { return "∞" }
            return "\(Int(s.percent.rounded()))%"
        }
        return errorMessage == nil ? "…" : "!"
    }

    init() {
        refresh()
        timer = Timer.scheduledTimer(withTimeInterval: 300, repeats: true) { [weak self] _ in
            Task { @MainActor in self?.refresh() }
        }
    }

    func signIn() {
        login.open { [weak self] token in
            self?.storeToken(token)
        }
    }

    private func storeToken(_ newToken: String) {
        let trimmed = newToken.trimmingCharacters(in: .whitespacesAndNewlines)
        token = trimmed
        Keychain.save(trimmed)
        refresh()
    }

    func refresh() {
        guard !token.isEmpty else {
            errorMessage = "Sign in to get started."
            return
        }
        Task {
            do {
                let summary = try await UsageAPI.fetch(token: token)
                let overall = summary.individualUsage?.overall
                let unlimited = summary.isUnlimited ?? false
                let used = (overall?.used ?? 0) / 100
                let limit = (overall?.limit ?? 0) / 100
                if !unlimited && limit <= 0 { throw UsageError.noPlanData }

                let onDemand = summary.teamUsage?.onDemand
                let snap = UsageSnapshot(
                    used: used,
                    limit: limit,
                    remaining: overall?.remaining.map { $0 / 100 },
                    cycleStart: Dates.iso(summary.billingCycleStart),
                    cycleEnd: Dates.iso(summary.billingCycleEnd),
                    plan: summary.membershipType,
                    limitType: summary.limitType,
                    isUnlimited: unlimited,
                    statusMessage: summary.autoModelSelectedDisplayMessage
                        ?? summary.namedModelSelectedDisplayMessage,
                    onDemandEnabled: onDemand?.enabled ?? false,
                    onDemandUsed: onDemand?.used.map { $0 / 100 },
                    onDemandLimit: onDemand?.limit.map { $0 / 100 },
                    updatedAt: Date())
                snapshot = snap
                menuIcon = MenuIcon.image(usage: snap.percent / 100,
                                          month: snap.timeFraction(at: Date()))
                errorMessage = nil

                do {
                    let page = try await UsageAPI.fetchCycleEvents(
                        token: token,
                        start: snap.cycleStart,
                        end: snap.cycleEnd)
                    recentEvents = page.events
                    requestPage = 0
                    stats = EventStats.build(events: page.events,
                                            totalCount: page.total,
                                            cycleStart: snap.cycleStart,
                                            cycleEnd: snap.cycleEnd)
                } catch {}
            } catch let err as UsageError {
                errorMessage = err.message
            } catch {
                errorMessage = "Could not reach Cursor. Showing last known value."
            }
        }
    }
}

// MARK: - API

struct UsageSummary: Decodable {
    struct Individual: Decodable { let overall: Plan? }
    struct TeamUsage: Decodable { let onDemand: Plan? }
    struct Plan: Decodable {
        let enabled: Bool?
        let used: Double?
        let limit: Double?
        let remaining: Double?
    }
    let billingCycleStart: String?
    let billingCycleEnd: String?
    let membershipType: String?
    let limitType: String?
    let isUnlimited: Bool?
    let autoModelSelectedDisplayMessage: String?
    let namedModelSelectedDisplayMessage: String?
    let individualUsage: Individual?
    let teamUsage: TeamUsage?
}

struct UsageEventsResponse: Decodable {
    let totalUsageEventsCount: Int?
    let usageEventsDisplay: [UsageEvent]?
}

struct UsageEvent: Decodable {
    struct Tokens: Decodable {
        let inputTokens: Int?
        let outputTokens: Int?
        let cacheReadTokens: Int?
        let cacheWriteTokens: Int?
        let totalCents: Double?
    }
    let timestamp: String
    let model: String?
    let kind: String?
    let chargedCents: Double?
    let creditConsumedCents: Double?
    let cursorTokenFee: Double?
    let isHeadless: Bool?
    let isChargeable: Bool?
    let conversationId: String?
    let usageEventId: String?
    let tokenUsage: Tokens?

    var eventId: String { usageEventId ?? "\(timestamp)-\(model ?? "")" }

    var date: Date? {
        guard let ms = Double(timestamp) else { return nil }
        return Date(timeIntervalSince1970: ms / 1000)
    }

    /// Dollars that actually hit the bill. Included / free-credit calls are 0,
    /// even when Cursor still reports a notional model cost.
    var billedCents: Double {
        if isFree { return 0 }
        return max(chargedCents ?? 0, 0)
    }

    /// Companion record Cursor logs next to a real request: no tokens and nothing charged.
    /// Hidden from the Recent requests list (totals are unaffected).
    var isLogOnly: Bool {
        let t = tokenUsage
        // Summed in steps: older Swift compilers time out on this as one expression.
        var tokens = t?.inputTokens ?? 0
        tokens += t?.outputTokens ?? 0
        tokens += t?.cacheReadTokens ?? 0
        tokens += t?.cacheWriteTokens ?? 0
        return tokens == 0 && billedCents == 0
    }

    /// Everything this call took out of the plan: cash charged plus included credit used.
    /// This is what the plan total ("used") adds up to.
    var consumedCents: Double {
        max(chargedCents ?? 0, 0) + max(creditConsumedCents ?? 0, 0)
    }

    var isFree: Bool {
        if isChargeable == false { return true }
        switch kind {
        case "USAGE_EVENT_KIND_FREE_CREDIT",
             "USAGE_EVENT_KIND_INCLUDED_IN_BUSINESS",
             "USAGE_EVENT_KIND_INCLUDED_IN_ULTRA",
             "USAGE_EVENT_KIND_INCLUDED_IN_PRO":
            return (chargedCents ?? 0) <= 0
        default:
            return false
        }
    }
}

enum UsageError: Error {
    case unauthorized
    case http(Int)
    case noPlanData

    var message: String {
        switch self {
        case .unauthorized: return "Session expired. Click Sign in again."
        case .http(let code): return "Server returned HTTP \(code)."
        case .noPlanData: return "No usage found in the response."
        }
    }
}

enum UsageAPI {
    static func fetch(token: String) async throws -> UsageSummary {
        var req = URLRequest(url: URL(string: "https://cursor.com/api/usage-summary")!)
        req.setValue("WorkosCursorSessionToken=\(token)", forHTTPHeaderField: "Cookie")
        req.timeoutInterval = 20

        let (data, resp) = try await URLSession.shared.data(for: req)
        guard let http = resp as? HTTPURLResponse else { throw UsageError.http(0) }
        if http.statusCode == 401 || http.statusCode == 403 { throw UsageError.unauthorized }
        guard http.statusCode == 200 else { throw UsageError.http(http.statusCode) }
        return try JSONDecoder().decode(UsageSummary.self, from: data)
    }

    static func fetchCycleEvents(token: String, start: Date?, end: Date?, maxPages: Int = 8) async throws -> (events: [UsageEvent], total: Int) {
        var all: [UsageEvent] = []
        var total = 0
        for page in 1...maxPages {
            let result = try await fetchEvents(token: token, page: page, count: 100, start: start, end: end)
            total = result.total
            all.append(contentsOf: result.events)
            if result.events.count < 100 || all.count >= total { break }
        }
        return (all, total)
    }

    static func fetchEvents(token: String, page: Int, count: Int, start: Date?, end: Date?) async throws -> (events: [UsageEvent], total: Int) {
        var req = URLRequest(url: URL(string: "https://cursor.com/api/dashboard/get-filtered-usage-events")!)
        req.httpMethod = "POST"
        req.setValue("WorkosCursorSessionToken=\(token)", forHTTPHeaderField: "Cookie")
        req.setValue("application/json", forHTTPHeaderField: "Content-Type")
        req.setValue("https://cursor.com", forHTTPHeaderField: "Origin")

        var body: [String: Any] = ["pageSize": count, "page": page]
        if let start {
            body["startDate"] = String(Int(start.timeIntervalSince1970 * 1000))
        }
        if let end {
            body["endDate"] = String(Int(end.timeIntervalSince1970 * 1000))
        }
        req.httpBody = try JSONSerialization.data(withJSONObject: body)
        req.timeoutInterval = 20

        let (data, resp) = try await URLSession.shared.data(for: req)
        guard let http = resp as? HTTPURLResponse else { throw UsageError.http(0) }
        if http.statusCode == 401 || http.statusCode == 403 { throw UsageError.unauthorized }
        guard http.statusCode == 200 else { throw UsageError.http(http.statusCode) }
        let decoded = try JSONDecoder().decode(UsageEventsResponse.self, from: data)
        return (decoded.usageEventsDisplay ?? [], decoded.totalUsageEventsCount ?? 0)
    }
}

// MARK: - Token store
// File first so a rebuilt/ad-hoc signed app doesn't ask Keychain on every launch.
// Keychain is only read once, to migrate an existing token.

enum Keychain {
    private static let service = "com.talal.cursorusage"
    private static let account = "WorkosCursorSessionToken"

    private static var baseQuery: [String: Any] {
        [kSecClass as String: kSecClassGenericPassword,
         kSecAttrService as String: service,
         kSecAttrAccount as String: account]
    }

    private static var fileURL: URL {
        let dir = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("Cursomo", isDirectory: true)
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        return dir.appendingPathComponent("session")
    }

    static func load() -> String? {
        if let v = loadFile(), !v.isEmpty { return v }
        guard let v = loadKeychain(), !v.isEmpty else { return nil }
        saveFile(v)
        return v
    }

    static func save(_ value: String) {
        saveFile(value)
    }

    private static func loadFile() -> String? {
        guard let data = try? Data(contentsOf: fileURL) else { return nil }
        return String(data: data, encoding: .utf8)
    }

    private static func saveFile(_ value: String) {
        let url = fileURL
        try? Data(value.utf8).write(to: url, options: .atomic)
        try? FileManager.default.setAttributes([.posixPermissions: 0o600], ofItemAtPath: url.path)
    }

    private static func loadKeychain() -> String? {
        var query = baseQuery
        query[kSecReturnData as String] = true
        query[kSecMatchLimit as String] = kSecMatchLimitOne
        var out: AnyObject?
        guard SecItemCopyMatching(query as CFDictionary, &out) == errSecSuccess,
              let data = out as? Data else { return nil }
        return String(data: data, encoding: .utf8)
    }
}
