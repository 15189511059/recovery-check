import Foundation

/// 一天（以“这天早晨”为视角）的指标集合
struct DayMetrics: Identifiable, Hashable {
    let date: Date                 // 当天 00:00
    var sleepHours: Double?        // 前一晚（醒于这天）的睡眠时长
    var restingHR: Double?         // 前一天日均静息心率（次/分）
    var hrv: Double?               // 前一天日均 HRV（SDNN，ms）
    var respiratoryRate: Double?   // 前一天日均呼吸频率（次/分）
    var wristTemp: Double?         // 前一夜手腕温度（℃）
    var spo2: Double?              // 前一夜平均血氧（%）
    var vo2max: Double?            // 最大摄氧量（ml/kg/min）
    var exerciseMinutes: Double?   // 前一天锻炼分钟数
    var activeEnergy: Double?      // 前一天活动能量（kcal）

    var id: Date { date }
}

enum Verdict: String {
    case go = "可以正常练"
    case moderate = "降强度 / 改有氧"
    case rest = "建议休息"
    case noData = "数据不足"
}

struct ScoreItem: Identifiable {
    let id = UUID()
    let title: String
    let value: String        // 主数值，如 "45"
    let unit: String         // 单位，如 "ms"
    let baseline: String?    // 如 "基线 52"
    let delta: String?       // 如 "↓13%" / "↑2"
    let note: String?        // 备用说明，如 "正常" / "有氧能力参考"
    let score: Double        // 0...1
    let weight: Double
}

/// 近 7 天训练量 vs 平时（28 天）
struct LoadSummary {
    let weekMinutes: Double
    let weeklyAvg: Double
    let ratio: Double

    var deltaPct: Int { Int(((ratio - 1) * 100).rounded()) }
}

struct ReadinessResult: Identifiable {
    var id: Date { date }
    let date: Date
    let score: Int
    let verdict: Verdict
    let items: [ScoreItem]
    let load: LoadSummary?
}