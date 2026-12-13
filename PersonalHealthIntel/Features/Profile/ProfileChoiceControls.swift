import SwiftUI
import UIKit

enum ProfileStyle {
    static let ink = Color(red: 0.045, green: 0.12, blue: 0.22)
    static let mint = Color(red: 0.48, green: 0.94, blue: 0.79)
    static let accent = Color(uiColor: UIColor { traits in
        traits.userInterfaceStyle == .dark
            ? UIColor(red: 0.48, green: 0.94, blue: 0.79, alpha: 1)
            : UIColor(red: 0.01, green: 0.40, blue: 0.33, alpha: 1)
    })
}

extension View {
    func profileCard() -> some View {
        padding(16)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(Color(.secondarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 16))
    }
}

struct ProfileChoiceGrid: View {
    let options: [String]
    let isSelected: (String) -> Bool
    let select: (String) -> Void

    @ScaledMetric(relativeTo: .subheadline) private var minimumWidth: CGFloat = 88
    @Environment(\.dynamicTypeSize) private var typeSize

    init(options: [String], isSelected: @escaping (String) -> Bool = { _ in false },
         select: @escaping (String) -> Void) {
        self.options = options
        self.isSelected = isSelected
        self.select = select
    }

    var body: some View {
        let column: GridItem = typeSize.isAccessibilitySize
            ? GridItem(.flexible())
            : GridItem(.adaptive(minimum: minimumWidth), spacing: 8)
        LazyVGrid(columns: [column], spacing: 8) {
            ForEach(options, id: \.self) { option in
                let selected = isSelected(option)
                Button {
                    select(option)
                } label: {
                    HStack(spacing: 4) {
                        if selected {
                            Image(systemName: "checkmark")
                                .font(.caption.bold())
                        }
                        Text(option)
                            .multilineTextAlignment(.center)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                    .font(.subheadline.weight(.medium))
                    .foregroundStyle(selected ? ProfileStyle.ink : Color.primary)
                    .padding(.horizontal, 6)
                    .padding(.vertical, 6)
                    .frame(maxWidth: .infinity, minHeight: 44)
                    .background(selected ? ProfileStyle.mint : ProfileStyle.accent.opacity(0.10),
                                in: RoundedRectangle(cornerRadius: 12))
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityAddTraits(selected ? .isSelected : [])
            }
        }
    }
}

/// Directly edit the stored string. Existing free text stays intact until the user edits it.
struct ProfileChoiceField: View {
    let title: String
    @Binding var value: String
    let options: [String]
    var allowsMultiple = false
    var exclusiveGroups: [[String]] = []

    private var parts: [String] {
        value.components(separatedBy: "、")
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Text(title).font(.subheadline.weight(.semibold))
                Spacer()
                if !value.isEmpty {
                    Button("清空") { value = "" }
                        .buttonStyle(.borderless)
                        .font(.footnote)
                        .accessibilityLabel("清空\(title)")
                }
            }
            ProfileChoiceGrid(options: options, isSelected: selected, select: toggle)
            TextField(allowsMultiple ? "可多选，也可自定义" : "自定义或修改", text: $value, axis: .vertical)
                .textFieldStyle(.roundedBorder)
                .accessibilityLabel("自定义\(title)")
        }
    }

    private func selected(_ option: String) -> Bool {
        allowsMultiple ? parts.contains(option) : value == option
    }

    private func toggle(_ option: String) {
        if !allowsMultiple {
            value = value == option ? "" : option
        } else if selected(option) {
            value = parts.filter { $0 != option }.joined(separator: "、")
        } else {
            let group = exclusiveGroups.first { $0.contains(option) } ?? []
            let retained = value.isEmpty ? [] : parts.filter { !group.contains($0) }
            value = (retained + [option]).joined(separator: "、")
        }
    }
}
