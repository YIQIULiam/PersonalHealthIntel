import SwiftUI

struct AddSymptomSheet: View {
    @EnvironmentObject private var store: HealthStore
    @Environment(\.dismiss) private var dismiss

    @State private var dateString = HealthDay.key()
    @State private var name = ""
    @State private var bodyPart = ""
    @State private var severity: Int?
    @State private var duration = ""
    @State private var notes = ""
    @State private var saving = false

    private var cleanedName: String { name.trimmingCharacters(in: .whitespacesAndNewlines) }

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    ProfileChoiceField(title: "症状名称（必填）", value: $name, options: ProfileOptions.symptoms)
                    HealthDayPicker(title: "发生日期", key: $dateString)
                }
                Section("详情与程度") {
                    ProfileChoiceField(title: "部位", value: $bodyPart,
                                       options: ProfileOptions.bodyParts, allowsMultiple: true)
                    ProfileChoiceField(title: "持续时间", value: $duration, options: ProfileOptions.durations)
                    severityField
                    TextField("诱因或伴随情况（选填）", text: $notes, axis: .vertical)
                }
            }
            .navigationTitle("记录不适症状")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("取消") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("保存", action: save)
                        .disabled(cleanedName.isEmpty || severity == nil || saving)
                }
            }
        }
        .tint(ProfileStyle.accent)
    }

    private var severityField: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("主观严重程度（必选）").font(.subheadline.bold())
            if let level = severity {
                Text("\(level) / 10")
                Slider(value: Binding(get: { Double(level) }, set: { severity = Int($0) }),
                       in: 1...10, step: 1)
                    .accessibilityLabel("主观严重程度")
            } else {
                ProfileChoiceGrid(options: (1...10).map { String($0) }) { severity = Int($0) }
            }
        }
    }

    private func save() {
        guard let severity, !cleanedName.isEmpty, !saving else { return }
        let item = SymptomLog(loggedDate: dateString, symptomName: cleanedName, bodyPart: bodyPart,
                              severity: severity, duration: duration, notes: notes)
        saving = true
        Task {
            if await store.addSymptom(item) { dismiss() }
            saving = false
        }
    }
}

struct AddMedicationSheet: View {
    @EnvironmentObject private var store: HealthStore
    @Environment(\.dismiss) private var dismiss

    @State private var name = ""
    @State private var category: MedicationCategory = .supplement
    @State private var dosage = ""
    @State private var frequency = ""
    @State private var startDate = HealthDay.key()
    @State private var purpose = ""
    @State private var saving = false

    private var cleanedName: String { name.trimmingCharacters(in: .whitespacesAndNewlines) }

    var body: some View {
        NavigationStack {
            Form {
                Section("分类与名称") {
                    Picker("类型", selection: $category) {
                        ForEach(MedicationCategory.allCases, id: \.self) {
                            Text($0.label).tag($0)
                        }
                    }
                    .pickerStyle(.menu)
                    TextField("药品或补剂名称（必填）", text: $name)
                    if category == .supplement {
                        DisclosureGroup("点选补剂名称") {
                            ProfileChoiceGrid(options: ProfileOptions.supplements,
                                              isSelected: { $0 == name }) { name = $0 }
                        }
                    }
                }
                Section("剂量与周期") {
                    TextField("实际单次剂量（选填）", text: $dosage)
                    ProfileChoiceField(title: "服用频次", value: $frequency, options: ProfileOptions.frequencies)
                    HealthDayPicker(title: "开始日期", key: $startDate)
                    TextField("服用目的或医嘱备注", text: $purpose, axis: .vertical)
                }
            }
            .navigationTitle("新增用药/补剂")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("取消") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("保存", action: save)
                        .disabled(cleanedName.isEmpty || saving)
                }
            }
        }
        .tint(ProfileStyle.accent)
    }

    private func save() {
        guard !cleanedName.isEmpty, !saving else { return }
        let item = MedicationRecord(name: cleanedName, category: category, dosage: dosage,
                                    frequency: frequency, startDate: startDate, isActive: true, purpose: purpose)
        saving = true
        Task {
            if await store.saveMedication(item) { dismiss() }
            saving = false
        }
    }
}
