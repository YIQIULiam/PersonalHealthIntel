import Foundation

/// 通用穿戴设备 CSV / JSON 解析与标准模板生成器（兼容标准模板、Health Auto Export、Google Health Connect、小米/华为/Garmin 导出表头）
enum WearableCSVJSONParser {

    static let standardCSVTemplate: String = """
    date,resting_hr,avg_hr,hrv_ms,sleep_total_mins,deep_sleep_mins,rem_sleep_mins,light_sleep_mins,spo2_avg,steps,active_calories,exercise_mins
    """

    /// 统一调度入口：自动按扩展名或文件头识别 Apple Health XML、CSV、JSON 或提示解压 ZIP
    static func importWearableFile(from securityScopedURL: URL) throws -> ([WearableMetric], WearableImportSummary) {
        let accessed = securityScopedURL.startAccessingSecurityScopedResource()
        defer {
            if accessed {
                securityScopedURL.stopAccessingSecurityScopedResource()
            }
        }

        let ext = securityScopedURL.pathExtension.lowercased()
        if ext == "zip" {
            throw WearableParseError.zipArchiveNeedsUnzip
        }
        if ext == "xml" {
            return try AppleHealthXMLParser.parseFile(at: securityScopedURL)
        }

        guard let rawData = try? Data(contentsOf: securityScopedURL) else {
            throw WearableParseError.fileAccessDenied
        }

        // 检查是否为 PK zip 文件头
        if rawData.count >= 4, rawData[0] == 0x50, rawData[1] == 0x4B {
            throw WearableParseError.zipArchiveNeedsUnzip
        }

        if ext == "json" || firstNonWhitespaceByte(in: rawData) == UInt8(ascii: "{") || firstNonWhitespaceByte(in: rawData) == UInt8(ascii: "[") {
            return try parseJSON(data: rawData)
        }

        // 若无扩展名但实为 XML
        if let headStr = String(data: rawData.prefix(256), encoding: .utf8),
           headStr.contains("<HealthData") || headStr.contains("<?xml") {
            return try AppleHealthXMLParser.parseFile(at: securityScopedURL)
        }

        return try parseCSV(data: rawData)
    }

    // MARK: - CSV 智能列映射与按日聚合

