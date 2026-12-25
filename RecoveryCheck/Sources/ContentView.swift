import SwiftUI
import UIKit
import UniformTypeIdentifiers

struct ContentView: View {
    @StateObject private var store = HealthStore()
    @State private var showImporter = false

    var body: some View {
        ZStack {
            GlassBackground()

            ScrollView {
                VStack(spacing: 12) {
                    header

                    if let msg = store.errorMessage {
                        Text(msg)
                            .font(.footnote)
                            .foregroundStyle(.red)
                            .frame(maxWidth: .infinity, alignment: .leading)
                    }

                    if store.loaded, let result = store.todayResult {
                        HeroCard(result: result)
                        MetricsGrid(result: result)
                        if !store.weekResults.isEmpty {
                            WeekChart(results: store.weekResults)
                        }
                        footer
                    } else {
                        emptyState
                    }
                }
                .padding(.horizontal, 16)
                .padding(.top, 6)
                .padding(.bottom, 26)
            }
            .refreshable { await store.refresh() }
        }
        .task { await store.start() }
        .fileImporter(
            isPresented: $showImporter,
            allowedContentTypes: [.json],
            allowsMultipleSelection: false
        ) { result in
            if case .success(let urls) = result, let url = urls.first {
                Task { await store.importFile(url) }
            }
        }
        .onOpenURL { url in
            Task { await store.importFile(url) }
        }
    }

    private var emptyState: some View {
        VStack(spacing: 16) {
            Image(systemName: "heart.text.square")
                .font(.system(size: 44))
                .foregroundStyle(.teal)
                .padding(.top, 90)
            Text("还没有健康数据")
                .font(.title3.bold())
            Text("用 iPhone 快捷指令导出健康数据后\n把文件存到“恢复力”App 里\n或点下方按钮导入")
                .font(.subheadline)
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
            Button {
                showImporter = true
            } label: {
                Text("选择 health.json 导入")
                    .font(.subheadline.weight(.semibold))
                    .padding(.horizontal, 22)
                    .frame(height: 44)
                    .glassPill()
            }
            .buttonStyle(.plain)
        }
        .frame(maxWidth: .infinity)
    }

    // MARK: - 顶栏

    private var header: some View {
        HStack(alignment: .center, spacing: 8) {
            VStack(alignment: .leading, spacing: 2) {
                Text("恢复力").font(.system(size: 28, weight: .heavy))
                Text(dateLine).font(.footnote).foregroundStyle(.secondary)
            }
            Spacer()
            Button {
                if let url = URL(string: UIApplication.openSettingsURLString) {
                    UIApplication.shared.open(url)
                }
            } label: {
                Text("设置")
                    .font(.subheadline)
                    .foregroundStyle(.primary)
                    .padding(.horizontal, 14)
                    .frame(height: 38)
                    .glassPill()
            }
            .buttonStyle(.plain)

            Button {
                Task { await store.refresh() }
            } label: {
                Image(systemName: "arrow.clockwise")
                    .font(.system(size: 15, weight: .semibold))
                    .foregroundStyle(.primary)
                    .frame(width: 38, height: 38)
                    .glassPill()
            }
            .buttonStyle(.plain)
            .disabled(store.isLoading)
        }
        .padding(.top, 8)
    }

    private var dateLine: String {
        let f = DateFormatter()
        f.locale = Locale(identifier: "zh_CN")
        f.dateFormat = "M月d日 EEE"
        return f.string(from: Date()) + " · 截至早上"
    }

    private var footer: some View {
        VStack(alignment: .leading, spacing: 2) {
            Text("分数只是基于健康数据的参考，不构成医疗建议。")
            if let t = store.lastUpdated {
                Text("更新于 " + Self.updateFormatter.string(from: t))
            }
        }
        .font(.caption2)
        .foregroundStyle(.secondary)
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.horizontal, 2)
        .padding(.top, 4)
    }

    private static let updateFormatter: DateFormatter = {
        let f = DateFormatter()
        f.locale = Locale(identifier: "zh_CN")
        f.dateFormat = "M月d日 HH:mm"
        return f
    }()
}

// MARK: - 背景：柔和色团（给玻璃提供衬底）

struct GlassBackground: View {
    var body: some View {
        ZStack {
            Color(.systemGroupedBackground)
            blob(Color(red: 0.745, green: 0.875, blue: 1.0), size: 330, x: -130, y: -300)
            blob(Color(red: 0.770, green: 0.950, blue: 0.855), size: 310, x: 150, y: -150)
            blob(Color(red: 1.000, green: 0.880, blue: 0.750), size: 330, x: -120, y: 250)
            blob(Color(red: 0.820, green: 0.845, blue: 1.000), size: 320, x: 150, y: 420)
        }
        .ignoresSafeArea()
    }

    private func blob(_ color: Color, size: CGFloat, x: CGFloat, y: CGFloat) -> some View {
        Circle()
            .fill(color)
            .frame(width: size, height: size)
            .blur(radius: 70)
            .offset(x: x, y: y)
    }
}

