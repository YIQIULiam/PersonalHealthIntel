import Foundation

struct WearableImportSummary: Sendable {
    let sourceLabel: String
    let importedDays: Int
    let earliestDate: String
    let latestDate: String
    let totalRawSamplesProcessed: Int
}

enum WearableParseError: LocalizedError {
    case fileAccessDenied
    case zipArchiveNeedsUnzip
    case invalidFormat(String)
    case noRecognizedMetrics

    var errorDescription: String? {
        switch self {
        case .fileAccessDenied:
            return "无法读取所选健康数据文件，请重新选择。"
        case .zipArchiveNeedsUnzip:
            return "检测到苹果健康压缩包 (.zip)：请先在 iPhone“文件”App 中轻点一下该压缩包完成解压，再选择解压目录内的 export.xml 导入。"
        case .invalidFormat(let msg):
            return "文件格式解析失败：\(msg)"
        case .noRecognizedMetrics:
            return "未在文件中识别到有效的心率、HRV、睡眠、血氧或步数记录。"
        }
    }
}

/// 基于 Foundation.XMLParser 的事件驱动流式 SAX 解析器。
/// 无需将数百 MB 的 Apple Health export.xml 载入内存，边读边按自然日聚合指标并按设备源去重步数。
final class AppleHealthXMLParser: NSObject, XMLParserDelegate {

    private final class DayAccumulator {
        var restingHRSum: Double = 0
        var restingHRCount: Int = 0

        var hrSum: Double = 0
        var hrCount: Int = 0
        var hrMax: Double = -.infinity
        var hrMin: Double = .infinity

        var hrvSum: Double = 0
        var hrvCount: Int = 0

        var spo2Sum: Double = 0
        var spo2Count: Int = 0
        var spo2Min: Double = .infinity

        // 按设备 sourceName 分桶累加，避免同时携带 iPhone + Apple Watch 导致步数与热量翻倍
        var stepsBySource: [String: Double] = [:]
        var caloriesBySource: [String: Double] = [:]
        var exerciseBySource: [String: Double] = [:]

        var deepSleepMins: Double = 0
        var remSleepMins: Double = 0
        var lightSleepMins: Double = 0
        var awakeMins: Double = 0
        var inBedFallbackMins: Double = 0

        func toEntity(date: String) -> WearableMetric? {
            let rhr = restingHRCount > 0 ? round1(restingHRSum / Double(restingHRCount)) : nil
            let avgHr = hrCount > 0 ? round1(hrSum / Double(hrCount)) : nil
            let maxHr = hrCount > 0 && hrMax > 0 ? round1(hrMax) : nil
            let minHr = hrCount > 0 && hrMin < 500 ? round1(hrMin) : nil
            let hrv = hrvCount > 0 ? round1(hrvSum / Double(hrvCount)) : nil
            let spo2Avg = spo2Count > 0 ? round1(spo2Sum / Double(spo2Count)) : nil
            let spo2Minimum = spo2Count > 0 && spo2Min <= 100 ? round1(spo2Min) : nil

            let stepsVal = stepsBySource.values.max().map { Int($0.rounded()) }
            let calVal = caloriesBySource.values.max().map { round1($0) }
            let exVal = exerciseBySource.values.max().map { Int($0.rounded()) }

            let stagedSleepTotal = deepSleepMins + remSleepMins + lightSleepMins
            let totalSleep: Int? = {
                if stagedSleepTotal > 1 {
                    return Int(stagedSleepTotal.rounded())
                } else if inBedFallbackMins > 1 {
                    return Int(inBedFallbackMins.rounded())
                }
                return nil
            }()

            let hasAny = rhr != nil || avgHr != nil || hrv != nil || totalSleep != nil
                || spo2Avg != nil || (stepsVal ?? 0) > 0 || (calVal ?? 0) > 0
            guard hasAny else { return nil }

            return WearableMetric(
                date: date,
                source: "APPLE_HEALTH",
                restingHeartRate: rhr,
                avgHeartRate: avgHr,
                maxHeartRate: maxHr,
                minHeartRate: minHr,
                hrvMs: hrv,
                sleepTotalMins: totalSleep,
                deepSleepMins: deepSleepMins > 0 ? Int(deepSleepMins.rounded()) : nil,
                remSleepMins: remSleepMins > 0 ? Int(remSleepMins.rounded()) : nil,
                lightSleepMins: lightSleepMins > 0 ? Int(lightSleepMins.rounded()) : nil,
                awakeMins: awakeMins > 0 ? Int(awakeMins.rounded()) : nil,
                spo2Avg: spo2Avg,
                spo2Min: spo2Minimum,
                steps: stepsVal,
                activeCalories: calVal,
                exerciseMins: exVal
            )
        }

