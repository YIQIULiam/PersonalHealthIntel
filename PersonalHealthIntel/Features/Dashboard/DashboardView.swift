import SwiftUI
import UIKit

struct DashboardView: View {
    @EnvironmentObject private var store: HealthStore
    let onOpenWearables: () -> Void
    let onJumpToProfileSegment: (Int) -> Void

    var body: some View {
        let totalAbnormalCount = store.records
            .first?
            .labResults
            .filter { $0.abnormalFlag.isAbnormal }
            .count ?? 0

        let latestWearable = store.wearableMetrics.first

        ScrollView {
            VStack(spacing: 14) {
                // 1. 个人体征与最新健康状态速览头卡
                profileSnapshotCard
                MedicalDisclaimerBanner(compact: true)

                // 2. 四维实时健康指标速览网格
                quickKpiGrid(latestWearable: latestWearable, latestAbnormalCount: totalAbnormalCount)

                // 3. Apple Swift Charts 多维穿戴趋势图（心率/HRV、睡眠阶段、步数/血氧）
                WearableTrendChartsCard(allMetricsDesc: store.wearableMetrics, onOpenWearables: onOpenWearables)

                // 4. 跨次体检异常医疗指标追踪折线图（带绿色正常参考范围阴影带）
                AbnormalLabTrendChartCard(recordsWithLabs: store.records)

                // 5. 个人健康时间轴（历次就诊、异常指标增减幅度与主观症状串联）
                HealthTimelineSection(
                    records: store.records,
                    symptoms: store.symptoms
                )
            }
            .padding(16)
        }
        .background(Color(.systemGroupedBackground))
    }

    // MARK: - Subviews

    private var profileSnapshotCard: some View {
        VStack(alignment: .leading, spacing: 14) {
            Button { onJumpToProfileSegment(0) } label: {
                VStack(alignment: .leading, spacing: 7) {
                    Label(Date.now.formatted(.dateTime.month().day().weekday()), systemImage: "waveform.path.ecg")
                        .font(.subheadline.weight(.medium))
                        .foregroundStyle(ProfileStyle.mint)
                    Text(store.profile.nickname.isEmpty ? "我的健康档案" : store.profile.nickname)
                        .font(.title2.bold())
                    Text(store.profile.summary)
                        .font(.footnote)
                        .foregroundStyle(.white.opacity(0.84))
                }
                .multilineTextAlignment(.leading)
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.trailing, 66)
                .overlay(alignment: .trailing) {
                    Image(systemName: "waveform.path.ecg")
                        .font(.system(size: 62, weight: .thin))
                        .foregroundStyle(ProfileStyle.mint)
                        .accessibilityHidden(true)
                }
            }
            .buttonStyle(.plain)
            HStack(spacing: 10) {
                Button { onJumpToProfileSegment(1) } label: {
                    Label("症状与用药", systemImage: "pills")
                        .frame(maxWidth: .infinity, minHeight: 32)
                }
                .buttonStyle(.borderedProminent)
                .tint(ProfileStyle.mint)
                .foregroundStyle(ProfileStyle.ink)
                Button(action: onOpenWearables) {
                    Label("导入穿戴", systemImage: "applewatch")
                        .frame(maxWidth: .infinity, minHeight: 32)
                }
                .buttonStyle(.bordered)
                .tint(.white)
            }
            .font(.subheadline.weight(.semibold))
        }
        .padding(20)
        .foregroundStyle(.white)
        .background(
            LinearGradient(colors: [ProfileStyle.ink, Color(red: 0.06, green: 0.30, blue: 0.29)],
                           startPoint: .topLeading, endPoint: .bottomTrailing),
            in: RoundedRectangle(cornerRadius: 24, style: .continuous)
        )
    }

    private func quickKpiGrid(latestWearable: WearableMetric?, latestAbnormalCount: Int) -> some View {
        let sleepText: String = {
            guard let mins = latestWearable?.sleepTotalMins else { return "--" }
            return String(format: "%.1f h", Double(mins) / 60.0)
        }()
        let sleepSub: String = {
            if let ratio = latestWearable?.deepSleepRatioPercent {
                return "深睡占比 \(String(format: "%.0f%%", ratio))"
            }
            return "穿戴已累计 \(store.wearableMetrics.count) 天"
        }()

        let hrvText: String = {
            if let hrv = latestWearable?.hrvMs {
                return "\(Int(hrv.rounded())) ms"
            }
            return "--"
        }()
        let rhrSub: String = {
            if let rhr = latestWearable?.restingHeartRate {
                return "静息心率 \(Int(rhr.rounded())) bpm"
            }
            return "等待导入心率数据"
        }()

        return LazyVGrid(columns: [GridItem(.flexible()), GridItem(.flexible())], spacing: 10) {
            kpiTile(
                title: latestWearable.map { "睡眠 · " + String($0.date.suffix(5)) } ?? "最近睡眠",
                value: sleepText,
                subtitle: sleepSub,
                icon: "bed.double.fill",
                tint: .indigo
            )
            kpiTile(
                title: latestWearable.map { "HRV · " + String($0.date.suffix(5)) } ?? "最近 HRV",
                value: hrvText,
                subtitle: rhrSub,
                icon: "waveform.path.ecg",
                tint: .purple
            )
            kpiTile(
                title: "最近体检异常项",
                value: store.records.first?.labResults.isEmpty == false ? "\(latestAbnormalCount) 项" : "—",
                subtitle: "累计归档 \(store.records.count) 份病历",
                icon: "exclamationmark.shield.fill",
                tint: latestAbnormalCount > 0 ? .red : .secondary
            )
            kpiTile(
                title: "在用药物与补剂",
                value: "\(store.medications.filter(\.isActive).count) 项",
                subtitle: "近期症状 \(store.symptoms.count) 条",
                icon: "cross.case.fill",
                tint: .teal
            )
        }
    }

    private func kpiTile(
        title: String,
        value: String,
        subtitle: String,
        icon: String,
        tint: Color
    ) -> some View {
        VStack(alignment: .leading, spacing: 5) {
            HStack {
                Text(title)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                Spacer()
                Image(systemName: icon)
                    .font(.caption)
                    .foregroundStyle(tint)
            }
            Text(value)
                .font(.system(size: 21, weight: .bold, design: .rounded))
                .foregroundStyle(.primary)
            Text(subtitle)
                .font(.caption2)
                .foregroundStyle(.secondary)
                .lineLimit(1)
        }
        .padding(13)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(
            RoundedRectangle(cornerRadius: 15, style: .continuous)
                .fill(Color(.secondarySystemGroupedBackground))
        )
    }
}