// MARK: - 玻璃样式

struct GlassCard: ViewModifier {
    var corner: CGFloat = 26

    func body(content: Content) -> some View {
        let shape = RoundedRectangle(cornerRadius: corner, style: .continuous)
        content
            .background(
                shape.fill(.ultraThinMaterial)
                    .overlay(
                        shape.stroke(
                            LinearGradient(
                                colors: [.white.opacity(0.80), .white.opacity(0.30)],
                                startPoint: .topLeading,
                                endPoint: .bottomTrailing),
                            lineWidth: 1))
                    .shadow(color: Color(red: 0.12, green: 0.22, blue: 0.40).opacity(0.10), radius: 16, x: 0, y: 8)
            )
    }
}

struct GlassPill: ViewModifier {
    func body(content: Content) -> some View {
        content
            .background(.ultraThinMaterial, in: Capsule())
            .overlay(Capsule().stroke(Color.white.opacity(0.7), lineWidth: 1))
            .shadow(color: Color.black.opacity(0.06), radius: 6, x: 0, y: 3)
    }
}

extension View {
    func glassCard(corner: CGFloat = 26) -> some View {
        modifier(GlassCard(corner: corner))
    }

    func glassPill() -> some View {
        modifier(GlassPill())
    }
}

// MARK: - 主卡：分数环 + 结论

struct HeroCard: View {
    let result: ReadinessResult

    var body: some View {
        HStack(spacing: 16) {
            ScoreRing(score: result.score, verdict: result.verdict)

            VStack(alignment: .leading, spacing: 5) {
                Text(result.verdict.rawValue)
                    .font(.system(size: 22, weight: .bold))
                    .foregroundStyle(result.verdict.color)
                Text(adviceText)
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            Spacer(minLength: 0)
        }
        .padding(18)
        .glassCard()
    }

    private var adviceText: String {
        switch result.verdict {
        case .go:
            return "指标都在你自己的正常范围里，按原计划练就行。"
        case .moderate:
            return "把强度降一档：力量减重量或组数，或者改成快走、慢跑、拉伸。"
        case .rest:
            return "今天别上强度。散步、拉伸、早点睡，明天再看。"
        case .noData:
            return "缺少足够数据，暂时给不出结论。"
        }
    }
}

struct ScoreRing: View {
    let score: Int
    let verdict: Verdict

    var body: some View {
        ZStack {
            Circle()
                .stroke(Color.primary.opacity(0.10), lineWidth: 10)
            if verdict != .noData {
                Circle()
                    .trim(from: 0, to: CGFloat(score) / 100)
                    .stroke(verdict.color, style: StrokeStyle(lineWidth: 10, lineCap: .round))
                    .rotationEffect(.degrees(-90))
                    .shadow(color: verdict.color.opacity(0.40), radius: 5)
            }
            VStack(spacing: 1) {
                Text(verdict == .noData ? "--" : "\(score)")
                    .font(.system(size: 32, weight: .bold, design: .rounded))
                    .monospacedDigit()
                Text("分").font(.caption2).foregroundStyle(.secondary)
            }
        }
        .frame(width: 96, height: 96)
    }
}

// MARK: - 指标网格

struct MetricsGrid: View {
    let result: ReadinessResult
    private let columns = [
        GridItem(.flexible(), spacing: 12),
        GridItem(.flexible(), spacing: 12)
    ]

    var body: some View {
        if result.items.isEmpty {
            Text("还没有读到健康数据。请先在「健康」App 里确认有睡眠和心率记录，再到 设置 → 健康 → 数据访问权限与设备 → 恢复力 里把读取权限打开。")
                .font(.footnote)
                .foregroundStyle(.secondary)
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(16)
                .glassCard(corner: 20)
        } else {
            LazyVGrid(columns: columns, spacing: 12) {
                ForEach(result.items) { item in
                    MetricTile(item: item)
                }
                if let load = result.load {
                    LoadTile(load: load)
                }
            }
        }
    }
}

struct MetricTile: View {
    let item: ScoreItem

    var body: some View {
        VStack(alignment: .leading, spacing: 3) {
            HStack {
                Text(item.title).font(.caption).foregroundStyle(.secondary)
                Spacer()
                Circle()
                    .fill(item.weight > 0 ? item.tint : Color.primary.opacity(0.25))
                    .frame(width: 6, height: 6)
            }

            HStack(alignment: .firstTextBaseline, spacing: 3) {
                Text(item.value)
                    .font(.system(size: 25, weight: .bold, design: .rounded))
                    .monospacedDigit()
                if !item.unit.isEmpty {
                    Text(item.unit).font(.caption).foregroundStyle(.secondary)
                }
            }

            HStack(spacing: 4) {
                if let d = item.delta {
                    Text(d)
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(item.tint)
                }
                if let b = item.baseline {
                    Text(b).font(.caption2).foregroundStyle(.secondary)
                }
                if let n = item.note {
                    Text(n)
                        .font(.caption.weight(.medium))
                        .foregroundStyle(item.weight > 0 ? item.tint : Color.secondary)
                }
            }
            .lineLimit(1)
            .minimumScaleFactor(0.75)

            Spacer(minLength: 2)

            GeometryReader { geo in
                ZStack(alignment: .leading) {
                    Capsule().fill(Color.primary.opacity(0.08))
                    if item.weight > 0 {
                        Capsule()
                            .fill(item.tint)
                            .frame(width: max(4, geo.size.width * CGFloat(item.score)))
                    }
                }
            }
            .frame(height: 4)
        }
        .padding(.horizontal, 13)
        .padding(.vertical, 12)
        .frame(maxWidth: .infinity, minHeight: 108, alignment: .leading)
        .glassCard(corner: 20)
    }
}

struct LoadTile: View {
    let load: LoadSummary

