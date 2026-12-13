import Foundation

/// Read-only fixtures. Never passed to HealthStore or persisted.
enum PreviewData {
    // MARK: - 30天真实感穿戴演示数据 + 3期连续体检演示记录生成器（便于装机后秒级体验完整图表与跨模态 AI 报告）

    static func generateDemo30DaysWearables() -> [WearableMetric] {
        let cal = Calendar.current
        let today = Date()
        let formatter = DateFormatter()
        formatter.dateFormat = "yyyy-MM-dd"

        return (0..<30).reversed().enumerated().map { idx, offset in
            let date = cal.date(byAdding: .day, value: -offset, to: today) ?? today
            let dateStr = formatter.string(from: date)

            // 模拟近 10 天由于工作熬夜导致静息心率微升、HRV 与深睡比例下降的真实生理波动趋势
            let recentFatigue = offset < 10
            let wave = sin(Double(idx) * 0.7)

            let rhr = (recentFatigue ? 65.5 : 59.5) + wave * 2.2
            let avgHr = rhr + 13.5 + cos(Double(idx) * 0.5) * 2.5
            let hrv = (recentFatigue ? 36.0 : 51.0) - wave * 4.5
            let totalSleep = Int(((recentFatigue ? 375.0 : 455.0) + cos(Double(idx) * 0.9) * 26.0).rounded())
            let deepSleep = Int((Double(totalSleep) * (recentFatigue ? 0.145 : 0.225)).rounded())
            let remSleep = Int((Double(totalSleep) * 0.21).rounded())
            let lightSleep = max(60, totalSleep - deepSleep - remSleep)
            let spo2 = ((97.4 + sin(Double(idx) * 0.4) * 0.8) * 10).rounded() / 10.0
            let steps = max(2400, Int(((recentFatigue ? 5400.0 : 8900.0) + sin(Double(idx) * 1.1) * 2100.0).rounded()))
            let calories = ((Double(steps) * 0.045) * 10).rounded() / 10.0
            let exercise = recentFatigue ? (idx % 3 == 0 ? 22 : 10) : (idx % 2 == 0 ? 42 : 28)

            return WearableMetric(
                date: dateStr,
                source: "DEMO",
                restingHeartRate: (rhr * 10).rounded() / 10.0,
                avgHeartRate: (avgHr * 10).rounded() / 10.0,
                maxHeartRate: (avgHr + 38).rounded(),
                minHeartRate: (rhr - 5).rounded(),
                hrvMs: (hrv * 10).rounded() / 10.0,
                sleepTotalMins: totalSleep,
                deepSleepMins: deepSleep,
                remSleepMins: remSleep,
                lightSleepMins: lightSleep,
                awakeMins: recentFatigue ? 24 : 11,
                spo2Avg: spo2,
                spo2Min: spo2 - 1.5,
                steps: steps,
                activeCalories: calories,
                exerciseMins: exercise
            )
        }
    }

    static func generateDemoHistoricalCheckups() -> [(MedicalRecord, [LabResult])] {
        let cal = Calendar.current
        let f = DateFormatter()
        f.dateFormat = "yyyy-MM-dd"
        let today = Date()

        let d1 = f.string(from: cal.date(byAdding: .month, value: -10, to: today) ?? today)
        let d2 = f.string(from: cal.date(byAdding: .month, value: -5, to: today) ?? today)
        let d3 = f.string(from: cal.date(byAdding: .day, value: -12, to: today) ?? today)

        func makeCheckup(date: String, title: String, ua: Double, ldl: Double, glu: Double, vitD: Double, tsh: Double) -> (MedicalRecord, [LabResult]) {
            let rec = MedicalRecord(
                recordType: .physicalExam,
                visitDate: date,
                hospitalName: title,
                department: "健康管理中心",
                diagnosis: ua > 428 ? "高尿酸血症；低密度脂蛋白偏高；维生素D不足" : "指标临界偏高，建议饮食运动干预",
                summary: "定期生化与代谢指标复查追踪（示例演示数据）",
                mimeType: "MANUAL",
                status: "CONFIRMED"
            )
            let labs = [
                LabResult(category: "肾功能/代谢", itemName: "尿酸 (UA)", normalizedName: "尿酸", valueNumeric: ua, valueText: String(format: "%.0f", ua), unit: "μmol/L", refLow: 208, refHigh: 428, refRangeText: "208 - 428", testDate: date),
                LabResult(category: "血脂", itemName: "低密度脂蛋白 (LDL-C)", normalizedName: "低密度脂蛋白(LDL-C)", valueNumeric: ldl, valueText: String(format: "%.2f", ldl), unit: "mmol/L", refLow: 0, refHigh: 3.37, refRangeText: "< 3.37", testDate: date),
                LabResult(category: "血糖代谢", itemName: "空腹血糖 (GLU)", normalizedName: "空腹血糖", valueNumeric: glu, valueText: String(format: "%.2f", glu), unit: "mmol/L", refLow: 3.90, refHigh: 6.10, refRangeText: "3.90 - 6.10", testDate: date),
                LabResult(category: "营养与微量元素", itemName: "25-羟基维生素D", normalizedName: "25-羟维生素D", valueNumeric: vitD, valueText: String(format: "%.1f", vitD), unit: "ng/mL", refLow: 30, refHigh: 100, refRangeText: "30 - 100", testDate: date),
                LabResult(category: "甲状腺功能", itemName: "促甲状腺激素 (TSH)", normalizedName: "促甲状腺激素(TSH)", valueNumeric: tsh, valueText: String(format: "%.2f", tsh), unit: "mIU/L", refLow: 0.27, refHigh: 4.20, refRangeText: "0.27 - 4.20", testDate: date)
            ].map { LabItemNormalizer.enrich($0) }
            return (rec, labs)
        }

        return [
            makeCheckup(date: d1, title: "春季年度体检报告（示例）", ua: 442, ldl: 3.45, glu: 5.05, vitD: 21.5, tsh: 2.10),
            makeCheckup(date: d2, title: "年中门诊生化复查（示例）", ua: 465, ldl: 3.58, glu: 5.22, vitD: 19.8, tsh: 2.48),
            makeCheckup(date: d3, title: "近期专项生化复查（示例）", ua: 492, ldl: 3.74, glu: 5.36, vitD: 17.6, tsh: 3.15)
        ]
    }
}
