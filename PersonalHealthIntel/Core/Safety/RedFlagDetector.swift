import Foundation

/// 本地确定性医疗安全护栏：不依赖大模型概率输出，优先用临床危急值与高危症状规则检测需要立即线下就医的红旗信号。
enum RedFlagDetector {

    private static let urgentSymptomKeywords: [String] = [
        "胸痛", "压榨感", "心前区痛", "呼吸困难", "喘憋", "窒息感",
        "晕厥", "昏迷", "意识不清", "咯血", "呕血", "黑便", "便血",
        "偏瘫", "言语不清", "口角歪斜", "单侧肢体无力", "单侧麻木", "剧烈头痛", "持续高热"
    ]

    static func detectAll(
        records: [MedicalRecordWithLabs],
        wearables: [WearableMetric],
        symptoms: [SymptomLog],
        extraQueryText: String = ""
    ) -> [String] {
        var alerts: [String] = []

        // 1. 扫描最新一期及近期的危急化验指标
        if let latestRecord = records.first(where: { !$0.labResults.isEmpty }) {
            for lab in latestRecord.labResults {
                if lab.abnormalFlag == .criticalHigh || lab.abnormalFlag == .criticalLow {
                    alerts.append("检验危急值提示：\(latestRecord.record.visitDate) 的【\(lab.normalizedName)】结果为 \(lab.valueText) \(lab.unit)（参考 \(lab.refRangeText)），处于危急区间，请尽快携带报告前往医院复诊。")
                    continue
                }
                if let val = lab.valueNumeric {
                    let unit = lab.unit.lowercased().replacingOccurrences(of: " ", with: "")
                    if lab.normalizedName == "血肌酐" && ["μmol/l", "µmol/l", "umol/l"].contains(unit) && val >= 442 {
                        alerts.append("肾功能重度异常提示：【血肌酐】达 \(val) \(lab.unit)，建议尽快前往肾内科线下就诊。")
                    } else if (lab.normalizedName == "谷丙转氨酶(ALT)" || lab.normalizedName == "谷草转氨酶(AST)") && unit == "u/l" && val >= 250 {
                        alerts.append("转氨酶显著升高提示：【\(lab.normalizedName)】达 \(val) \(lab.unit)，提示明显肝细胞损伤风险，建议及时消化内科/肝病科就诊。")
                    }
                }
            }
        }

        // 2. 扫描近 7 天穿戴设备极端生理信号
        let recent7 = HealthDay.recent(wearables, days: 7)
        let lowSpo2Days = recent7.filter { ($0.spo2Avg ?? 100) < 90.0 || ($0.spo2Min ?? 100) < 86.0 }
        if let worstSpo2 = lowSpo2Days.first {
            let valStr = worstSpo2.spo2Avg.map { String(format: "%.1f%%", $0) } ?? "<90%"
            alerts.append("低血氧预警：\(worstSpo2.date) 穿戴监测血氧低至 \(valStr)，若伴有胸闷气短或夜间憋醒，请及时前往呼吸科/心内科排查。")
        }

        let extremeHrDays = recent7.filter {
            guard let rhr = $0.restingHeartRate else { return false }
            return rhr >= 115.0 || rhr <= 38.0
        }
        if let hit = extremeHrDays.first, let rhr = hit.restingHeartRate {
            alerts.append("静息心率异常预警：\(hit.date) 静息心率为 \(Int(rhr)) bpm，明显偏离常规静息范围，如有心悸头晕请及时心内科做心电图检查。")
        }

        // 3. 扫描近期症状记录中的急重症关键词
        for sym in symptoms.prefix(10) {
            let combined = "\(sym.symptomName) \(sym.notes)"
            if let hitWord = urgentSymptomKeywords.first(where: { combined.contains($0) }) {
                alerts.append("高危症状提示：近期记录包含“\(hitWord)”（\(sym.loggedDate) · 程度 \(sym.severity)/10），此类症状不宜等待线上建议，请优先及时线下就医。")
            } else if sym.severity >= 9 {
                alerts.append("重度不适提示：\(sym.loggedDate) 记录的“\(sym.symptomName)”主观严重度达 \(sym.severity)/10，若症状持续或加重请及时就医。")
            }
        }

        // 4. 问答实时输入中的急症关键词检测
        if !extraQueryText.isEmpty {
            if let hitWord = urgentSymptomKeywords.first(where: { extraQueryText.contains($0) }) {
                alerts.append("急症安全提醒：你的提问中提及“\(hitWord)”。若你当前正在经历急性剧烈不适，请立即拨打急救电话或前往就近医院急诊科，切勿依赖 AI 延误诊治。")
            }
        }

        return Array(NSOrderedSet(array: alerts)) as? [String] ?? alerts
    }
}
