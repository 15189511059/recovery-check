import Foundation

/// 应用内维护的健康数据（来自快捷指令导出的 health.json）
final class HealthStore: ObservableObject {

    @Published var todayResult: ReadinessResult?
    @Published var weekResults: [ReadinessResult] = []
    @Published var isLoading = false
    @Published var loaded = false
    @Published var errorMessage: String?
    @Published var lastUpdated: Date?
    @Published var dayCount = 0

    private var days: [DayMetrics] = []

    func start() async {
        await refresh()
        loaded = true
    }

    func refresh() async {
        isLoading = true
        errorMessage = nil
        defer { isLoading = false }
        do {
            days = try HealthFileLoader.loadFromDocuments()
            guard !days.isEmpty else {
                todayResult = nil
                weekResults = []
                dayCount = 0
                errorMessage = "还没有数据。请先运行快捷指令导出健康数据。"
                return
            }
            computeAll()
            dayCount = days.count
            lastUpdated = Date()
        } catch {
            errorMessage = "读取数据失败：\(error.localizedDescription)"
            todayResult = nil
            weekResults = []
        }
    }

    func importFile(_ url: URL) async {
        isLoading = true
        errorMessage = nil
        defer { isLoading = false }
        do {
            let accessing = url.startAccessingSecurityScopedResource()
            defer { if accessing { url.stopAccessingSecurityScopedResource() } }
            let data = try Data(contentsOf: url)
            let imported = try HealthFileLoader.parse(data)
            guard !imported.isEmpty else {
                errorMessage = "文件里没有有效数据。"
                return
            }
            saveToDocuments(data)
            days = imported
            computeAll()
            dayCount = days.count
            lastUpdated = Date()
        } catch {
            errorMessage = "导入失败：\(error.localizedDescription)"
        }
    }

    private func computeAll() {
        let today = Calendar.current.startOfDay(for: Date())
        let target = days.last(where: { $0.date <= today }) ?? days.last!
        todayResult = ReadinessCalculator.compute(days: days, target: target)
        weekResults = days.suffix(7).map { ReadinessCalculator.compute(days: days, target: $0) }
    }

    private func saveToDocuments(_ data: Data) {
        guard let url = try? FileManager.default.url(
            for: .documentDirectory, in: .userDomainMask,
            appropriateFor: nil, create: true) else { return }
        try? data.write(to: url.appendingPathComponent("health.json"))
    }
}