    var body: some View {
        VStack(alignment: .leading, spacing: 3) {
            HStack {
                Text("近 7 天锻炼").font(.caption).foregroundStyle(.secondary)
                Spacer()
                Circle().fill(tint).frame(width: 6, height: 6)
            }

            HStack(alignment: .firstTextBaseline, spacing: 3) {
                Text(String(format: "%.0f", load.weekMinutes))
                    .font(.system(size: 25, weight: .bold, design: .rounded))
                    .monospacedDigit()
                Text("分钟").font(.caption).foregroundStyle(.secondary)
            }

            HStack(spacing: 4) {
                Text(deltaText)
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(tint)
                Text(String(format: "平时 %.0f/周", load.weeklyAvg))
                    .font(.caption2)
                    .foregroundStyle(.secondary)
            }
            .lineLimit(1)
            .minimumScaleFactor(0.75)

            Spacer(minLength: 2)

            GeometryReader { geo in
                ZStack(alignment: .leading) {
                    Capsule().fill(Color.primary.opacity(0.08))
                    Capsule()
                        .fill(tint)
                        .frame(width: max(4, geo.size.width * CGFloat(min(load.ratio, 2) / 2)))
                }
            }
            .frame(height: 4)
        }
        .padding(.horizontal, 13)
        .padding(.vertical, 12)
        .frame(maxWidth: .infinity, minHeight: 108, alignment: .leading)
        .glassCard(corner: 20)
    }

    private var deltaText: String {
        let pct = abs(load.deltaPct)
        return (load.deltaPct >= 0 ? "↑" : "↓") + "\(pct)%"
    }

    private var tint: Color {
        if load.ratio > 1.5 { return .red }
        if load.ratio > 1.15 { return .orange }
        if load.ratio < 0.5 { return .orange }
        return .green
    }
}

// MARK: - 近 7 天柱状图

struct WeekChart: View {
    let results: [ReadinessResult]

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Text("近 7 天 · 恢复分").font(.subheadline.weight(.bold))
                Spacer()
                HStack(spacing: 9) {
                    legend(.green, "正常")
                    legend(.orange, "减量")
                    legend(.red, "休息")
                }
            }

            HStack(alignment: .bottom, spacing: 8) {
                ForEach(results) { r in
                    BarColumn(result: r, isToday: r.date == results.last?.date)
                }
            }
        }
        .padding(16)
        .glassCard()
    }

    private func legend(_ color: Color, _ text: String) -> some View {
        HStack(spacing: 3) {
            Circle().fill(color).frame(width: 6, height: 6)
            Text(text).font(.caption2).foregroundStyle(.secondary)
        }
    }
}

struct BarColumn: View {
    let result: ReadinessResult
    let isToday: Bool

    var body: some View {
        VStack(spacing: 4) {
            Text(result.verdict == .noData ? "--" : "\(result.score)")
                .font(.caption2.weight(.bold))
                .foregroundStyle(result.verdict.color)

            ZStack(alignment: .bottom) {
                RoundedRectangle(cornerRadius: 8, style: .continuous)
                    .fill(Color.primary.opacity(0.06))
                RoundedRectangle(cornerRadius: 8, style: .continuous)
                    .fill(result.verdict.color)
                    .frame(height: max(8, CGFloat(result.score) / 100 * 96))
            }
            .frame(height: 96)

            Text(labelText)
                .font(.caption2.weight(isToday ? .bold : .regular))
                .foregroundStyle(isToday ? Color.primary : Color.secondary)
        }
        .frame(maxWidth: .infinity)
    }

    private var labelText: String {
        if isToday { return "今天" }
        let f = DateFormatter()
        f.locale = Locale(identifier: "zh_CN")
        f.dateFormat = "EEE"
        return f.string(from: result.date)
    }
}

// MARK: - 颜色

extension Verdict {
    var color: Color {
        switch self {
        case .go: return .green
        case .moderate: return .orange
        case .rest: return .red
        case .noData: return .gray
        }
    }
}

extension ScoreItem {
    var tint: Color {
        if score >= 0.55 { return .green }
        if score >= 0.35 { return .orange }
        return .red
    }
}
