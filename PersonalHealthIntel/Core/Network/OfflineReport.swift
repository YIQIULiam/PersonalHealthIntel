import Foundation

extension HealthAnalysisEngine {
    /// Offline summaries describe the records. Missing data never implies a reassuring result.
    static func generateOfflineSmartReport(
        profile: UserProfile, records: [MedicalRecordWithLabs], wearablesDesc: [WearableMetric],
        symptoms: [SymptomLog], assembled: AssembledHealthContext, windowDays: Int
    ) -> HealthReport {
        let period = HealthDay.window(windowDays)
        let recent = HealthDay.recent(wearablesDesc, days: windowDays)
        let complaints = symptoms.filter { period.contains($0.loggedDate) }
        let latest = records.first { $0.record.status == "CONFIRMED" && !$0.labResults.isEmpty }
        let abnormal = latest?.labResults.filter { $0.abnormalFlag.isAbnormal } ?? []

        func average(_ name: String, _ values: [Double], _ unit: String) -> String? {
            guard !values.isEmpty else { return nil }
            let mean = values.reduce(0, +) / Double(values.count)
            return "\(name)平均 \(String(format: "%.1f", mean)) \(unit)（\(values.count) 天）"
        }

        let measurements = [
            average("睡眠", recent.compactMap(\.sleepTotalMins).map { Double($0) / 60 }, "小时"),
            average("静息心率", recent.compactMap(\.restingHeartRate), "bpm"),
            average("HRV", recent.compactMap(\.hrvMs), "ms"),
            average("步数", recent.compactMap(\.steps).map(Double.init), "步")
        ].compactMap { $0 }
        var overview = [profile.summary]
        if let latest {
            overview.append("最近一次检验（\(latest.record.visitDate)）有 \(abnormal.count) 项异常标记")
        } else {
            overview.append("还没有可对照的检验指标")
        }
        overview.append("近 \(windowDays) 天有 \(complaints.count) 条症状记录")
        overview.append(measurements.isEmpty ? "这段时间没有可汇总的穿戴数据" : measurements.joined(separator: "，"))

        let items = abnormal.map { lab in
            AbnormalCorrelationItem(
                indicator: "\(lab.normalizedName) · \(lab.valueText) \(lab.unit)（\(lab.abnormalFlag.label)）",
                interpretation: lab.refRangeText.isEmpty ? "请核对原单参考范围" : "原单参考范围 \(lab.refRangeText) \(lab.unit)",
                wearableCorrelation: "仅凭这些记录无法确定指标变化的原因。"
            )
        }
        let allergyNote = profile.allergies.isEmpty
            ? "过敏史未登记，如有已知过敏原请补充。"
            : "已登记过敏原为\(profile.allergies.joined(separator: "、"))，就诊时请再次核对。"
        let plan = ActionPlanPayload(
            dietAdvice: [allergyNote],
            exercisePrescription: ["记录运动时长和当时的感受，以便复诊时讨论。"],
            sleepAndRoutine: ["可以导入睡眠记录，与同一天的症状一起回顾。"],
            followUpReminders: ["保留检验原单，与医生确认是否需要复查以及复查时间。"]
        )
        var questions = ["结合我的病史和用药，接下来需要记录哪些变化？"]
        if !abnormal.isEmpty {
            let names = abnormal.prefix(3).map(\.normalizedName).joined(separator: "、")
            questions.append("这些指标（\(names)）的标记有什么意义？是否需要进一步检查？")
        }
        if let symptom = complaints.first {
            questions.append("最近记录了\(symptom.symptomName)，还需要补充哪些信息？")
        }
        return HealthReport(
            windowDays: windowDays, riskLevel: assembled.redFlags.isEmpty ? "SUMMARY" : "URGENT",
            hasRedFlags: !assembled.redFlags.isEmpty, redFlags: assembled.redFlags,
            overviewText: overview.joined(separator: "。") + "。", abnormalItems: items,
            actionPlan: plan, doctorQuestions: questions, contextMetaSummary: assembled.metaSummary,
            modelUsed: "本机记录汇总", privacyRedacted: assembled.privacyRedacted
        )
    }
}
