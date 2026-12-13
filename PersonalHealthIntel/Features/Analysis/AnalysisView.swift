import SwiftUI
import UIKit

struct AnalysisView: View {
    @EnvironmentObject private var store: HealthStore
    let onAskQuestionInChat: (String) -> Void
    let onJumpToAiSettings: () -> Void

    @State private var windowDays: Int = 30
    @State private var selectedReportId: Int64? = nil

    private var activeReport: HealthReport? {
        if let id = selectedReportId,
           let match = store.reports.first(where: { $0.id == id }) {
            return match
        }
        return store.reports.first
    }

    private var recentSymptoms: [SymptomLog] {
        let window = HealthDay.window(windowDays)
        return store.symptoms.filter { window.contains($0.loggedDate) }
    }

    var body: some View {
        let liveRedFlags = RedFlagDetector.detectAll(
            records: store.records.filter { $0.record.status == "CONFIRMED" },
            wearables: HealthDay.recent(store.wearableMetrics, days: windowDays),
            symptoms: recentSymptoms
        )

        ScrollView {
            VStack(spacing: 14) {
                // 医疗安全护栏 1：常驻醒目免责声明
                MedicalDisclaimerBanner(compact: false)

                // 医疗安全护栏 2：高危指标与危险症状实时置顶就医警示
                UrgentRedFlagCard(alerts: activeReport?.redFlags.isEmpty == false ? (activeReport?.redFlags ?? []) : liveRedFlags)

                // 1. 跨模态报告生成控制台
                generatorControlCard

                // 2. 历史评估报告切换栏
                if store.reports.count > 1 {
                    reportHistorySelector
                }

                // 3. 四段式结构化健康评估报告展示区
                if let report = activeReport {
                    reportContentSections(report)
                } else {
                    emptyReportPlaceholder
                }
            }
            .padding(16)
        }
        .background(Color(.systemGroupedBackground))
    }

    // MARK: - 生成控制台

    private var generatorControlCard: some View {
        let confirmedCount = store.records.filter { $0.record.status == "CONFIRMED" }.count
        let abnormalLabCount = store.records
            .filter { $0.record.status == "CONFIRMED" }
            .flatMap(\.labResults)
            .filter { $0.abnormalFlag.isAbnormal }
            .count
        let wearCount = HealthDay.recent(store.wearableMetrics, days: windowDays).count

        return VStack(alignment: .leading, spacing: 12) {
            HStack {
                VStack(alignment: .leading, spacing: 3) {
                    Text("健康记录与评估")
                        .font(.headline)
                    Text("将纳入：基础档案 + \(confirmedCount)份病历(\(abnormalLabCount)项异常) + \(wearCount)天穿戴 + \(recentSymptoms.count)条症状")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
                Spacer()
            }

            HStack {
                Text("记录周期")
                    .font(.caption.weight(.medium))
                    .foregroundStyle(.secondary)
                Spacer()
                Picker("周期", selection: $windowDays) {
                    Text("近 14 天").tag(14)
                    Text("近 30 天").tag(30)
                }
                .pickerStyle(.segmented)
                .frame(width: 160)
            }

            // 隐私脱敏开关（发送 LLM 前实时可控）
            Toggle(
                isOn: Binding(
                    get: { store.aiConfig.enablePrivacyRedaction },
                    set: { store.setPrivacyRedactionEnabled($0) }
                )
            ) {
                VStack(alignment: .leading, spacing: 1) {
                    Text("发送给大模型前执行 PII 隐私脱敏")
                        .font(.footnote.weight(.semibold))
                    Text("尝试隐藏身份标识，仍可能有遗漏。在线评估会发送健康资料。")
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                }
            }
            .tint(.teal)

            if !store.aiConfig.isConfigured {
                HStack(spacing: 8) {
                    Image(systemName: "key.fill")
                        .foregroundStyle(.orange)
                        .font(.caption)
                    Text("直接生成本机汇总，无需配置。可另选在线模型。")
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                    Spacer()
                    Button("去配置") {
                        onJumpToAiSettings()
                    }
                    .font(.caption.bold())
                }
                .padding(10)
                .background(
                    RoundedRectangle(cornerRadius: 10, style: .continuous)
                        .fill(Color.orange.opacity(0.10))
                )
            }

            HStack(spacing: 10) {
                Button {
                    Task {
                        if let created = await store.generateHealthReport(
                            windowDays: windowDays,
                            forceOfflineEngine: false
                        ) {
                            selectedReportId = created.id
                        }
                    }
                } label: {
                    HStack(spacing: 6) {
                        if store.isGeneratingReport {
                            ProgressView().tint(.white)
                            Text("正在深度关联分析…")
                        } else {
                            Image(systemName: "sparkles")
                            Text(store.aiConfig.isConfigured ? "发送给 AI 评估" : "生成本机汇总")
                        }
                    }
                    .font(.subheadline.bold())
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 11)
                }
                .buttonStyle(.borderedProminent)
                .tint(.teal)
                .disabled(store.isGeneratingReport)

                if store.aiConfig.isConfigured {
                    Button {
                        Task {
                            if let created = await store.generateHealthReport(
                                windowDays: windowDays,
                                forceOfflineEngine: true
                            ) {
                                selectedReportId = created.id
                            }
                        }
                    } label: {
                        Text("本机汇总")
                            .font(.caption.bold())
                            .padding(.vertical, 11)
                            .padding(.horizontal, 10)
                    }
                    .buttonStyle(.bordered)
                    .disabled(store.isGeneratingReport)
                }
            }
        }
        .padding(16)
        .background(
            RoundedRectangle(cornerRadius: 18, style: .continuous)
                .fill(Color(.secondarySystemGroupedBackground))
        )
    }

