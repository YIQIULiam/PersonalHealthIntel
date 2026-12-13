import SwiftUI
import UIKit
import Charts

// MARK: - 1. 穿戴设备多维健康趋势图 (Apple Swift Charts)

enum WearableChartTab: String, CaseIterable {
    case heartAndHrv = "心率 & HRV"
    case sleep = "睡眠结构"
    case activityAndSpo2 = "步数 & 血氧"
}

struct WearableTrendChartsCard: View {
    let allMetricsDesc: [WearableMetric]
    let onOpenWearables: () -> Void

    @State private var windowDays: Int = 30
    @State private var activeTab: WearableChartTab = .heartAndHrv
    @State private var selectedDayLabel: String? = nil

    private var chronologicalSlice: [WearableMetric] {
        Array(HealthDay.recent(allMetricsDesc, days: windowDays).reversed())
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                VStack(alignment: .leading, spacing: 2) {
                    Text("穿戴设备生理趋势")
                        .font(.headline)
                    Text("手指在图表横向滑动可检视单日精准数值")
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                }
                Spacer()
                Picker("天数", selection: $windowDays) {
                    Text("14天").tag(14)
                    Text("30天").tag(30)
                    Text("90天").tag(90)
                }
                .pickerStyle(.segmented)
                .frame(width: 155)
            }

