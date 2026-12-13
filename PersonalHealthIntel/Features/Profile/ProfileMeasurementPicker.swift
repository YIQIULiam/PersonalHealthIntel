import SwiftUI

struct ProfileMeasurementRow: View {
    let field: ProfileMeasurement
    @Binding var profile: UserProfile
    @State private var showingPicker = false

    var body: some View {
        let value = field.text(in: profile)
        Button {
            showingPicker = true
        } label: {
            HStack {
                Text(field.rawValue).foregroundStyle(.primary)
                Spacer()
                Text(value.isEmpty ? "未填" : "\(value) \(field.unit)")
                    .foregroundStyle(value.isEmpty ? Color.secondary : ProfileStyle.accent)
                Image(systemName: "chevron.right").font(.footnote)
            }
            .frame(minHeight: 44)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .sheet(isPresented: $showingPicker) {
            ProfileMeasurementPicker(field: field, initial: value) { number in
                switch field {
                case .birthYear: profile.birthYear = Int(number)
                case .height: profile.heightCm = number
                case .weight: profile.weightKg = number
                }
            }
        }
    }
}

private struct ProfileMeasurementPicker: View {
    let field: ProfileMeasurement
    let confirm: (Double) -> Void
    @State private var input: String
    @State private var band: Int?
    @Environment(\.dismiss) private var dismiss
    @FocusState private var editing: Bool

    init(field: ProfileMeasurement, initial: String, confirm: @escaping (Double) -> Void) {
        self.field = field
        self.confirm = confirm
        _input = State(initialValue: initial)
        if let value = Double(initial), let whole = Int(exactly: value.rounded(.down)),
           field.range.contains(whole) {
            _band = State(initialValue: whole / 10 * 10)
        } else {
            _band = State(initialValue: nil)
        }
    }

    private var bands: [Int] {
        let limits = field.range
        let starts = Array(stride(from: limits.lowerBound / 10 * 10, through: limits.upperBound, by: 10))
        return field == .birthYear ? Array(starts.reversed()) : starts
    }

    private func bounds(_ start: Int) -> ClosedRange<Int> {
        max(start, field.range.lowerBound)...min(start + 9, field.range.upperBound)
    }

    private func label(_ start: Int) -> String {
        let range = bounds(start)
        if range.lowerBound == range.upperBound { return String(start) }
        return "\(range.lowerBound)–\(range.upperBound)"
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    HStack {
                        TextField("未填，可自定义", text: $input)
                            .keyboardType(field == .birthYear ? .numberPad : .decimalPad)
                            .textFieldStyle(.roundedBorder)
                            .focused($editing)
                            .accessibilityLabel(field.rawValue)
                        Text(field.unit)
                        Button("清空") {
                            input = ""
                            band = nil
                            editing = false
                        }
                    }
                    if field.parse(input) == nil {
                        Text(field == .birthYear
                             ? "请输入 \(labelForYears) 之间的年份"
                             : "可选范围 \(field.range.lowerBound)–\(field.range.upperBound) \(field.unit)")
                            .font(.footnote)
                            .foregroundStyle(.red)
                    }
                    if let band {
                        Button {
                            self.band = nil
                        } label: {
                            Label("重新选择范围", systemImage: "chevron.left")
                        }
                        ProfileChoiceGrid(options: bounds(band).map { String($0) },
                                          isSelected: { Double($0) == field.parse(input)?.rounded(.down) }) { number in
                            editing = false
                            input = number
                        }
                        if field != .birthYear, let value = field.parse(input),
                           let whole = Int(exactly: value.rounded(.down)), bounds(band).contains(whole) {
                            Text("选择小数部分（可选）").font(.subheadline)
                            ProfileChoiceGrid(options: (0...9).map { ".\($0)" },
                                              isSelected: { Double("\(whole)" + $0) == value }) { fraction in
                                editing = false
                                input = "\(whole)" + fraction
                            }
                        }
                    } else {
                        Text("选择范围，再点选具体数值").font(.subheadline)
                        ProfileChoiceGrid(options: bands.map(label)) { choice in
                            editing = false
                            band = bands.first { label($0) == choice }
                        }
                    }
                }
                .padding(16)
            }
            .scrollDismissesKeyboard(.interactively)
            .navigationTitle(field.rawValue)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("取消") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("确定") {
                        guard let value = field.parse(input) else { return }
                        confirm(value)
                        dismiss()
                    }
                    .disabled(field.parse(input) == nil)
                }
            }
        }
        .tint(ProfileStyle.accent)
    }

    private var labelForYears: String {
        "\(field.range.lowerBound)–\(field.range.upperBound)"
    }
}