    // MARK: - 历史报告选择条

    private var reportHistorySelector: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 8) {
                ForEach(store.reports) { item in
                    let isSelected = item.id == activeReport?.id
                    Button {
                        selectedReportId = item.id
                    } label: {
                        Text(formatTimestamp(item.createdAt))
                            .font(.caption.weight(.semibold))
                            .padding(.horizontal, 12)
                            .padding(.vertical, 6)
                            .background(
                                Capsule().fill(isSelected ? Color.teal : Color(.secondarySystemGroupedBackground))
                            )
                            .foregroundStyle(isSelected ? .white : .primary)
                    }
                    .buttonStyle(.plain)
                }
            }
        }
    }

    // MARK: - 四段式结构化报告渲染

    private func reportContentSections(_ report: HealthReport) -> some View {
        VStack(alignment: .leading, spacing: 14) {
            // 板块 1：近期身体状态总览
            VStack(alignment: .leading, spacing: 10) {
                HStack {
                    Label("一、近期身体状态总览", systemImage: "heart.text.square.fill")
                        .font(.headline)
                        .foregroundStyle(.teal)
                    Spacer()
                    riskBadge(report.riskLevel)
                }

                Text(report.overviewText)
                    .font(.subheadline)
                    .lineSpacing(4)

                Divider()

                HStack {
                    Text("\(formatTimestamp(report.createdAt)) · \(report.modelUsed) · \(report.privacyRedacted ? "PII已脱敏" : "未脱敏")")
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                    Spacer()
                    ShareLink(item: buildShareableReportText(report)) {
                        Label("分享/导出", systemImage: "square.and.arrow.up")
                            .font(.caption2.bold())
                    }
                    Button(role: .destructive) {
                        Task { await store.deleteHealthReport(id: report.id) }
                    } label: {
                        Image(systemName: "trash")
                            .font(.caption2)
                    }
                    .padding(.leading, 6)
                }
            }
            .padding(16)
            .background(
                RoundedRectangle(cornerRadius: 16, style: .continuous)
                    .fill(Color(.secondarySystemGroupedBackground))
            )

            // 板块 2：异常指标解读与跨模态关联推测
            VStack(alignment: .leading, spacing: 12) {
                Label("二、异常指标解读与穿戴关联推测", systemImage: "waveform.path.ecg.rectangle.fill")
                    .font(.headline)
                    .foregroundStyle(.indigo)

                if report.abnormalItems.isEmpty {
                    Text("本次评估窗口内未发现显著异常化验指标，建议继续保持当前健康监测习惯。")
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                } else {
                    ForEach(report.abnormalItems) { item in
                        VStack(alignment: .leading, spacing: 8) {
                            Text(item.indicator)
                                .font(.subheadline.bold())
                                .foregroundStyle(.primary)

                            Text("医学解读：\(item.interpretation)")
                                .font(.footnote)
                                .foregroundStyle(.secondary)

                            if !item.wearableCorrelation.isEmpty {
                                HStack(alignment: .top, spacing: 6) {
                                    Image(systemName: "link")
                                        .font(.caption)
                                        .foregroundStyle(.teal)
                                        .padding(.top, 2)
                                    Text("跨模态关联推测：\(item.wearableCorrelation)")
                                        .font(.footnote)
                                        .foregroundStyle(.primary)
                                }
                                .padding(10)
                                .frame(maxWidth: .infinity, alignment: .leading)
                                .background(
                                    RoundedRectangle(cornerRadius: 10, style: .continuous)
                                        .fill(Color.teal.opacity(0.09))
                                )
                            }
                        }
                        .padding(12)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .background(
                            RoundedRectangle(cornerRadius: 12, style: .continuous)
                                .fill(Color(.tertiarySystemGroupedBackground))
                        )
                    }
                }
            }
            .padding(16)
            .background(
                RoundedRectangle(cornerRadius: 16, style: .continuous)
                    .fill(Color(.secondarySystemGroupedBackground))
            )

            // 板块 3：四维个性化行动建议
            VStack(alignment: .leading, spacing: 12) {
                Label("三、可落地个性化行动建议", systemImage: "checklist")
                    .font(.headline)
                    .foregroundStyle(.teal)

                actionDimensionBox(
                    title: "饮食调整",
                    icon: "fork.knife",
                    color: .green,
                    items: report.actionPlan.dietAdvice
                )
                actionDimensionBox(
                    title: "运动处方",
                    icon: "figure.run",
                    color: .blue,
                    items: report.actionPlan.exercisePrescription
                )
                actionDimensionBox(
                    title: "作息与恢复改善",
                    icon: "moon.stars.fill",
                    color: .indigo,
                    items: report.actionPlan.sleepAndRoutine
                )
                actionDimensionBox(
                    title: "复查与随访提醒",
                    icon: "calendar.badge.clock",
                    color: .orange,
                    items: report.actionPlan.followUpReminders
                )
            }
            .padding(16)
            .background(
                RoundedRectangle(cornerRadius: 16, style: .continuous)
                    .fill(Color(.secondarySystemGroupedBackground))
            )

            // 板块 4：下次就医沟通清单
            if !report.doctorQuestions.isEmpty {
                VStack(alignment: .leading, spacing: 10) {
                    HStack {
                        Label("四、下次就医沟通问题清单", systemImage: "stethoscope")
                            .font(.headline)
                            .foregroundStyle(.orange)
                        Spacer()
                        Button {
                            UIPasteboard.general.string = report.doctorQuestions.enumerated()
                                .map { "\($0.offset + 1). \($0.element)" }
                                .joined(separator: "\n")
                            store.bannerNotice = "就医问题清单已复制到剪贴板"
                        } label: {
                            Label("复制清单", systemImage: "doc.on.doc")
                                .font(.caption2.bold())
                        }
                        .buttonStyle(.bordered)
                    }

                    Text("建议就诊时向接诊医生重点咨询以下具体问题（点击任意问题可先向健康问答助手演练追问）：")
                        .font(.caption)
                        .foregroundStyle(.secondary)

                    ForEach(Array(report.doctorQuestions.enumerated()), id: \.offset) { idx, q in
                        Button {
                            onAskQuestionInChat(q)
                        } label: {
                            HStack(alignment: .top, spacing: 10) {
                                Text("Q\(idx + 1)")
                                    .font(.caption.bold())
                                    .foregroundStyle(.white)
                                    .padding(.horizontal, 7)
                                    .padding(.vertical, 3)
                                    .background(Capsule().fill(Color.orange))

                                Text(q)
                                    .font(.footnote)
                                    .foregroundStyle(.primary)
                                    .multilineTextAlignment(.leading)

                                Spacer()
                                Image(systemName: "bubble.right")
                                    .font(.caption)
                                    .foregroundStyle(.teal)
                            }
                            .padding(11)
                            .background(
                                RoundedRectangle(cornerRadius: 12, style: .continuous)
                                    .fill(Color(.tertiarySystemGroupedBackground))
                            )
                        }
                        .buttonStyle(.plain)
                    }
                }
                .padding(16)
                .background(
                    RoundedRectangle(cornerRadius: 16, style: .continuous)
                        .fill(Color(.secondarySystemGroupedBackground))
                )
            }
        }
    }

    private func actionDimensionBox(
        title: String,
        icon: String,
        color: Color,
        items: [String]
    ) -> some View {
        Group {
            if !items.isEmpty {
                VStack(alignment: .leading, spacing: 6) {
                    HStack(spacing: 6) {
                        Image(systemName: icon)
                            .foregroundStyle(color)
                            .font(.subheadline)
                        Text(title)
                            .font(.subheadline.bold())
                            .foregroundStyle(color)
                    }
                    ForEach(items, id: \.self) { line in
                        Text("• \(line)")
                            .font(.footnote)
                            .foregroundStyle(.primary)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                }
                .padding(12)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(
                    RoundedRectangle(cornerRadius: 12, style: .continuous)
                        .fill(color.opacity(0.08))
                )
            }
        }
    }

    private var emptyReportPlaceholder: some View {
        VStack(spacing: 10) {
            Image(systemName: "waveform.path.ecg")
                .font(.system(size: 36))
                .foregroundStyle(.teal)
            Text("尚未生成周期健康评估报告")
                .font(.headline)
            Text("点击上方“生成综合评估”按钮，系统将自动串联你的个人档案、异常体检指标、穿戴睡眠/心率趋势与近期症状，输出四段式健康建议与就医清单。")
                .font(.caption)
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
        }
        .padding(26)
        .frame(maxWidth: .infinity)
        .background(
            RoundedRectangle(cornerRadius: 18, style: .continuous)
                .fill(Color(.secondarySystemGroupedBackground))
        )
    }

    private func riskBadge(_ level: String) -> some View {
        let (label, color): (String, Color) = {
            switch level {
            case "URGENT": return ("建议尽快就医", .red)
            case "HIGH": return ("重点关注风险", .red)
            case "MODERATE": return ("中度关注", .orange)
            case "LOW": return ("低风险", .green)
            default: return ("仅记录汇总", .secondary)
            }
        }()
        return Text(label)
            .font(.caption2.bold())
            .foregroundStyle(.white)
            .padding(.horizontal, 9)
            .padding(.vertical, 4)
            .background(Capsule().fill(color))
    }

    private func formatTimestamp(_ ts: TimeInterval) -> String {
        let f = DateFormatter()
        f.dateFormat = "MM-dd HH:mm"
        return f.string(from: Date(timeIntervalSince1970: ts))
    }

    private func buildShareableReportText(_ r: HealthReport) -> String {
        var lines: [String] = []
        lines.append("【智健档案 · 个性化健康综合评估报告】")
        lines.append("免责声明：本报告仅供参考，不构成临床医疗诊断或处方依据。\n")
        lines.append("一、近期身体状态总览：\n\(r.overviewText)\n")
        if !r.abnormalItems.isEmpty {
            lines.append("二、异常指标与跨模态关联解读：")
            for item in r.abnormalItems {
                lines.append("- \(item.indicator)\n  解读：\(item.interpretation)\n  关联：\(item.wearableCorrelation)")
            }
            lines.append("")
        }
        lines.append("三、个性化行动建议：")
        r.actionPlan.dietAdvice.forEach { lines.append("- [饮食] \($0)") }
        r.actionPlan.exercisePrescription.forEach { lines.append("- [运动] \($0)") }
        r.actionPlan.sleepAndRoutine.forEach { lines.append("- [作息] \($0)") }
        r.actionPlan.followUpReminders.forEach { lines.append("- [复查] \($0)") }
        if !r.doctorQuestions.isEmpty {
            lines.append("\n四、下次就医沟通问题清单：")
            for (i, q) in r.doctorQuestions.enumerated() {
                lines.append("\(i + 1). \(q)")
            }
        }
        return lines.joined(separator: "\n")
    }
}
