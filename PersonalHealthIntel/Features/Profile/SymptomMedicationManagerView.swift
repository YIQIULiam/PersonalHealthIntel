import SwiftUI

struct SymptomMedicationManagerView: View {
    @EnvironmentObject private var store: HealthStore
    @Environment(\.dynamicTypeSize) private var typeSize
    @State private var showingAddSymptom = false
    @State private var showingAddMedication = false

    var body: some View {
        ScrollView {
            VStack(spacing: 16) {
                // 症状区块
                VStack(alignment: .leading, spacing: 12) {
                    headerLayout {
                        Label("近期不适症状记录", systemImage: "stethoscope")
                            .font(.headline)
                            .foregroundStyle(ProfileStyle.accent)
                        if !typeSize.isAccessibilitySize { Spacer() }
                        Button {
                            showingAddSymptom = true
                        } label: {
                            Label("记症状", systemImage: "plus")
                                .font(.footnote.bold())
                        }
                        .buttonStyle(.borderedProminent)
                        .tint(ProfileStyle.mint)
                        .foregroundStyle(ProfileStyle.ink)
                    }

                    Text("主观不适将与客观化验指标及 Apple Health 睡眠/心率趋势关联分析。")
                        .font(.caption)
                        .foregroundStyle(.secondary)

                    if store.symptoms.isEmpty {
                        Text("暂无近期症状记录。如有失眠、乏力、头痛、胸闷、胃胀等可点击右上角记录。")
                            .font(.footnote)
                            .foregroundStyle(.secondary)
                            .padding(.vertical, 6)
                    } else {
                        ForEach(store.symptoms) { item in
                            rowLayout {
                                VStack(alignment: .leading, spacing: 4) {
                                    headerLayout {
                                        Text(item.symptomName)
                                            .font(.subheadline.bold())
                                        Text("程度 \(item.severity)/10")
                                            .font(.caption2.bold())
                                            .padding(.horizontal, 7)
                                            .padding(.vertical, 2)
                                            .background(
                                                Capsule().fill(severityColor(item.severity).opacity(0.15))
                                            )
                                            .foregroundStyle(severityColor(item.severity))
                                    }
                                    Text(
                                        [
                                            item.loggedDate,
                                            item.bodyPart.isEmpty ? nil : "部位:\(item.bodyPart)",
                                            item.duration.isEmpty ? nil : "持续:\(item.duration)"
                                        ]
                                        .compactMap { $0 }
                                        .joined(separator: " · ")
                                    )
                                    .font(.caption)
                                    .foregroundStyle(.secondary)

                                    if !item.notes.isEmpty {
                                        Text("备注：\(item.notes)")
                                            .font(.footnote)
                                    }
                                }
                                if !typeSize.isAccessibilitySize { Spacer() }
                                Button(role: .destructive) {
                                    Task { await store.removeSymptom(id: item.id) }
                                } label: {
                                    Image(systemName: "trash")
                                        .frame(minWidth: 44, minHeight: 44)
                                }
                                .accessibilityLabel("删除症状记录，\(item.symptomName)")
                            }
                            .padding(12)
                            .background(
                                RoundedRectangle(cornerRadius: 12, style: .continuous)
                                    .fill(Color(.tertiarySystemGroupedBackground))
                            )
                        }
                    }
                }
                .profileCard()

                // 用药与补剂区块
                VStack(alignment: .leading, spacing: 12) {
                    headerLayout {
                        Label("正在服用的药物与补剂", systemImage: "pills.fill")
                            .font(.headline)
                            .foregroundStyle(ProfileStyle.accent)
                        if !typeSize.isAccessibilitySize { Spacer() }
                        Button {
                            showingAddMedication = true
                        } label: {
                            Label("加用药/补剂", systemImage: "plus")
                                .font(.footnote.bold())
                        }
                        .buttonStyle(.bordered)
                    }

                    if store.medications.isEmpty {
                        Text("暂无在用处方药、OTC 药品或营养补剂记录。")
                            .font(.footnote)
                            .foregroundStyle(.secondary)
                            .padding(.vertical, 6)
                    } else {
                        ForEach(store.medications) { med in
                            rowLayout {
                                VStack(alignment: .leading, spacing: 4) {
                                    headerLayout {
                                        Text(med.name)
                                            .font(.subheadline.bold())
                                        Text(med.category.label)
                                            .font(.caption2)
                                            .padding(.horizontal, 6)
                                            .padding(.vertical, 2)
                                            .background(Capsule().fill(ProfileStyle.accent.opacity(0.14)))
                                            .foregroundStyle(ProfileStyle.accent)
                                    }
                                    Text(
                                        [
                                            med.dosage.isEmpty ? nil : med.dosage,
                                            med.frequency.isEmpty ? nil : med.frequency,
                                            med.startDate.isEmpty ? nil : "\(med.startDate)起"
                                        ]
                                        .compactMap { $0 }
                                        .joined(separator: " · ")
                                    )
                                    .font(.caption)
                                    .foregroundStyle(.secondary)

                                    if !med.purpose.isEmpty {
                                        Text("目的：\(med.purpose)")
                                            .font(.footnote)
                                    }
                                }
                                if !typeSize.isAccessibilitySize { Spacer() }
                                Toggle(
                                    "正在服用\(med.name)",
                                    isOn: Binding(
                                        get: { med.isActive },
                                        set: { _ in Task { await store.toggleMedicationActive(med) } }
                                    )
                                )
                                .labelsHidden()

                                Button(role: .destructive) {
                                    Task { await store.removeMedication(id: med.id) }
                                } label: {
                                    Image(systemName: "trash")
                                        .frame(minWidth: 44, minHeight: 44)
                                }
                                .accessibilityLabel("删除用药记录，\(med.name)")
                            }
                            .padding(12)
                            .background(
                                RoundedRectangle(cornerRadius: 12, style: .continuous)
                                    .fill(Color(.tertiarySystemGroupedBackground))
                            )
                        }
                    }
                }
                .profileCard()
            }
            .padding(16)
        }
        .sheet(isPresented: $showingAddSymptom) {
            AddSymptomSheet()
        }
        .sheet(isPresented: $showingAddMedication) {
            AddMedicationSheet()
        }
    }

    private var headerLayout: AnyLayout {
        typeSize.isAccessibilitySize
            ? AnyLayout(VStackLayout(alignment: .leading, spacing: 8))
            : AnyLayout(HStackLayout(spacing: 8))
    }

    private var rowLayout: AnyLayout {
        typeSize.isAccessibilitySize
            ? AnyLayout(VStackLayout(alignment: .leading, spacing: 8))
            : AnyLayout(HStackLayout(alignment: .top, spacing: 4))
    }

    private func severityColor(_ val: Int) -> Color {
        switch val {
        case 7...10: return .red
        case 4...6: return .orange
        default: return .green
        }
    }
}