            if chronologicalSlice.isEmpty {
                VStack(spacing: 10) {
                    Image(systemName: "applewatch.radiowaves.left.and.right")
                        .font(.largeTitle)
                        .foregroundStyle(.teal)
                    Text("尚无穿戴时间序列数据")
                        .font(.subheadline.bold())
                    Text("导入手环文件或选择一天补录，图表会随记录更新。")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .multilineTextAlignment(.center)
                    Button {
                        onOpenWearables()
                    } label: {
                        Label("前往穿戴", systemImage: "applewatch")
                            .font(.caption.bold())
                    }
                    .buttonStyle(.borderedProminent)
                    .tint(.teal)
                }
                .padding(.vertical, 16)
                .frame(maxWidth: .infinity)
            } else {
                Picker("维度", selection: $activeTab) {
                    ForEach(WearableChartTab.allCases, id: \.self) {
                        Text($0.rawValue).tag($0)
                    }
                }
                .pickerStyle(.segmented)

                if let sel = selectedDayLabel,
                   let hit = chronologicalSlice.first(where: { shortDate($0.date) == sel }) {
                    selectedDayCallout(hit)
                }

                switch activeTab {
                case .heartAndHrv:
                    heartAndHrvChart
                case .sleep:
                    sleepStageChart
                case .activityAndSpo2:
                    activityAndSpo2Chart
                }
            }
        }
        .padding(16)
        .background(
            RoundedRectangle(cornerRadius: 18, style: .continuous)
                .fill(Color(.secondarySystemGroupedBackground))
        )
    }

    private func selectedDayCallout(_ m: WearableMetric) -> some View {
        HStack(spacing: 10) {
            Text(m.date)
                .font(.caption.bold())
                .foregroundStyle(.teal)
            if let rhr = m.restingHeartRate {
                Text("静息 \(Int(rhr))bpm")
                    .font(.caption2)
            }
            if let hrv = m.hrvMs {
                Text("HRV \(String(format: "%.1f", hrv))ms")
                    .font(.caption2)
            }
            if let slp = m.sleepTotalMins {
                Text("睡眠 \(String(format: "%.1fh", Double(slp) / 60.0))")
                    .font(.caption2)
            }
            if let stp = m.steps {
                Text("\(stp)步")
                    .font(.caption2)
            }
            Spacer()
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 6)
        .background(
            RoundedRectangle(cornerRadius: 8, style: .continuous)
                .fill(Color.teal.opacity(0.10))
        )
    }

    private struct DailyNumericPoint: Identifiable {
        var id: String { label }
        let label: String
        let value: Double
    }

    // 1A. 静息心率 & HRV 双联趋势图
    private var heartAndHrvChart: some View {
        let rhrPoints: [DailyNumericPoint] = chronologicalSlice.compactMap { m in
            guard let v = m.restingHeartRate else { return nil }
            return DailyNumericPoint(label: shortDate(m.date), value: v)
        }
        let hrvPoints: [DailyNumericPoint] = chronologicalSlice.compactMap { m in
            guard let v = m.hrvMs else { return nil }
            return DailyNumericPoint(label: shortDate(m.date), value: v)
        }

        return VStack(alignment: .leading, spacing: 12) {
            Text("静息心率 (bpm)")
                .font(.caption.bold())
                .foregroundStyle(.pink)

            Chart(rhrPoints) { pt in
                AreaMark(
                    x: .value("日期", pt.label),
                    y: .value("静息心率", pt.value)
                )
                .foregroundStyle(
                    LinearGradient(
                        colors: [Color.pink.opacity(0.26), Color.pink.opacity(0.02)],
                        startPoint: .top,
                        endPoint: .bottom
                    )
                )
                LineMark(
                    x: .value("日期", pt.label),
                    y: .value("静息心率", pt.value)
                )
                .interpolationMethod(.catmullRom)
                .foregroundStyle(.pink)
                .lineStyle(StrokeStyle(lineWidth: 2.2))

                PointMark(
                    x: .value("日期", pt.label),
                    y: .value("静息心率", pt.value)
                )
                .symbolSize(22)
                .foregroundStyle(.pink)
            }
            .chartYScale(domain: .automatic(includesZero: false))
            .chartXSelection(value: $selectedDayLabel)
            .chartXAxis {
                AxisMarks(values: .automatic(desiredCount: 5))
            }
            .frame(height: 135)

            Text("心率变异性 HRV (SDNN ms · 越高通常反映恢复越好)")
                .font(.caption.bold())
                .foregroundStyle(.purple)

            Chart(hrvPoints) { pt in
                AreaMark(
                    x: .value("日期", pt.label),
                    y: .value("HRV", pt.value)
                )
                .foregroundStyle(
                    LinearGradient(
                        colors: [Color.purple.opacity(0.25), Color.purple.opacity(0.02)],
                        startPoint: .top,
                        endPoint: .bottom
                    )
                )
                LineMark(
                    x: .value("日期", pt.label),
                    y: .value("HRV", pt.value)
                )
                .interpolationMethod(.catmullRom)
                .foregroundStyle(.purple)
                .lineStyle(StrokeStyle(lineWidth: 2.2))

                PointMark(
                    x: .value("日期", pt.label),
                    y: .value("HRV", pt.value)
                )
                .symbolSize(22)
                .foregroundStyle(.purple)
            }
            .chartYScale(domain: .automatic(includesZero: false))
            .chartXSelection(value: $selectedDayLabel)
            .chartXAxis {
                AxisMarks(values: .automatic(desiredCount: 5))
            }
            .frame(height: 135)
        }
    }

    // 1B. 睡眠总时长与深睡/REM/浅睡堆叠图
    private struct SleepBarSegment: Identifiable {
        let id: String
        let dayLabel: String
        let stage: String
        let hours: Double
    }

    private var sleepStageChart: some View {
        var segments: [SleepBarSegment] = []
        for m in chronologicalSlice {
            guard let total = m.sleepTotalMins, total > 0 else { continue }
            let dLabel = shortDate(m.date)
            let deep = Double(m.deepSleepMins ?? 0) / 60.0
            let rem = Double(m.remSleepMins ?? 0) / 60.0
            let light = max(0, Double(total) / 60.0 - deep - rem)
            segments.append(SleepBarSegment(id: "\(dLabel)-deep", dayLabel: dLabel, stage: "深睡", hours: deep))
            segments.append(SleepBarSegment(id: "\(dLabel)-rem", dayLabel: dLabel, stage: "REM", hours: rem))
            segments.append(SleepBarSegment(id: "\(dLabel)-light", dayLabel: dLabel, stage: "浅睡", hours: light))
        }

        return VStack(alignment: .leading, spacing: 8) {
            Text("每日睡眠阶段结构（小时 · 虚线为 7.0h 推荐睡眠线）")
                .font(.caption.bold())
                .foregroundStyle(.indigo)

            Chart {
                ForEach(segments) { seg in
                    BarMark(
                        x: .value("日期", seg.dayLabel),
                        y: .value("小时", seg.hours)
                    )
                    .foregroundStyle(by: .value("阶段", seg.stage))
                }
                RuleMark(y: .value("推荐时长", 7.0))
                    .foregroundStyle(.teal)
                    .lineStyle(StrokeStyle(lineWidth: 1.2, dash: [5, 4]))
            }
            .chartForegroundStyleScale([
                "深睡": Color.indigo,
                "REM": Color.cyan,
                "浅睡": Color.teal.opacity(0.38)
            ])
            .chartXSelection(value: $selectedDayLabel)
            .chartXAxis {
                AxisMarks(values: .automatic(desiredCount: 5))
            }
            .frame(height: 220)
        }
    }

    // 1C. 步数与血氧趋势图
    private var activityAndSpo2Chart: some View {
        let stepPoints: [DailyNumericPoint] = chronologicalSlice.compactMap { m in
            guard let s = m.steps else { return nil }
            return DailyNumericPoint(label: shortDate(m.date), value: Double(s))
        }
        let spo2Points: [DailyNumericPoint] = chronologicalSlice.compactMap { m in
            guard let ox = m.spo2Avg else { return nil }
            return DailyNumericPoint(label: shortDate(m.date), value: ox)
        }

        return VStack(alignment: .leading, spacing: 12) {
            Text("每日步数（虚线为 8,000 步活力基准）")
                .font(.caption.bold())
                .foregroundStyle(.teal)

            Chart {
                ForEach(stepPoints) { pt in
                    BarMark(
                        x: .value("日期", pt.label),
                        y: .value("步数", pt.value)
                    )
                    .foregroundStyle(Color.teal.gradient)
                }
                RuleMark(y: .value("目标", 8000))
                    .foregroundStyle(.orange)
                    .lineStyle(StrokeStyle(lineWidth: 1.2, dash: [4, 4]))
            }
            .chartXSelection(value: $selectedDayLabel)
            .chartXAxis {
                AxisMarks(values: .automatic(desiredCount: 5))
            }
            .frame(height: 145)

            if !spo2Points.isEmpty {
                Text("日均血氧饱和度 SpO2 (%)")
                    .font(.caption.bold())
                    .foregroundStyle(.blue)

                Chart {
                    RuleMark(y: .value("关注线", 95.0))
                        .foregroundStyle(.red.opacity(0.65))
                        .lineStyle(StrokeStyle(lineWidth: 1, dash: [4, 4]))

                    ForEach(spo2Points) { pt in
                        LineMark(
                            x: .value("日期", pt.label),
                            y: .value("SpO2", pt.value)
                        )
                        .foregroundStyle(.blue)
                        .lineStyle(StrokeStyle(lineWidth: 2))

                        PointMark(
                            x: .value("日期", pt.label),
                            y: .value("SpO2", pt.value)
                        )
                        .foregroundStyle(pt.value < 95.0 ? .red : .blue)
                    }
                }
                .chartYScale(domain: 90...100)
                .chartXAxis {
                    AxisMarks(values: .automatic(desiredCount: 5))
                }
                .frame(height: 120)
            }
        }
    }

    private func shortDate(_ iso: String) -> String {
        guard iso.count >= 10 else { return iso }
        return String(iso.dropFirst(5).prefix(5)) // MM-DD
    }
}