    static func parseCSV(data: Data) throws -> ([WearableMetric], WearableImportSummary) {
        let content = String(data: data, encoding: .utf8)
            ?? String(data: data, encoding: .unicode)
            ?? ""
        let cleanContent = content.replacingOccurrences(of: "\u{FEFF}", with: "")
        let lines = cleanContent
            .components(separatedBy: .newlines)
            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { !$0.isEmpty }

        guard lines.count >= 2 else {
            throw WearableParseError.invalidFormat("CSV 至少需要表头行和 1 行数据")
        }

        let delimiter: Character = lines[0].contains("\t") ? "\t" : (lines[0].contains(";") && !lines[0].contains(",") ? ";" : ",")
        let headers = splitCSVRow(lines[0], delimiter: delimiter).map { normalizeHeader($0) }

        guard let dateIdx = findColumn(headers, candidates: ["date", "日期", "day", "time", "时间", "startdate", "记录日期"]) else {
            throw WearableParseError.invalidFormat("未找到日期列（请包含 date 或 日期 表头）")
        }

        let rhrIdx = findColumn(headers, candidates: ["resting_hr", "restingheartrate", "rhr", "静息心率"])
        let avgHrIdx = findColumn(headers, candidates: ["avg_hr", "heartrate", "avgheartrate", "平均心率", "心率", "hr"])
        let hrvIdx = findColumn(headers, candidates: ["hrv_ms", "hrv", "sdnn", "rmssd", "心率变异性"])
        let sleepTotalIdx = findColumn(headers, candidates: ["sleep_total_mins", "sleep_total_hours", "sleeptotalmins", "sleeptotal", "sleepduration", "sleep", "总睡眠", "睡眠时长", "睡眠分钟", "睡眠小时"])
        let deepIdx = findColumn(headers, candidates: ["deep_sleep_mins", "deep_sleep_hours", "deepsleepmins", "deepsleep", "深睡", "深度睡眠", "深睡时长"])
        let remIdx = findColumn(headers, candidates: ["rem_sleep_mins", "remsleep", "rem", "快速眼动"])
        let lightIdx = findColumn(headers, candidates: ["light_sleep_mins", "lightsleep", "coresleep", "浅睡", "核心睡眠"])
        let spo2Idx = findColumn(headers, candidates: ["spo2_avg", "spo2", "oxygen", "oxygensaturation", "血氧", "平均血氧", "血氧饱和度"])
        let stepsIdx = findColumn(headers, candidates: ["steps", "stepcount", "步数", "总步数"])
        let calIdx = findColumn(headers, candidates: ["active_calories", "calories", "activeenergy", "活动热量", "卡路里", "活动千卡", "热量"])
        let exIdx = findColumn(headers, candidates: ["exercise_mins", "exercisetime", "workoutmins", "运动时长", "锻炼分钟"])

        let sleepHeaderText = sleepTotalIdx.map { headers[$0] } ?? ""
        var byDate: [String: WearableMetric] = [:]
        var processedRows = 0

        for rowLine in lines.dropFirst() {
            let cols = splitCSVRow(rowLine, delimiter: delimiter)
            guard cols.indices.contains(dateIdx),
                  let day = normalizeDate(cols[dateIdx]) else { continue }

            processedRows += 1
            var m = byDate[day] ?? WearableMetric(date: day, source: "CSV_IMPORT")

            if let val = numAt(cols, rhrIdx) { m.restingHeartRate = val }
            if let val = numAt(cols, avgHrIdx) { m.avgHeartRate = val }
            if let val = numAt(cols, hrvIdx) { m.hrvMs = val }
            if let val = numAt(cols, sleepTotalIdx) {
                m.sleepTotalMins = normalizeSleepMinutes(val, headerHint: sleepHeaderText)
            }
            if let val = numAt(cols, deepIdx) {
                m.deepSleepMins = normalizeSleepMinutes(val, headerHint: deepIdx.map { headers[$0] } ?? "")
            }
            if let val = numAt(cols, remIdx) {
                m.remSleepMins = normalizeSleepMinutes(val, headerHint: remIdx.map { headers[$0] } ?? "")
            }
            if let val = numAt(cols, lightIdx) {
                m.lightSleepMins = normalizeSleepMinutes(val, headerHint: lightIdx.map { headers[$0] } ?? "")
            }
            if let val = numAt(cols, spo2Idx) {
                m.spo2Avg = val <= 1.5 ? (val * 100.0) : val
            }
            if let val = numAt(cols, stepsIdx) {
                m.steps = (m.steps ?? 0) + Int(val.rounded())
            }
            if let val = numAt(cols, calIdx) {
                m.activeCalories = (m.activeCalories ?? 0) + val
            }
            if let val = numAt(cols, exIdx) {
                m.exerciseMins = (m.exerciseMins ?? 0) + Int(val.rounded())
            }

            if hasMetrics(m) { byDate[day] = m }
        }

        let sorted = byDate.keys.sorted().compactMap { byDate[$0] }
        guard !sorted.isEmpty else {
            throw WearableParseError.noRecognizedMetrics
        }
        let summary = WearableImportSummary(
            sourceLabel: "CSV 表格导入",
            importedDays: sorted.count,
            earliestDate: sorted.first?.date ?? "",
            latestDate: sorted.last?.date ?? "",
            totalRawSamplesProcessed: processedRows
        )
        return (sorted, summary)
    }

    // MARK: - JSON 解析（兼容数组或 { "data": [...] } / { "metrics": [...] }）

