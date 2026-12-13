import SwiftUI

struct ManualWearableEntrySheet: View {
    @EnvironmentObject private var store: HealthStore
    @Environment(\.dismiss) private var dismiss
    @State private var date = HealthDay.key()
    @State private var values: [Field: String] = [:]
    @State private var saving = false

    private enum Field: String, CaseIterable {
        case heart = "静息心率 (bpm)"
        case hrv = "心率变异性 (ms)"
        case oxygen = "平均血氧 (%)"
        case sleep = "总睡眠 (分钟)"
        case deep = "深睡 (分钟)"
        case steps = "步数"

        var options: [Int] {
            switch self {
            case .heart: return [50, 55, 60, 65, 70, 75, 80, 85, 90]
            case .hrv: return [20, 30, 40, 50, 60, 70]
            case .oxygen: return [95, 96, 97, 98, 99, 100]
            case .sleep: return [360, 390, 420, 450, 480, 510, 540]
            case .deep: return [30, 45, 60, 75, 90, 105, 120]
            case .steps: return [2000, 4000, 6000, 8000, 10000, 12000]
            }
        }

        func valid(_ text: String) -> Bool {
            guard let value = Double(text), value.isFinite else { return false }
            switch self {
            case .heart: return value > 0 && value <= 300
            case .hrv: return (0...1000).contains(value)
            case .oxygen: return (0...100).contains(value)
            case .sleep, .deep: return Int(text) != nil && (0...1440).contains(value)
            case .steps: return Int(text) != nil && (0...200000).contains(value)
            }
        }
    }

    private var metric: WearableMetric? {
        let entered = values.filter { !$0.value.isEmpty }
        guard !entered.isEmpty, entered.allSatisfy({ $0.key.valid($0.value) }) else { return nil }
        let existing = store.wearableMetrics.first { $0.date == date }
        let total = Int(entered[.sleep] ?? "")
        let deep = Int(entered[.deep] ?? "")
        guard (deep ?? existing?.deepSleepMins ?? 0) <= (total ?? existing?.sleepTotalMins ?? 1440)
        else { return nil }
        return WearableMetric(
            date: date, source: "MANUAL",
            restingHeartRate: Double(entered[.heart] ?? ""),
            hrvMs: Double(entered[.hrv] ?? ""),
            sleepTotalMins: total, deepSleepMins: deep,
            spo2Avg: Double(entered[.oxygen] ?? ""), steps: Int(entered[.steps] ?? "")
        )
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    HealthDayPicker(title: "记录日期", key: $date)
                    Text("点选实际测量值或输入准确数字。留空会保留当天的已有数据。")
                        .font(.footnote).foregroundStyle(.secondary)
                    ForEach(Field.allCases, id: \.self) { field in
                        let text = Binding<String>(
                            get: { values[field] ?? "" },
                            set: { values[field] = $0 }
                        )
                        VStack(alignment: .leading, spacing: 8) {
                            HStack {
                                Text(field.rawValue).font(.subheadline.bold())
                                Spacer()
                                TextField("未填", text: text)
                                    .keyboardType(.decimalPad)
                                    .multilineTextAlignment(.trailing)
                                    .textFieldStyle(.roundedBorder)
                                    .frame(maxWidth: 115)
                            }
                            ProfileChoiceGrid(options: field.options.map { String($0) },
                                              isSelected: { text.wrappedValue == $0 }) { option in
                                text.wrappedValue = text.wrappedValue == option ? "" : option
                            }
                            if !text.wrappedValue.isEmpty && !field.valid(text.wrappedValue) {
                                Text("请核对数值与单位").font(.caption).foregroundStyle(.red)
                            }
                        }
                        .profileCard()
                    }
                    if metric == nil && values.values.contains(where: { !$0.isEmpty }) {
                        Text("请核对数值和深睡时长，深睡不能超过总睡眠。")
                            .font(.footnote).foregroundStyle(.red)
                    }
                }
                .padding()
            }
            .background(Color(.systemGroupedBackground))
            .scrollDismissesKeyboard(.interactively)
            .navigationTitle("补录身体数据")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("取消") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("保存") {
                        guard let metric else { return }
                        saving = true
                        Task {
                            if await store.saveManualWearableMetric(metric) { dismiss() }
                            saving = false
                        }
                    }
                    .disabled(metric == nil || saving)
                }
            }
        }
    }
}
