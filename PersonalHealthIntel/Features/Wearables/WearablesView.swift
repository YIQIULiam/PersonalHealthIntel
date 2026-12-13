import SwiftUI
import UIKit
import UniformTypeIdentifiers

struct WearablesView: View {
    @EnvironmentObject private var store: HealthStore

    @State private var showingFileImporter = false
    @State private var showingAppleHealthGuide = false
    @State private var showingPreview = false
    @State private var showingManualEntry = false
    @State private var templateFileURL: URL? = Self.prepareCSVTemplateURL()

    var body: some View {
        ScrollView {
            VStack(spacing: 14) {
                MedicalDisclaimerBanner(compact: true)

                // 1. 多源穿戴数据导入卡片
                importHubCard

                // 2. 最近导入结果通知卡
                if let summary = store.lastWearableImportSummary {
                    importResultBanner(summary)
                }

                // 3. 近 14 天核心生理均值快照
                if !HealthDay.recent(store.wearableMetrics, days: 14).isEmpty {
                    recentAveragesCard
                }

                // 4. 按自然日聚合明细列表
                dailyHistorySection
            }
            .padding(16)
        }
        .background(Color(.systemGroupedBackground))
        .fileImporter(
            isPresented: $showingFileImporter,
            allowedContentTypes: [.xml, .commaSeparatedText, .json, .plainText, .data],
            allowsMultipleSelection: false
        ) { result in
            switch result {
            case .success(let urls):
                guard let url = urls.first else { return }
                Task { await store.importWearableFile(from: url) }
            case .failure(let err):
                store.bannerNotice = "文件选择取消：\(err.localizedDescription)"
            }
        }
        .sheet(isPresented: $showingPreview) { TrendsPreview() }
        .sheet(isPresented: $showingManualEntry) {
            ManualWearableEntrySheet()
        }
    }

    // MARK: - Subviews

    private var importHubCard: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                VStack(alignment: .leading, spacing: 3) {
                    Text("导入 Apple Health 或手环穿戴数据")
                        .font(.headline)
                    Text("导入同一天时只更新有值的字段。请使用按日汇总的表格。")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
                Spacer()
            }

            Button {
                showingFileImporter = true
            } label: {
                HStack(spacing: 8) {
                    if store.isImportingWearables {
                        ProgressView().tint(.white)
                        Text("正在流式解析并按日聚合…")
                    } else {
                        Image(systemName: "square.and.arrow.down.fill")
                        Text("选择 export.xml / CSV / JSON 文件导入")
                    }
                }
                .font(.subheadline.bold())
                .frame(maxWidth: .infinity)
                .padding(.vertical, 12)
            }
            .buttonStyle(.borderedProminent)
            .tint(.teal)
            .disabled(store.isImportingWearables)

            HStack(spacing: 10) {
                if let templateURL = templateFileURL {
                    ShareLink(item: templateURL) {
                        Label("导出标准 CSV 模板", systemImage: "tablecells")
                            .font(.caption.weight(.semibold))
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 8)
                            .background(
                                RoundedRectangle(cornerRadius: 10, style: .continuous)
                                    .fill(Color(.tertiarySystemGroupedBackground))
                            )
                    }
                    .buttonStyle(.plain)
                }