// MARK: - 2. 跨期体检异常医疗指标追踪折线图（带正常参考范围阴影带）

struct AbnormalLabTrendChartCard: View {
    let recordsWithLabs: [MedicalRecordWithLabs]

    @State private var selectedIndicator: String = ""

    private struct IndicatorSeries {
        let name: String
        let unit: String
        let hasAbnormal: Bool
        let points: [LabResult]
        let refLow: Double?
        let refHigh: Double?
    }

    private var allSeries: [IndicatorSeries] {
        let flatLabs = recordsWithLabs
            .filter { $0.record.status == "CONFIRMED" }
            .flatMap(\.labResults)
            .filter { $0.valueNumeric != nil }

        let grouped = Dictionary(grouping: flatLabs, by: { $0.seriesKey })
        let mapped: [IndicatorSeries] = grouped.compactMap { name, list in
            let sorted = list.sorted { $0.testDate < $1.testDate }
            guard !sorted.isEmpty else { return nil }
            let latest = sorted.last!
            return IndicatorSeries(
                name: name,
                unit: latest.unit,
                hasAbnormal: sorted.contains { $0.abnormalFlag.isAbnormal },
                points: sorted,
                refLow: latest.refLow,
                refHigh: latest.refHigh
            )
        }

        // 优先排列有异常记录且有跨期多次检测的指标
        return mapped.sorted { a, b in
            if a.hasAbnormal != b.hasAbnormal { return a.hasAbnormal && !b.hasAbnormal }
            if a.points.count != b.points.count { return a.points.count > b.points.count }
            return a.name < b.name
        }
    }

