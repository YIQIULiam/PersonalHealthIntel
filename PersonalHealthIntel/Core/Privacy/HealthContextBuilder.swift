import Foundation

struct AssembledHealthContext: Sendable {
    let contextText: String
    let metaSummary: String
    let redFlags: [String]
    let privacyRedacted: Bool
}

/// 跨模态健康上下文组装器：将个人基础档案、历次检验指标变化趋势、近 14-30 天穿戴设备基线偏移及近期症状用药压缩为高信噪比结构化上下文。
enum HealthContextBuilder {

    static func build(
        profile: UserProfile,
        records: [MedicalRecordWithLabs],
        wearablesDesc: [WearableMetric],
        symptoms: [SymptomLog],
        medications: [MedicationRecord],
        windowDays: Int = 30,
        enablePrivacyRedaction: Bool,
        extraQueryText: String = ""
    ) -> AssembledHealthContext {
        let confirmedRecords = records.filter { $0.record.status == "CONFIRMED" }
        let windowWearables = HealthDay.recent(wearablesDesc, days: windowDays)
        let activeMeds = medications.filter(\.isActive)
        let period = HealthDay.window(windowDays)
        let recentSymptoms = symptoms.filter { period.contains($0.loggedDate) }

        let redFlags = RedFlagDetector.detectAll(
            records: confirmedRecords,
            wearables: windowWearables,
            symptoms: recentSymptoms,
            extraQueryText: extraQueryText
        )

        var lines: [String] = []

        // 1. 个人基础档案
        lines.append("【一、个人基础档案】")
        lines.append("- 基本体征：\(profile.summary)，血型 \(profile.bloodType)")
        lines.append("- 过敏史（饮食与建议严禁触碰）：\(profile.allergies.isEmpty ? "未登记" : profile.allergies.joined(separator: "、"))")
        lines.append("- 既往病史/慢病：\(profile.chronicConditions.isEmpty ? "未登记" : profile.chronicConditions.joined(separator: "、"))")
        lines.append("- 家族病史：\(profile.familyHistory.isEmpty ? "未登记" : profile.familyHistory.joined(separator: "、"))")
        lines.append("- 作息与饮食：作息[\(profile.sleepHabit)]；饮食[\(profile.dietHabit)]；运动[\(profile.exerciseHabit)]；烟酒[\(profile.smokingAlcohol)]；职业与压力[\(profile.occupationStress)]")
        lines.append("- 健康管理目标：\(profile.healthGoals)")

        // 2. 医疗病历与异常指标跨期斜率追踪
        lines.append("\n【二、历次病历摘要与检验指标追踪】")
        if confirmedRecords.isEmpty {
            lines.append("- 暂未上传病历或体检检查单。")
        } else {
            for recItem in confirmedRecords.prefix(5) {
                let r = recItem.record
                let place = enablePrivacyRedaction
                    ? "[医疗机构已脱敏]"
                    : ([r.hospitalName, r.department].filter { !$0.isEmpty }.joined(separator: " "))
                lines.append("- [\(r.visitDate)] \(r.recordType.label) \(place) | 诊断：\(r.diagnosis.isEmpty ? "未注明" : r.diagnosis) | 摘要：\(r.summary)")
            }

            // 按标准化指标名汇总所有异常指标及历次变化序列
            let allLabsAsc = confirmedRecords
                .sorted { $0.record.visitDate < $1.record.visitDate }
                .flatMap(\.labResults)
            let grouped = Dictionary(grouping: allLabsAsc, by: { $0.seriesKey })

            var abnormalSummaries: [String] = []
            var normalKeySummaries: [String] = []

            for (normName, history) in grouped.sorted(by: { $0.key < $1.key }) {
                guard let latest = history.last else { continue }
                let hasAnyAbnormal = history.contains { $0.abnormalFlag.isAbnormal }
                let refInfo = latest.refRangeText.isEmpty ? "" : "（参考范围 \(latest.refRangeText) \(latest.unit)）"
                if history.count >= 2 {
                    let chain = history.map { "\($0.testDate): \($0.valueText)" }.joined(separator: " -> ")
                    let entry = "  * \(normName)\(refInfo)：历次变化 [\(chain)]，最新状态：\(latest.abnormalFlag.label)"
                    if hasAnyAbnormal {
                        abnormalSummaries.append(entry)
                    } else {
                        normalKeySummaries.append(entry)
                    }
                } else {
                    let entry = "  * \(normName)（\(latest.testDate)）：\(latest.valueText) \(latest.unit)\(refInfo) [\(latest.abnormalFlag.label)]"
                    if hasAnyAbnormal {
                        abnormalSummaries.append(entry)
                    } else {
                        normalKeySummaries.append(entry)
                    }
                }
            }

            if !abnormalSummaries.isEmpty {
                lines.append("- 异常或曾异常指标重点追踪：")
                lines.append(contentsOf: abnormalSummaries)
            }
            if !normalKeySummaries.isEmpty {
                lines.append("- 主要正常范围内指标快照（供排除参考）：")
                lines.append(contentsOf: normalKeySummaries.prefix(12))
            }
        }

        // 3. 穿戴设备时间序列统计与近 7 天基线偏移特征
        lines.append("\n【三、近 \(windowDays) 天穿戴设备生理趋势】")
        if windowWearables.isEmpty {
            lines.append("- 暂未导入穿戴设备数据。")
        } else {
            let earliest = windowWearables.last?.date ?? ""
            let latestDate = windowWearables.first?.date ?? ""
            lines.append("- 覆盖周期：\(earliest) 至 \(latestDate)（共 \(windowWearables.count) 天有效记录）")

            let rhrs = windowWearables.compactMap(\.restingHeartRate)
            let hrvs = windowWearables.compactMap(\.hrvMs)
            let sleeps = windowWearables.compactMap(\.sleepTotalMins)
            let deepRatios = windowWearables.compactMap(\.deepSleepRatioPercent)
            let spo2s = windowWearables.compactMap(\.spo2Avg)
            let steps = windowWearables.compactMap(\.steps)

            if !rhrs.isEmpty {
                lines.append("- 静息心率：周期均值 \(fmt(avg(rhrs))) bpm（区间 \(fmt(rhrs.min() ?? 0)) ~ \(fmt(rhrs.max() ?? 0)) bpm）")
            }
            if !hrvs.isEmpty {
                lines.append("- 心率变异性 (HRV SDNN)：周期均值 \(fmt(avg(hrvs))) ms（区间 \(fmt(hrvs.min() ?? 0)) ~ \(fmt(hrvs.max() ?? 0)) ms）")
            }
            if !sleeps.isEmpty {
                let shortSleepDays = sleeps.filter { $0 < 390 }.count // < 6.5h
                let deepStr = deepRatios.isEmpty ? "" : "，平均深睡占比 \(fmt(avg(deepRatios)))%"
                lines.append("- 睡眠质量：日均睡眠 \(fmt(avg(sleeps.map(Double.init)) / 60.0)) 小时\(deepStr)，睡眠不足 6.5 小时的天数：\(shortSleepDays) 天")
            }
            if !spo2s.isEmpty {
                lines.append("- 血氧饱和度：日均 \(fmt(avg(spo2s)))%（最低单日均值 \(fmt(spo2s.min() ?? 0))%）")
            }
            if !steps.isEmpty {
                lines.append("- 日常活动：日均步数 \(Int(avg(steps.map(Double.init)).rounded())) 步")
            }

            // 计算近 7 天相较前序基线的趋势偏移，辅助跨模态关联分析
            if windowWearables.count >= 10 {
                let week = HealthDay.window(7)
                let recent7 = windowWearables.filter { week.contains($0.date) }
                let baseline = windowWearables.filter { $0.date < week.lowerBound }
                var shifts: [String] = []

                let r7Hrv = recent7.compactMap(\.hrvMs)
                let baseHrv = baseline.compactMap(\.hrvMs)
                if !r7Hrv.isEmpty && !baseHrv.isEmpty && avg(baseHrv) > 0 {
                    let pct = ((avg(r7Hrv) - avg(baseHrv)) / avg(baseHrv)) * 100.0
                    shifts.append("近7天HRV均值 \(fmt(avg(r7Hrv)))ms（较前期基线 \(fmt(avg(baseHrv)))ms 变化 \(signedFmt(pct))%）")
                }

                let r7Rhr = recent7.compactMap(\.restingHeartRate)
                let baseRhr = baseline.compactMap(\.restingHeartRate)
                if !r7Rhr.isEmpty && !baseRhr.isEmpty {
                    let diff = avg(r7Rhr) - avg(baseRhr)
                    shifts.append("近7天静息心率均值 \(fmt(avg(r7Rhr)))bpm（较前期基线变化 \(signedFmt(diff)) bpm）")
                }

                let r7Sleep = recent7.compactMap(\.sleepTotalMins).map { Double($0) / 60.0 }
                let baseSleep = baseline.compactMap(\.sleepTotalMins).map { Double($0) / 60.0 }
                if !r7Sleep.isEmpty && !baseSleep.isEmpty {
                    let diff = avg(r7Sleep) - avg(baseSleep)
                    shifts.append("近7天日均睡眠 \(fmt(avg(r7Sleep)))h（较前期基线变化 \(signedFmt(diff))h）")
                }

                if !shifts.isEmpty {
                    lines.append("- 【近期基线偏移特征】：\(shifts.joined(separator: "；"))")
                }
            }
        }

        // 4. 日常症状与在用药物/补剂
        lines.append("\n【四、近期不适症状与在用药物/补剂】")
        if recentSymptoms.isEmpty {
            lines.append("- 近期症状：无手动记录的不适症状。")
        } else {
            lines.append("- 近期不适症状记录：")
            for s in recentSymptoms.prefix(12) {
                lines.append("  * [\(s.loggedDate)] \(s.symptomName)（程度 \(s.severity)/10，部位：\(s.bodyPart.isEmpty ? "未填" : s.bodyPart)，持续：\(s.duration.isEmpty ? "未填" : s.duration)，备注：\(s.notes.isEmpty ? "无" : s.notes)）")
            }
        }

        if activeMeds.isEmpty {
            lines.append("- 当前在用药物/补剂：无。")
        } else {
            lines.append("- 当前正在服用的药物或营养补剂：")
            for m in activeMeds {
                lines.append("  * [\(m.category.label)] \(m.name) — \(m.dosage) \(m.frequency)（目的：\(m.purpose.isEmpty ? "未填" : m.purpose)）")
            }
        }

        if !redFlags.isEmpty {
            lines.append("\n【五、本地规则引擎已触发的高危预警（请在回答中优先提醒线下就医）】")
            for rf in redFlags {
                lines.append("- \(rf)")
            }
        }

        let rawJoined = lines.joined(separator: "\n")
        let knownHospitals = confirmedRecords.map(\.record.hospitalName)
        let knownDoctors = confirmedRecords.map(\.record.doctorName)

        let finalContext = enablePrivacyRedaction
            ? PrivacySanitizer.sanitize(
                text: rawJoined,
                profile: profile,
                knownHospitals: knownHospitals,
                knownDoctors: knownDoctors
            )
            : rawJoined

        let totalAbnormalLabs = confirmedRecords.flatMap(\.labResults).filter { $0.abnormalFlag.isAbnormal }.count
        let meta = "纳入 \(confirmedRecords.count) 份病历（\(totalAbnormalLabs) 项次异常指标）· \(windowWearables.count) 天穿戴数据 · \(recentSymptoms.count) 条症状 · \(activeMeds.count) 项在用药物/补剂"

        return AssembledHealthContext(
            contextText: finalContext,
            metaSummary: meta,
            redFlags: redFlags,
            privacyRedacted: enablePrivacyRedaction
        )
    }

    private static func avg(_ arr: [Double]) -> Double {
        guard !arr.isEmpty else { return 0 }
        return arr.reduce(0, +) / Double(arr.count)
    }

    private static func fmt(_ v: Double) -> String {
        String(format: "%.1f", v)
    }

    private static func signedFmt(_ v: Double) -> String {
        String(format: "%+.1f", v)
    }
}
