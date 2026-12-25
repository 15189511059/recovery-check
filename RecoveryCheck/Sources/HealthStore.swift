import Foundation
import HealthKit

final class HealthStore: ObservableObject {

    @Published var todayResult: ReadinessResult?
    @Published var weekResults: [ReadinessResult] = []
    @Published var isLoading = false
    @Published var loaded = false
    @Published var errorMessage: String?
    @Published var lastUpdated: Date?

    private let store = HKHealthStore()
    private let calendar = Calendar.current
    private let lookbackDays = 34

    private var quantityIDs: [HKQuantityTypeIdentifier] {
        [.restingHeartRate,
         .heartRateVariabilitySDNN,
         .respiratoryRate,
         .appleSleepingWristTemperature,
         .oxygenSaturation,
         .vo2Max,
         .appleExerciseTime,
         .activeEnergyBurned]
    }

    // MARK: - 入口

    func start() async {
        guard HKHealthStore.isHealthDataAvailable() else {
            errorMessage = "这台设备不支持 HealthKit"
            loaded = true
            return
        }
        await requestAuthorization()
        await refresh()
        loaded = true
    }

    private func requestAuthorization() async {
        var read = Set<HKObjectType>()
        for id in quantityIDs {
            if let t = HKQuantityType.quantityType(forIdentifier: id) {
                read.insert(t)
            }
        }
        if let sleep = HKObjectType.categoryType(forIdentifier: .sleepAnalysis) {
            read.insert(sleep)
        }
        do {
            try await store.requestAuthorization(toShare: [], read: read)
        } catch {
            errorMessage = "请求健康权限失败：\(error.localizedDescription)"
        }
    }

    // MARK: - 读取并计算

    func refresh() async {
        guard HKHealthStore.isHealthDataAvailable() else { return }
        isLoading = true
        errorMessage = nil
        defer { isLoading = false }

        let now = Date()
        let today = calendar.startOfDay(for: now)
        guard let first = calendar.date(byAdding: .day, value: -lookbackDays, to: today) else { return }

        let rateUnit = HKUnit.count().unitDivided(by: .minute())
        let vo2Unit = HKUnit.literUnit(with: .milli)
            .unitDivided(by: HKUnit.gramUnit(with: .kilo).unitMultiplied(by: .minuteUnit()))

        async let rhr = dailyAverage(.restingHeartRate, unit: rateUnit, from: first, to: now)
        async let hrv = dailyAverage(.heartRateVariabilitySDNN, unit: HKUnit.secondUnit(with: .milli), from: first, to: now)
        async let resp = dailyAverage(.respiratoryRate, unit: rateUnit, from: first, to: now)
        async let temp = dailyAverage(.appleSleepingWristTemperature, unit: HKUnit.degreeCelsius(), from: first, to: now)
        async let spo2 = dailyAverage(.oxygenSaturation, unit: HKUnit.percent(), from: first, to: now, scale: 100)
        async let vo2 = dailyAverage(.vo2Max, unit: vo2Unit, from: first, to: now)
        async let exMin = dailyAverage(.appleExerciseTime, unit: HKUnit.minute(), from: first, to: now)
        async let energy = dailyAverage(.activeEnergyBurned, unit: HKUnit.kilocalorie(), from: first, to: now)
        async let sleep = sleepByNight(from: first, to: now)

        let maps = await (rhr: rhr, hrv: hrv, resp: resp, temp: temp, spo2: spo2, vo2: vo2, ex: exMin, energy: energy, sleep: sleep)

        // 组装每一天：睡眠取“醒于当天的那一晚”，其余指标取“前一天”的日均
        var list: [DayMetrics] = []
        var day = first
        while day <= today {
            var m = DayMetrics(date: day)
            let prev = calendar.date(byAdding: .day, value: -1, to: day) ?? day
            m.sleepHours = maps.sleep[day]
            m.restingHR = maps.rhr[prev]
            m.hrv = maps.hrv[prev]
            m.respiratoryRate = maps.resp[prev]
            m.wristTemp = maps.temp[prev]
            m.spo2 = maps.spo2[prev]
            m.vo2max = maps.vo2[prev]
            m.exerciseMinutes = maps.ex[prev]
            m.activeEnergy = maps.energy[prev]
            list.append(m)
            guard let next = calendar.date(byAdding: .day, value: 1, to: day) else { break }
            day = next
        }

        guard let latest = list.last else { return }
        todayResult = ReadinessCalculator.compute(days: list, target: latest)
        weekResults = list.suffix(7).map { ReadinessCalculator.compute(days: list, target: $0) }
        lastUpdated = now
    }

    // MARK: - HealthKit 查询

    /// 按自然日统计日均值，返回 [当天 00:00: 平均值]
    private func dailyAverage(_ id: HKQuantityTypeIdentifier,
                              unit: HKUnit,
                              from: Date,
                              to: Date,
                              scale: Double = 1) async -> [Date: Double] {
        guard let type = HKQuantityType.quantityType(forIdentifier: id) else { return [:] }
        let anchor = calendar.startOfDay(for: from)
        var comps = DateComponents()
        comps.day = 1

        let query = HKStatisticsCollectionQuery(
            quantityType: type,
            quantitySamplePredicate: nil,
            options: .discreteAverage,
            anchorDate: anchor,
            intervalComponents: comps)

        let healthStore = store
        return await withCheckedContinuation { (cont: CheckedContinuation<[Date: Double], Never>) in
            query.initialResultsHandler = { _, collection, _ in
                var out: [Date: Double] = [:]
                let cal = Calendar.current
                collection?.enumerateStatistics(from: anchor, to: to) { stat, _ in
                    if let q = stat.averageQuantity() {
                        out[cal.startOfDay(for: stat.startDate)] = q.doubleValue(for: unit) * scale
                    }
                }
                cont.resume(returning: out)
            }
            healthStore.execute(query)
        }
    }

    /// 把睡眠样本按“醒来的那天”归桶，返回 [醒来当天 00:00: 睡眠小时数]
    private func sleepByNight(from: Date, to: Date) async -> [Date: Double] {
        guard let type = HKObjectType.categoryType(forIdentifier: .sleepAnalysis) else { return [:] }
        let pred = HKQuery.predicateForSamples(withStart: from, end: to, options: .strictStartDate)
        let sort = NSSortDescriptor(key: HKSampleSortIdentifierStartDate, ascending: true)

        let healthStore = store
        return await withCheckedContinuation { (cont: CheckedContinuation<[Date: Double], Never>) in
            let query = HKSampleQuery(sampleType: type, predicate: pred, limit: HKObjectQueryNoLimit, sortDescriptors: [sort]) { _, samples, _ in
                var out: [Date: Double] = [:]
                let cal = Calendar.current
                for s in samples as? [HKCategorySample] ?? [] {
                    guard let v = HKCategoryValueSleepAnalysis(rawValue: s.value) else { continue }
                    if v == .inBed || v == .awake { continue }   // 只统计真正睡着的片段
                    let end = s.endDate
                    let dayStart = cal.startOfDay(for: end)
                    let hour = cal.component(.hour, from: end)
                    // 中午之前醒来的，算作这一天的“昨晚”；更晚结束的（极少见）算到第二天
                    let key: Date
                    if hour < 12 {
                        key = dayStart
                    } else {
                        key = cal.date(byAdding: .day, value: 1, to: dayStart) ?? dayStart
                    }
                    out[key, default: 0] += end.timeIntervalSince(s.startDate) / 3600
                }
                cont.resume(returning: out)
            }
            healthStore.execute(query)
        }
    }
}