                Button {
                    showingManualEntry = true
                } label: {
                    Label("补录单日", systemImage: "plus.circle")
                        .font(.caption.weight(.semibold))
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 8)
                        .background(
                            RoundedRectangle(cornerRadius: 10, style: .continuous)
                                .fill(Color(.tertiarySystemGroupedBackground))
                        )
                }
                .buttonStyle(.plain)

                Button {
                    showingPreview = true
                } label: {
                    Label("预览示例", systemImage: "wand.and.stars")
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(.teal)
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 8)
                        .background(
                            RoundedRectangle(cornerRadius: 10, style: .continuous)
                                .fill(Color.teal.opacity(0.12))
                        )
                }
                .buttonStyle(.plain)
            }

            DisclosureGroup("如何从 iPhone「健康」App 导出 Apple Watch / 手机数据？", isExpanded: $showingAppleHealthGuide) {
                VStack(alignment: .leading, spacing: 6) {
                    Text("1. 打开系统自带「健康」App，点击右上角个人头像 → 滑到底部点击「导出所有健康数据」。")
                    Text("2. 导出完成后选择「存储到“文件”」，在“文件”App 中轻点一下 `导出.zip` 自动解压。")
                    Text("3. 回到本页面点击上方按钮，进入解压出的 `apple_health_export` 文件夹选择 `export.xml` 即可（内置流式解析引擎，数百 MB 文件也不会卡顿）。")
                }
                .font(.caption)
                .foregroundStyle(.secondary)
                .padding(.top, 6)
            }
            .font(.caption.weight(.semibold))
            .tint(.teal)
        }
        .padding(16)
        .background(
            RoundedRectangle(cornerRadius: 18, style: .continuous)
                .fill(Color(.secondarySystemGroupedBackground))
        )
    }

    private func importResultBanner(_ summary: WearableImportSummary) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack {
                Image(systemName: "checkmark.circle.fill")
                    .foregroundStyle(.green)
                Text("\(summary.sourceLabel) 导入完成：共聚合 \(summary.importedDays) 天")
                    .font(.subheadline.bold())
            }
            Text("覆盖区间：\(summary.earliestDate) 至 \(summary.latestDate)（处理原始记录 \(summary.totalRawSamplesProcessed) 条）")
                .font(.caption)
                .foregroundStyle(.secondary)
        }
        .padding(14)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(
            RoundedRectangle(cornerRadius: 14, style: .continuous)
                .fill(Color.green.opacity(0.10))
        )
    }

    private var recentAveragesCard: some View {
        let recent14 = HealthDay.recent(store.wearableMetrics, days: 14)
        let rhrs = recent14.compactMap(\.restingHeartRate)
        let hrvs = recent14.compactMap(\.hrvMs)
        let sleeps = recent14.compactMap(\.sleepTotalMins)
        let steps = recent14.compactMap(\.steps)

        let avgRhr = rhrs.isEmpty ? "--" : String(format: "%.1f bpm", rhrs.reduce(0, +) / Double(rhrs.count))
        let avgHrv = hrvs.isEmpty ? "--" : String(format: "%.1f ms", hrvs.reduce(0, +) / Double(hrvs.count))
        let avgSleep = sleeps.isEmpty ? "--" : String(format: "%.1f 小时", Double(sleeps.reduce(0, +)) / Double(sleeps.count) / 60.0)
        let avgSteps = steps.isEmpty ? "--" : "\(steps.reduce(0, +) / steps.count) 步"

        return VStack(alignment: .leading, spacing: 10) {
            Text("近 14 天 · 已记录日期的平均值")
                .font(.headline)

            LazyVGrid(columns: [GridItem(.flexible()), GridItem(.flexible())], spacing: 10) {
                metricBox(title: "平均静息心率", value: avgRhr, icon: "heart.fill", color: .pink)
                metricBox(title: "平均 HRV (SDNN)", value: avgHrv, icon: "waveform.path.ecg", color: .purple)
                metricBox(title: "日均睡眠时长", value: avgSleep, icon: "bed.double.fill", color: .indigo)
                metricBox(title: "日均活动步数", value: avgSteps, icon: "figure.walk", color: .teal)
            }
        }
        .padding(16)
        .background(
            RoundedRectangle(cornerRadius: 16, style: .continuous)
                .fill(Color(.secondarySystemGroupedBackground))
        )
    }

    private func metricBox(title: String, value: String, icon: String, color: Color) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack {
                Image(systemName: icon)
                    .foregroundStyle(color)
                    .font(.caption)
                Text(title)
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            Text(value)
                .font(.subheadline.bold())
        }
        .padding(10)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(
            RoundedRectangle(cornerRadius: 12, style: .continuous)
                .fill(Color(.tertiarySystemGroupedBackground))
        )
    }

    private var dailyHistorySection: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Text("按日聚合记录 (\(store.wearableMetrics.count) 天)")
                    .font(.headline)
                Spacer()
            }

            if store.wearableMetrics.isEmpty {
                Text("暂无穿戴数据。可导入 Apple Health export.xml / 手环 CSV，或点击上方“预览示例”快速预览健康趋势看板。")
                    .font(.footnote)
                    .foregroundStyle(.secondary)
                    .padding(.vertical, 12)
            } else {
                LazyVStack(spacing: 8) {
                    ForEach(store.wearableMetrics.prefix(45)) { day in
                        HStack {
                            VStack(alignment: .leading, spacing: 4) {
                                HStack(spacing: 6) {
                                    Text(day.date)
                                        .font(.subheadline.bold())
                                    Text(day.source)
                                        .font(.caption2)
                                        .padding(.horizontal, 6)
                                        .padding(.vertical, 2)
                                        .background(Capsule().fill(Color.teal.opacity(0.12)))
                                        .foregroundStyle(.teal)
                                }

                                Text(formatDaySummary(day))
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                            }
                            Spacer()
                            Button(role: .destructive) {
                                Task { await store.deleteWearableDay(date: day.date) }
                            } label: {
                                Image(systemName: "trash")
                                    .font(.caption)
                            }
                        }
                        .padding(12)
                        .background(
                            RoundedRectangle(cornerRadius: 12, style: .continuous)
                                .fill(Color(.tertiarySystemGroupedBackground))
                        )
                    }
                }
            }
        }
        .padding(16)
        .background(
            RoundedRectangle(cornerRadius: 16, style: .continuous)
                .fill(Color(.secondarySystemGroupedBackground))
        )
    }

    private func formatDaySummary(_ m: WearableMetric) -> String {
        var parts: [String] = []
        if let rhr = m.restingHeartRate { parts.append("静息 \(Int(rhr))bpm") }
        if let hrv = m.hrvMs { parts.append("HRV \(Int(hrv))ms") }
        if let slp = m.sleepTotalMins {
            let hrs = String(format: "%.1fh", Double(slp) / 60.0)
            if let deepPct = m.deepSleepRatioPercent {
                parts.append("睡眠 \(hrs)(深睡\(Int(deepPct))%)")
            } else {
                parts.append("睡眠 \(hrs)")
            }
        }
        if let spo2 = m.spo2Avg { parts.append("血氧 \(String(format: "%.0f%%", spo2))") }
        if let steps = m.steps { parts.append("\(steps)步") }
        return parts.joined(separator: " · ")
    }

    private static func prepareCSVTemplateURL() -> URL? {
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("wearable-template.csv")
        try? WearableCSVJSONParser.standardCSVTemplate.write(to: url, atomically: true, encoding: .utf8)
        return url
    }
}