    var body: some View {
        let seriesList = allSeries
        let activeSeries = seriesList.first { $0.name == selectedIndicator } ?? seriesList.first

        VStack(alignment: .leading, spacing: 12) {
            VStack(alignment: .leading, spacing: 2) {
                Text("异常与重点检验指标跨期追踪")
                    .font(.headline)
                Text("按名称和单位分组，绿色区域取自最近一次检验的参考范围")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }

            if let current = activeSeries {
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 8) {
                        ForEach(seriesList, id: \.name) { s in
                            let isSelected = s.name == current.name
                            Button {
                                selectedIndicator = s.name
                            } label: {
                                HStack(spacing: 4) {
                                    if s.hasAbnormal {
                                        Circle()
                                            .fill(isSelected ? Color.white : Color.red)
                                            .frame(width: 6, height: 6)
                                    }
                                    Text("\(s.name) (\(s.points.count))")
                                        .font(.caption.weight(.semibold))
                                }
                                .padding(.horizontal, 11)
                                .padding(.vertical, 6)
                                .background(
                                    Capsule().fill(isSelected ? Color.teal : Color(.tertiarySystemGroupedBackground))
                                )
                                .foregroundStyle(isSelected ? .white : .primary)
                            }
                            .buttonStyle(.plain)
                        }
                    }
                }

                HStack {
                    Text("\(current.name) 变化曲线")
                        .font(.subheadline.bold())
                    if !current.unit.isEmpty {
                        Text("单位: \(current.unit)")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                    Spacer()
                    if let l = current.refLow, let h = current.refHigh {
                        Text("正常参考: \(formatVal(l)) ~ \(formatVal(h))")
                            .font(.caption2.bold())
                            .foregroundStyle(.green)
                    }
                }

                Chart {
                    // 正常参考范围阴影区间与上下阈值虚线
                    if let low = current.refLow, let high = current.refHigh, current.points.count >= 2 {
                        ForEach(Array(current.points.enumerated()), id: \.offset) { idx, pt in
                            AreaMark(
                                x: .value("检查日期", "\(pt.testDate)#\(idx + 1)"),
                                yStart: .value("下限", low),
                                yEnd: .value("上限", high)
                            )
                            .foregroundStyle(Color.green.opacity(0.13))
                        }
                    }
                    if let high = current.refHigh {
                        RuleMark(y: .value("参考上限", high))
                            .foregroundStyle(.orange.opacity(0.75))
                            .lineStyle(StrokeStyle(lineWidth: 1.2, dash: [5, 4]))
                    }
                    if let low = current.refLow, low > 0 {
                        RuleMark(y: .value("参考下限", low))
                            .foregroundStyle(.blue.opacity(0.65))
                            .lineStyle(StrokeStyle(lineWidth: 1.2, dash: [5, 4]))
                    }

                    ForEach(Array(current.points.enumerated()), id: \.offset) { idx, pt in
                        let xKey = "\(pt.testDate)#\(idx + 1)"
                        let yVal = pt.valueNumeric ?? 0

                        LineMark(
                            x: .value("检查日期", xKey),
                            y: .value("检测值", yVal)
                        )
                        .foregroundStyle(.teal)
                        .lineStyle(StrokeStyle(lineWidth: 2.4))

                        PointMark(
                            x: .value("检查日期", xKey),
                            y: .value("检测值", yVal)
                        )
                        .symbolSize(pt.abnormalFlag.isAbnormal ? 70 : 45)
                        .foregroundStyle(pt.abnormalFlag.isAbnormal ? Color.red : Color.teal)
                        .annotation(position: .top) {
                            Text(formatVal(yVal))
                                .font(.caption2.bold())
                                .foregroundStyle(pt.abnormalFlag.isAbnormal ? .red : .secondary)
                        }
                    }
                }
                .chartYScale(domain: .automatic(includesZero: false))
                .chartXAxis {
                    AxisMarks { val in
                        AxisGridLine()
                        AxisValueLabel {
                            if let raw = val.as(String.self) {
                                Text(raw.components(separatedBy: "#").first ?? raw)
                                    .font(.caption2)
                            }
                        }
                    }
                }
                .frame(height: 210)
            } else {
                Text("暂无定量化验指标。在“病历”页拍照或导入体检单并核对入库后，将在此自动生成异常指标跨期折线图。")
                    .font(.footnote)
                    .foregroundStyle(.secondary)
                    .padding(.vertical, 8)
            }
        }
        .padding(16)
        .background(
            RoundedRectangle(cornerRadius: 18, style: .continuous)
                .fill(Color(.secondarySystemGroupedBackground))
        )
    }

    private func formatVal(_ v: Double) -> String {
        if v.truncatingRemainder(dividingBy: 1) == 0 {
            return String(format: "%.0f", v)
        }
        return String(format: "%.2f", v)
    }
}

