import Foundation

/// 恢复分计算：把昨晚/昨天的指标和“过去 28 天的个人基线”对比，得到 0~100 分和训练建议
enum ReadinessCalculator {

    private static let calendar = Calendar.current

    static func compute(days: [DayMetrics], target: DayMetrics) -> ReadinessResult {
        guard let windowStart = calendar.date(byAdding: .day, value: -28, to: target.date) else {
            return empty(target)
        }
        // 基线只用目标日之前的 28 天，绝不把当天算进去
        let base = days.filter { $0.date >= windowStart && $0.date < target.date }

        var items: [ScoreItem] = []

        // 1. HRV（SDNN）
        if let v = target.hrv, let st = stats(base.compactMap { $0.hrv }) {
            let s = max(st.sd, st.mean * 0.08, 0.5)
            let z = (v - st.mean) / s
            let pct = (v - st.mean) / max(st.mean, 1) * 100
            items.append(ScoreItem(
                title: "HRV",
                value: String(format: "%.0f", v),
                unit: "ms",
                baseline: String(format: "基线 %.0f", st.mean),
                delta: String(format: "%@%.0f%%", arrow(pct), abs(pct)),
                note: nil,
                score: clamp(0.5 + z * 0.22),
                weight: 30))
        }

        // 2. 静息心率
        if let v = target.restingHR, let st = stats(base.compactMap { $0.restingHR }) {
            let s = max(st.sd, 1.0)
            let z = (v - st.mean) / s
            let d = v - st.mean
            items.append(ScoreItem(
                title: "静息心率",
                value: String(format: "%.0f", v),
                unit: "bpm",
                baseline: String(format: "基线 %.0f", st.mean),
                delta: String(format: "%@%.0f", arrow(d), abs(d)),
                note: nil,
                score: clamp(0.5 - z * 0.25),
                weight: 25))
        }

        // 3. 睡眠
        if let h = target.sleepHours {
            let st = stats(base.compactMap { $0.sleepHours })
            var sc = clamp((h - 3.0) / 4.5)   // 7.5 小时及以上满分，3 小时为 0
            var delta: String? = nil
            if let st = st, st.mean > 0.5 {
                let d = h - st.mean
                delta = String(format: "%@%.1f", arrow(d), abs(d))
                if h < st.mean - 1.0 {
                    sc = clamp(sc - 0.12)
                }
            }
            items.append(ScoreItem(
                title: "睡眠",
                value: String(format: "%.1f", h),
                unit: "小时",
                baseline: st.map { String(format: "基线 %.1f", $0.mean) },
                delta: delta,
                note: nil,
                score: sc,
                weight: 25))
        }

        // 4. 呼吸频率
        if let v = target.respiratoryRate, let st = stats(base.compactMap { $0.respiratoryRate }) {
            let s = max(st.sd, 0.4)
            let z = (v - st.mean) / s
            let d = v - st.mean
            items.append(ScoreItem(
                title: "呼吸频率",
                value: String(format: "%.1f", v),
                unit: "次/分",
                baseline: String(format: "基线 %.1f", st.mean),
                delta: String(format: "%@%.1f", arrow(d), abs(d)),
                note: nil,
                score: clamp(0.5 - z * 0.22),
                weight: 8))
        }

        // 5. 手腕温度
        if let v = target.wristTemp, let st = stats(base.compactMap { $0.wristTemp }) {
            let d = v - st.mean
            let sc = clamp(1.0 - max(0, abs(d) - 0.25) / 0.6)
            items.append(ScoreItem(
                title: "手腕温度",
                value: String(format: "%.1f", v),
                unit: "℃",
                baseline: String(format: "基线 %.1f", st.mean),
                delta: String(format: "%@%.1f", arrow(d), abs(d)),
                note: nil,
                score: sc,
                weight: 7))
        }

        // 6. 血氧
        if let v = target.spo2 {
            items.append(ScoreItem(
                title: "血氧",
                value: String(format: "%.0f", v),
                unit: "%",
                baseline: nil,
                delta: nil,
                note: v >= 95 ? "正常" : "偏低",
                score: clamp((v - 90) / 5),
                weight: 5))
        }

        // 7. 最大摄氧量（只看数值，不计分）
        if let v = target.vo2max {
            items.append(ScoreItem(
                title: "最大摄氧量",
                value: String(format: "%.0f", v),
                unit: "ml/kg/min",
                baseline: nil,
                delta: nil,
                note: "有氧能力参考",
                score: 0.5,
                weight: 0))
        }

        let totalWeight = items.reduce(0.0) { $0 + $1.weight }
        guard totalWeight > 0 else { return empty(target) }

        let raw = items.reduce(0.0) { $0 + $1.score * $1.weight } / totalWeight
        let score = Int((raw * 100).rounded())

        var verdict: Verdict
        if score >= 70 {
            verdict = .go
        } else if score >= 45 {
            verdict = .moderate
        } else {
            verdict = .rest
        }

        // 单点否决：分数再高也扛不住这两条
        if verdict == .go {
            if let h = target.sleepHours, h < 5.0 { verdict = .moderate }
            if let v = target.hrv, let st = stats(base.compactMap { $0.hrv }), v < st.mean * 0.7 {
                verdict = .moderate
            }
        }

        return ReadinessResult(
            date: target.date,
            score: score,
            verdict: verdict,
            items: items,
            load: loadSummary(days: days, target: target))
    }

    // MARK: - 近 7 天训练量 vs 平时

    private static func loadSummary(days: [DayMetrics], target: DayMetrics) -> LoadSummary? {
        guard let weekStart = calendar.date(byAdding: .day, value: -6, to: target.date),
              let oldStart = calendar.date(byAdding: .day, value: -34, to: target.date) else { return nil }

        let last7 = days.filter { $0.date >= weekStart && $0.date < target.date }.compactMap { $0.exerciseMinutes }
        let prev = days.filter { $0.date >= oldStart && $0.date < weekStart }.compactMap { $0.exerciseMinutes }
        guard last7.count >= 3, prev.count >= 10 else { return nil }

        let sum7 = last7.reduce(0, +)
        let weeklyAvg = prev.reduce(0, +) / Double(prev.count) * 7
        guard weeklyAvg > 5 else { return nil }

        return LoadSummary(weekMinutes: sum7, weeklyAvg: weeklyAvg, ratio: sum7 / weeklyAvg)
    }

    // MARK: - 工具

    private static func arrow(_ d: Double) -> String {
        d >= 0 ? "↑" : "↓"
    }

    private static func empty(_ target: DayMetrics) -> ReadinessResult {
        ReadinessResult(date: target.date, score: 0, verdict: .noData, items: [], load: nil)
    }

    private static func clamp(_ x: Double, _ lo: Double = 0, _ hi: Double = 1) -> Double {
        min(max(x, lo), hi)
    }

    private static func stats(_ xs: [Double]) -> (mean: Double, sd: Double)? {
        guard !xs.isEmpty else { return nil }
        let m = xs.reduce(0, +) / Double(xs.count)
        var s = 0.0
        if xs.count > 1 {
            let v = xs.reduce(0) { $0 + ($1 - m) * ($1 - m) } / Double(xs.count - 1)
            s = v.squareRoot()
        }
        return (m, s)
    }
}