        private func round1(_ v: Double) -> Double {
            (v * 10.0).rounded() / 10.0
        }
    }

    private var buckets: [String: DayAccumulator] = [:]
    private let cutoffDateString: String
    private(set) var processedSamples: Int = 0

    init(keepRecentDays: Int = 365) {
        let cutoff = Calendar.current.date(byAdding: .day, value: -keepRecentDays, to: Date()) ?? Date.distantPast
        self.cutoffDateString = HealthDay.key(cutoff)
        super.init()
    }

    static func parseFile(at url: URL, keepRecentDays: Int = 365) throws -> ([WearableMetric], WearableImportSummary) {
        guard let xmlParser = XMLParser(contentsOf: url) else {
            throw WearableParseError.fileAccessDenied
        }
        let handler = AppleHealthXMLParser(keepRecentDays: keepRecentDays)
        xmlParser.delegate = handler
        xmlParser.shouldProcessNamespaces = false
        xmlParser.shouldResolveExternalEntities = false

        let ok = xmlParser.parse()
        if !ok || xmlParser.parserError != nil {
            let msg = xmlParser.parserError?.localizedDescription ?? "无效的 Apple Health XML 结构"
            throw WearableParseError.invalidFormat(msg)
        }

        let metrics = handler.buckets.keys.sorted().compactMap { day in
            handler.buckets[day]?.toEntity(date: day)
        }
        guard !metrics.isEmpty else {
            throw WearableParseError.noRecognizedMetrics
        }

        let summary = WearableImportSummary(
            sourceLabel: "Apple Health (XML)",
            importedDays: metrics.count,
            earliestDate: metrics.first?.date ?? "",
            latestDate: metrics.last?.date ?? "",
            totalRawSamplesProcessed: handler.processedSamples
        )
        return (metrics, summary)
    }

    // MARK: - XMLParserDelegate

    func parser(
        _ parser: XMLParser,
        didStartElement elementName: String,
        namespaceURI: String?,
        qualifiedName qName: String?,
        attributes attributeDict: [String: String] = [:]
    ) {
        guard elementName == "Record" else { return }
        guard let type = attributeDict["type"] else { return }

        // 睡眠记录归属到醒来当日 (endDate 前10位)，其余生理指标归属到 startDate 前10位
        if type == "HKCategoryTypeIdentifierSleepAnalysis" {
            guard let startStr = attributeDict["startDate"],
                  let endStr = attributeDict["endDate"],
                  endStr.count >= 10 else { return }
            let day = String(endStr.prefix(10))
            guard day >= cutoffDateString else { return }

            let mins = Self.fastDurationMinutes(start: startStr, end: endStr)
            guard mins > 0 && mins <= 18 * 60 else { return }

            processedSamples += 1
            let bucket = bucketFor(day)
            let val = attributeDict["value"] ?? ""

            if val.contains("AsleepDeep") {
                bucket.deepSleepMins += mins
            } else if val.contains("AsleepREM") {
                bucket.remSleepMins += mins
            } else if val.contains("Awake") {
                bucket.awakeMins += mins
            } else if val.contains("Asleep") {
                bucket.lightSleepMins += mins
            } else if val.contains("InBed") {
                bucket.inBedFallbackMins += mins
            }
            return
        }

        // 数值型生理与活动指标
        guard let startStr = attributeDict["startDate"],
              startStr.count >= 10,
              let valStr = attributeDict["value"],
              let rawVal = Double(valStr), rawVal.isFinite, rawVal < 1_000_000_000 else { return }

        let day = String(startStr.prefix(10))
        guard day >= cutoffDateString else { return }
        let source = attributeDict["sourceName"] ?? "Default"
        let unit = (attributeDict["unit"] ?? "").lowercased()

        switch type {
        case "HKQuantityTypeIdentifierRestingHeartRate":
            guard (25...220).contains(rawVal) else { return }
            processedSamples += 1
            let b = bucketFor(day)
            b.restingHRSum += rawVal
            b.restingHRCount += 1

        case "HKQuantityTypeIdentifierHeartRate":
            guard (25...240).contains(rawVal) else { return }
            processedSamples += 1
            let b = bucketFor(day)
            b.hrSum += rawVal
            b.hrCount += 1
            if rawVal > b.hrMax { b.hrMax = rawVal }
            if rawVal < b.hrMin { b.hrMin = rawVal }

        case "HKQuantityTypeIdentifierHeartRateVariabilitySDNN":
            guard (1...350).contains(rawVal) else { return }
            processedSamples += 1
            let b = bucketFor(day)
            b.hrvSum += rawVal
            b.hrvCount += 1

        case "HKQuantityTypeIdentifierOxygenSaturation":
            let pct = rawVal <= 1.5 ? (rawVal * 100.0) : rawVal
            guard (50...100).contains(pct) else { return }
            processedSamples += 1
            let b = bucketFor(day)
            b.spo2Sum += pct
            b.spo2Count += 1
            if pct < b.spo2Min { b.spo2Min = pct }

        case "HKQuantityTypeIdentifierStepCount":
            guard rawVal > 0 else { return }
            processedSamples += 1
            let b = bucketFor(day)
            b.stepsBySource[source, default: 0] += rawVal

        case "HKQuantityTypeIdentifierActiveEnergyBurned":
            guard rawVal > 0 else { return }
            processedSamples += 1
            let kcal = unit.contains("kj") ? (rawVal / 4.184) : rawVal
            let b = bucketFor(day)
            b.caloriesBySource[source, default: 0] += kcal

        case "HKQuantityTypeIdentifierAppleExerciseTime":
            guard rawVal > 0 else { return }
            processedSamples += 1
            let b = bucketFor(day)
            b.exerciseBySource[source, default: 0] += rawVal

        default:
            break
        }
    }