// MARK: - 3. 健康时间轴（融合历次就诊、异常指标变化增减幅度与日常症状）

struct HealthTimelineSection: View {
    let records: [MedicalRecordWithLabs]
    let symptoms: [SymptomLog]

    private enum TimelineEvent: Identifiable {
        case medical(MedicalRecordWithLabs, [String: Double]) // 附带前一次同名指标数值以便计算增减斜率
        case symptom(SymptomLog)

        var id: String {
            switch self {
            case .medical(let r, _): return "rec-\(r.record.id)"
            case .symptom(let s): return "sym-\(s.id)"
            }
        }

        var sortDate: String {
            switch self {
            case .medical(let r, _): return r.record.visitDate
            case .symptom(let s): return s.loggedDate
            }
        }
    }

    private var timelineEvents: [TimelineEvent] {
        // 先按时间正序计算每次体检相较上一次同名指标的变化值
        let ascRecords = records.sorted { $0.record.visitDate < $1.record.visitDate }
        var lastSeenValue: [String: Double] = [:]
        var recordEvents: [TimelineEvent] = []

        for item in ascRecords {
            let snapshotBefore = lastSeenValue
            recordEvents.append(.medical(item, snapshotBefore))
            for lab in item.labResults {
                if let num = lab.valueNumeric {
                    lastSeenValue[lab.seriesKey] = num
                }
            }
        }

        let symptomEvents = symptoms.map { TimelineEvent.symptom($0) }
        return (recordEvents + symptomEvents)
            .sorted { $0.sortDate > $1.sortDate }
    }

    var body: some View {
        let events = timelineEvents

        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Label("个人健康时间轴", systemImage: "clock.arrow.circlepath")
                    .font(.headline)
                Spacer()
                Text("共 \(events.count) 个节点")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }

            if events.isEmpty {
                Text("尚无就诊或症状时间轴事件。录入病历单据或日常不适症状后将按时间倒序串联展示。")
                    .font(.footnote)
                    .foregroundStyle(.secondary)
                    .padding(.vertical, 8)
            } else {
                VStack(spacing: 0) {
                    ForEach(Array(events.prefix(15).enumerated()), id: \.element.id) { idx, event in
                        HStack(alignment: .top, spacing: 12) {
                            // 左侧时间轴轨道线
                            VStack(spacing: 0) {
                                Circle()
                                    .fill(dotColor(for: event))
                                    .frame(width: 11, height: 11)
                                    .padding(.top, 5)
                                if idx < min(events.count, 15) - 1 {
                                    Rectangle()
                                        .fill(Color.secondary.opacity(0.25))
                                        .frame(width: 2)
                                        .frame(maxHeight: .infinity)
                                }
                            }

                            // 右侧事件内容卡
                            VStack(alignment: .leading, spacing: 6) {
                                switch event {
                                case .medical(let item, let prevValues):
                                    NavigationLink {
                                        RecordDetailView(recordId: item.record.id)
                                    } label: {
                                        medicalTimelineCard(item: item, prevValues: prevValues)
                                    }
                                    .buttonStyle(.plain)

                                case .symptom(let sym):
                                    symptomTimelineCard(sym)
                                }
                            }
                            .padding(.bottom, 14)
                        }
                    }
                }
            }
        }
        .padding(16)
        .background(
            RoundedRectangle(cornerRadius: 18, style: .continuous)
                .fill(Color(.secondarySystemGroupedBackground))
        )
    }

    private func dotColor(for event: TimelineEvent) -> Color {
        switch event {
        case .medical(let r, _):
            return r.abnormalCount > 0 ? .red : .teal
        case .symptom(let s):
            return s.severity >= 7 ? .red : .orange
        }
    }

    private func medicalTimelineCard(item: MedicalRecordWithLabs, prevValues: [String: Double]) -> some View {
        let abnormals = item.labResults.filter { $0.abnormalFlag.isAbnormal }

        return VStack(alignment: .leading, spacing: 6) {
            HStack {
                Text(item.record.visitDate)
                    .font(.caption.bold())
                    .foregroundStyle(.secondary)
                Text(item.record.recordType.label)
                    .font(.caption2.bold())
                    .padding(.horizontal, 7)
                    .padding(.vertical, 2)
                    .background(Capsule().fill(Color.teal.opacity(0.14)))
                    .foregroundStyle(.teal)
                Spacer()
                Image(systemName: "chevron.right")
                    .font(.caption2)
                    .foregroundStyle(.tertiary)
            }

            Text(
                [item.record.hospitalName, item.record.department]
                    .filter { !$0.isEmpty }
                    .joined(separator: " · ")
                    .ifEmpty("医疗记录 #\(item.record.id)")
            )
            .font(.subheadline.bold())
            .foregroundStyle(.primary)

            if !item.record.diagnosis.isEmpty {
                Text(item.record.diagnosis)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .lineLimit(2)
            }

            if !abnormals.isEmpty {
                FlowLayout(spacing: 6) {
                    ForEach(abnormals.prefix(4)) { lab in
                        let deltaText = formatDelta(lab: lab, prevValues: prevValues)
                        Text("\(lab.normalizedName) \(lab.valueText)\(deltaText)")
                            .font(.caption2.bold())
                            .padding(.horizontal, 8)
                            .padding(.vertical, 3)
                            .background(Capsule().fill(Color.red.opacity(0.12)))
                            .foregroundStyle(.red)
                    }
                }
            }
        }
        .padding(12)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(
            RoundedRectangle(cornerRadius: 12, style: .continuous)
                .fill(Color(.tertiarySystemGroupedBackground))
        )
    }

    private func symptomTimelineCard(_ sym: SymptomLog) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack {
                Text(sym.loggedDate)
                    .font(.caption.bold())
                    .foregroundStyle(.secondary)
                Text("日常症状 · 程度 \(sym.severity)/10")
                    .font(.caption2.bold())
                    .padding(.horizontal, 7)
                    .padding(.vertical, 2)
                    .background(Capsule().fill(Color.orange.opacity(0.15)))
                    .foregroundStyle(.orange)
            }
            Text(sym.symptomName)
                .font(.subheadline.weight(.semibold))
            if !sym.notes.isEmpty {
                Text(sym.notes)
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
        }
        .padding(12)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(
            RoundedRectangle(cornerRadius: 12, style: .continuous)
                .fill(Color(.tertiarySystemGroupedBackground))
        )
    }

    private func formatDelta(lab: LabResult, prevValues: [String: Double]) -> String {
        guard let cur = lab.valueNumeric,
              let prev = prevValues[lab.seriesKey] else {
            return " \(lab.abnormalFlag.label)"
        }
        let diff = cur - prev
        if abs(diff) < 0.01 { return "" }
        let sign = diff > 0 ? "+" : ""
        let formatted = abs(diff) >= 10 ? String(format: "%.0f", diff) : String(format: "%.2f", diff)
        return " (较前次\(sign)\(formatted))"
    }
}

private extension String {
    func ifEmpty(_ fallback: String) -> String {
        isEmpty ? fallback : self
    }
}