    static func parseJSON(data: Data) throws -> ([WearableMetric], WearableImportSummary) {
        let root = try JSONSerialization.jsonObject(with: data)
        let items: [[String: Any]]
        if let arr = root as? [[String: Any]] {
            items = arr
        } else if let dict = root as? [String: Any] {
            if let arr = dict["data"] as? [[String: Any]] {
                items = arr
            } else if let arr = dict["metrics"] as? [[String: Any]] {
                items = arr
            } else if let arr = dict["records"] as? [[String: Any]] {
                items = arr
            } else {
                throw WearableParseError.invalidFormat("JSON 需为记录数组或包含 data/metrics/records 数组字段")
            }
        } else {
            throw WearableParseError.invalidFormat("不支持的 JSON 顶层格式")
        }

        var byDate: [String: WearableMetric] = [:]
        for obj in items {
            let lowered = Dictionary(obj.map { (normalizeHeader($0.key), $0.value) }, uniquingKeysWith: { first, _ in first })
            let rawDate = (lowered["date"] ?? lowered["日期"] ?? lowered["day"] ?? lowered["startdate"] ?? lowered["time"]) as? String
            guard let day = normalizeDate(rawDate) else { continue }

            var m = byDate[day] ?? WearableMetric(date: day, source: "JSON_IMPORT")
            if let v = anyDouble(lowered["resting_hr"] ?? lowered["restingheartrate"] ?? lowered["rhr"] ?? lowered["静息心率"]) {
                m.restingHeartRate = v
            }
            if let v = anyDouble(lowered["avg_hr"] ?? lowered["heartrate"] ?? lowered["平均心率"]) {
                m.avgHeartRate = v
            }
            if let v = anyDouble(lowered["hrv_ms"] ?? lowered["hrv"] ?? lowered["sdnn"] ?? lowered["rmssd"]) {
                m.hrvMs = v
            }
            if let v = anyDouble(lowered["sleep_total_mins"] ?? lowered["sleeptotal"] ?? lowered["sleepduration"] ?? lowered["总睡眠"]) {
                m.sleepTotalMins = normalizeSleepMinutes(v, headerHint: lowered["sleep_total_mins"] == nil ? "" : "min")
            }
            if let v = anyDouble(lowered["deep_sleep_mins"] ?? lowered["deepsleep"] ?? lowered["深睡"]) {
                m.deepSleepMins = normalizeSleepMinutes(v, headerHint: lowered["deep_sleep_mins"] == nil ? "" : "min")
            }
            if let v = anyDouble(lowered["rem_sleep_mins"] ?? lowered["remsleep"] ?? lowered["rem"]) {
                m.remSleepMins = normalizeSleepMinutes(v, headerHint: lowered["rem_sleep_mins"] == nil ? "" : "min")
            }
            if let v = anyDouble(lowered["light_sleep_mins"] ?? lowered["lightsleep"] ?? lowered["浅睡"]) {
                m.lightSleepMins = normalizeSleepMinutes(v, headerHint: lowered["light_sleep_mins"] == nil ? "" : "min")
            }
            if let v = anyDouble(lowered["spo2_avg"] ?? lowered["spo2"] ?? lowered["血氧"]) {
                m.spo2Avg = v <= 1.5 ? (v * 100.0) : v
            }
            if let v = anyDouble(lowered["steps"] ?? lowered["stepcount"] ?? lowered["步数"]) {
                m.steps = Int(v.rounded())
            }
            if let v = anyDouble(lowered["active_calories"] ?? lowered["calories"] ?? lowered["活动热量"]) {
                m.activeCalories = v
            }
            if let v = anyDouble(lowered["exercise_mins"] ?? lowered["exercisetime"] ?? lowered["运动时长"]) {
                m.exerciseMins = Int(v.rounded())
            }
            if hasMetrics(m) { byDate[day] = m }
        }

        let sorted = byDate.keys.sorted().compactMap { byDate[$0] }
        guard !sorted.isEmpty else {
            throw WearableParseError.noRecognizedMetrics
        }
        let summary = WearableImportSummary(
            sourceLabel: "JSON 健康数据",
            importedDays: sorted.count,
            earliestDate: sorted.first?.date ?? "",
            latestDate: sorted.last?.date ?? "",
            totalRawSamplesProcessed: items.count
        )
        return (sorted, summary)
    }

    // MARK: - Private Helpers

    private static func firstNonWhitespaceByte(in data: Data) -> UInt8? {
        for b in data.prefix(64) {
            if b != 0x20 && b != 0x09 && b != 0x0A && b != 0x0D && b != 0xEF && b != 0xBB && b != 0xBF {
                return b
            }
        }
        return nil
    }