    private func bucketFor(_ day: String) -> DayAccumulator {
        if let existing = buckets[day] {
            return existing
        }
        let created = DayAccumulator()
        buckets[day] = created
        return created
    }

    /// 高速解析形如 "2026-12-10 23:42:00 +0800" 的时间戳差值（分钟），保留来源日期，按时区差计算时长
    private static func fastDurationMinutes(start: String, end: String) -> Double {
        guard let t1 = fastEpochSeconds(start), let t2 = fastEpochSeconds(end), t2 > t1 else {
            return 0
        }
        return Double(t2 - t1) / 60.0
    }

    private static func fastEpochSeconds(_ s: String) -> Int64? {
        let utf8 = Array(s.utf8)
        guard utf8.count >= 19 else { return nil }
        guard let year = parseDigits(utf8, 0, 4),
              let month = parseDigits(utf8, 5, 2),
              let day = parseDigits(utf8, 8, 2),
              let hour = parseDigits(utf8, 11, 2),
              let minute = parseDigits(utf8, 14, 2),
              let second = parseDigits(utf8, 17, 2) else {
            return nil
        }
        guard (1...12).contains(month), (1...31).contains(day), hour < 24, minute < 60, second < 60 else {
            return nil
        }
        var offset: Int64 = 0
        if utf8.count > 19 {
            guard utf8.count == 25, utf8[20] == 43 || utf8[20] == 45,
                  let h = parseDigits(utf8, 21, 2), let m = parseDigits(utf8, 23, 2), h <= 14, m < 60
            else { return nil }
            offset = Int64((h * 60 + m) * 60) * (utf8[20] == 45 ? -1 : 1)
        }
        let days = daysSinceEpoch(year: year, month: month, day: day)
        return Int64(days) * 86_400 + Int64(hour) * 3_600 + Int64(minute) * 60 + Int64(second) - offset
    }

    private static func parseDigits(_ bytes: [UInt8], _ start: Int, _ len: Int) -> Int? {
        var acc = 0
        for i in start..<(start + len) {
            let b = bytes[i]
            guard b >= 48 && b <= 57 else { return nil }
            acc = acc * 10 + Int(b - 48)
        }
        return acc
    }

    /// Howard Hinnant 公历转 Unix 天数无分支算法
    private static func daysSinceEpoch(year: Int, month: Int, day: Int) -> Int {
        let y = year - (month <= 2 ? 1 : 0)
        let era = (y >= 0 ? y : y - 399) / 400
        let yoe = y - era * 400
        let mp = month + (month > 2 ? -3 : 9)
        let doy = (153 * mp + 2) / 5 + day - 1
        let doe = yoe * 365 + yoe / 4 - yoe / 100 + doy
        return era * 146_097 + doe - 719_468
    }
}
