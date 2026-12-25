import Foundation

/// 快捷指令导出的健康数据文件格式（每天一条，按自然日）
struct HealthDay: Codable {
    /// 日期，格式 yyyy-MM-dd
    let date: String
    var restingHR: Double? = nil
    var hrv: Double? = nil
    var respiratoryRate: Double? = nil
    var wristTemp: Double? = nil
    var spo2: Double? = nil
    var vo2max: Double? = nil
    var exerciseMinutes: Double? = nil
    var activeEnergy: Double? = nil
    var sleepHours: Double? = nil
}

struct HealthFile: Codable {
    let version: Int
    let exportedAt: String?
    let days: [HealthDay]
}

enum HealthFileError: Error, LocalizedError {
    case badFormat(String)
    var errorDescription: String? {
        switch self {
        case .badFormat(let m): return m
        }
    }
}

enum HealthFileLoader {

    static let formatter: DateFormatter = {
        let f = DateFormatter()
        f.calendar = Calendar(identifier: .gregorian)
        f.locale = Locale(identifier: "en_US_POSIX")
        f.dateFormat = "yyyy-MM-dd"
        return f
    }()

    static func parse(_ data: Data) throws -> [DayMetrics] {
        let decoder = JSONDecoder()
        decoder.keyDecodingStrategy = .convertFromSnakeCase
        let file: HealthFile
        do {
            file = try decoder.decode(HealthFile.self, from: data)
        } catch {
            throw HealthFileError.badFormat("无法解析文件，请确认是快捷指令导出的健康数据 JSON（含 days 数组）。")
        }
        var list: [DayMetrics] = []
        for d in file.days {
            guard let date = formatter.date(from: d.date) else { continue }
            list.append(DayMetrics(
                date: date,
                sleepHours: d.sleepHours,
                restingHR: d.restingHR,
                hrv: d.hrv,
                respiratoryRate: d.respiratoryRate,
                wristTemp: d.wristTemp,
                spo2: d.spo2,
                vo2max: d.vo2max,
                exerciseMinutes: d.exerciseMinutes,
                activeEnergy: d.activeEnergy))
        }
        return list.sorted { $0.date < $1.date }
    }

    static func loadFromDocuments() throws -> [DayMetrics] {
        let url = try FileManager.default.url(
            for: .documentDirectory, in: .userDomainMask,
            appropriateFor: nil, create: true)
        let path = url.appendingPathComponent("health.json")
        let data = try Data(contentsOf: path)
        return try parse(data)
    }
}