    private static func normalizeHeader(_ h: String) -> String {
        h.trimmingCharacters(in: CharacterSet(charactersIn: "\"' \t"))
            .lowercased()
            .replacingOccurrences(of: " ", with: "")
            .replacingOccurrences(of: "-", with: "_")
    }

    private static func findColumn(_ headers: [String], candidates: [String]) -> Int? {
        for cand in candidates {
            if let idx = headers.firstIndex(of: cand) { return idx }
        }
        for cand in candidates where cand.count >= 2 {
            if let idx = headers.firstIndex(where: { $0.hasPrefix(cand + "(") || $0.hasPrefix(cand + "_") || $0.hasPrefix(cand + "（") }) { return idx }
        }
        return nil
    }

    private static func splitCSVRow(_ line: String, delimiter: Character) -> [String] {
        var result: [String] = []
        var current = ""
        var inQuotes = false
        for ch in line {
            if ch == "\"" {
                inQuotes.toggle()
            } else if ch == delimiter && !inQuotes {
                result.append(current.trimmingCharacters(in: .whitespaces))
                current = ""
            } else {
                current.append(ch)
            }
        }
        result.append(current.trimmingCharacters(in: .whitespaces))
        return result
    }

    private static func numAt(_ cols: [String], _ idx: Int?) -> Double? {
        guard let idx, cols.indices.contains(idx) else { return nil }
        let raw = cols[idx]
            .replacingOccurrences(of: "%", with: "")
            .replacingOccurrences(of: ",", with: "")
            .trimmingCharacters(in: .whitespacesAndNewlines)
        return bounded(Double(raw))
    }

    private static func bounded(_ value: Double?) -> Double? {
        guard let value, value.isFinite, (0...1_000_000).contains(value) else { return nil }
        return value
    }

    private static func hasMetrics(_ m: WearableMetric) -> Bool {
        let values = [m.restingHeartRate, m.avgHeartRate, m.hrvMs, m.spo2Avg, m.activeCalories]
        let counts = [m.steps, m.exerciseMins, m.sleepTotalMins, m.deepSleepMins, m.lightSleepMins, m.remSleepMins]
        return values.contains { $0 != nil } || counts.contains { $0 != nil }
    }

    private static func anyDouble(_ val: Any?) -> Double? {
        if let n = val as? NSNumber { return bounded(n.doubleValue) }
        if let s = val as? String {
            return bounded(Double(s.replacingOccurrences(of: "%", with: "").trimmingCharacters(in: .whitespaces)))
        }
        return nil
    }

    private static func normalizeSleepMinutes(_ val: Double, headerHint: String) -> Int? {
        guard val > 0 else { return nil }
        let minutes = headerHint.contains("min") || headerHint.contains("分钟")
        let hours = headerHint.contains("hour") || headerHint.contains("小时") || (!minutes && val <= 20)
        let duration = Int((hours ? val * 60 : val).rounded())
        return (1...1440).contains(duration) ? duration : nil
    }

    private static func normalizeDate(_ raw: String?) -> String? {
        guard let raw = raw?.trimmingCharacters(in: CharacterSet(charactersIn: "\"' ")),
              raw.count >= 8 else { return nil }
        let cleaned = raw
            .replacingOccurrences(of: "年", with: "-")
            .replacingOccurrences(of: "月", with: "-")
            .replacingOccurrences(of: "日", with: "")
            .replacingOccurrences(of: "/", with: "-")
            .replacingOccurrences(of: ".", with: "-")
        let dateToken = cleaned.components(separatedBy: CharacterSet(charactersIn: " T")).first ?? cleaned
        let parts = dateToken.split(separator: "-")
        guard parts.count == 3,
              let y = Int(parts[0]), (1970...2100).contains(y),
              let m = Int(parts[1]), (1...12).contains(m),
              let d = Int(parts[2]), (1...31).contains(d) else {
            return nil
        }
        let key = String(format: "%04d-%02d-%02d", y, m, d)
        return HealthDay.date(key) == nil ? nil : key
    }
}
