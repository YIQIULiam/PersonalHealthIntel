import SwiftUI
import UIKit

// MARK: - 全局非医疗诊断免责声明横幅

struct MedicalDisclaimerBanner: View {
    var compact: Bool = false

    var body: some View {
        HStack(alignment: .top, spacing: 10) {
            Image(systemName: "info.circle.fill")
                .foregroundStyle(.orange)
                .font(.system(size: 16, weight: .semibold))
                .padding(.top, 2)

            Text(
                compact
                ? "非医疗诊断声明：AI 分析仅供个人健康管理参考，不替代执业医师诊断或处方；如有急症或危急指标请及时线下就医。"
                : "非医疗诊断免责声明：本应用所有数据统计与 AI 解读仅供参考，不构成医疗诊断、治疗方案或处方调整依据。若出现明显不适或高危异常指标，请立即前往正规医院就诊。"
            )
            .font(.caption)
            .foregroundStyle(Color(red: 0.55, green: 0.25, blue: 0.04))
            .fixedSize(horizontal: false, vertical: true)

            Spacer(minLength: 0)
        }
        .padding(12)
        .background(
            RoundedRectangle(cornerRadius: 12, style: .continuous)
                .fill(Color.orange.opacity(0.12))
        )
        .overlay(
            RoundedRectangle(cornerRadius: 12, style: .continuous)
                .stroke(Color.orange.opacity(0.35), lineWidth: 1)
        )
    }
}

// MARK: - 高危红旗预警横幅

struct UrgentRedFlagCard: View {
    let alerts: [String]

    var body: some View {
        if !alerts.isEmpty {
            VStack(alignment: .leading, spacing: 8) {
                HStack(spacing: 8) {
                    Image(systemName: "exclamationmark.triangle.fill")
                        .foregroundStyle(.red)
                    Text("高危健康预警：建议优先线下就医")
                        .font(.subheadline.bold())
                        .foregroundStyle(.red)
                }
                ForEach(alerts, id: \.self) { alert in
                    Text("• \(alert)")
                        .font(.footnote)
                        .foregroundStyle(.primary)
                }
            }
            .padding(14)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(
                RoundedRectangle(cornerRadius: 14, style: .continuous)
                    .fill(Color.red.opacity(0.10))
            )
            .overlay(
                RoundedRectangle(cornerRadius: 14, style: .continuous)
                    .stroke(Color.red.opacity(0.55), lineWidth: 1.5)
            )
        }
    }
}

// MARK: - 顶栏本机隐私与 AI 就绪状态胶囊

struct PrivacyStatusHeaderBadge: View {
    let privacyRedactionOn: Bool
    let aiConfigured: Bool

    var body: some View {
        HStack(spacing: 6) {
            HStack(spacing: 4) {
                Image(systemName: "checkmark.shield.fill")
                    .font(.caption2)
                Text(privacyRedactionOn ? "本机存储·脱敏开" : "本机存储·脱敏关")
                    .font(.caption2.weight(.medium))
            }
            .padding(.horizontal, 8)
            .padding(.vertical, 4)
            .background(Capsule().fill(Color.teal.opacity(0.14)))
            .foregroundStyle(.teal)

            Text(aiConfigured ? "AI已就绪" : "AI待配置")
                .font(.caption2.weight(.medium))
                .padding(.horizontal, 8)
                .padding(.vertical, 4)
                .background(
                    Capsule().fill(aiConfigured ? Color.blue.opacity(0.14) : Color.secondary.opacity(0.14))
                )
                .foregroundStyle(aiConfigured ? .blue : .secondary)
        }
    }
}

// MARK: - 自适应多行流式标签布局 (iOS 16+ Layout Protocol)

struct FlowLayout: Layout {
    var spacing: CGFloat = 8

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let maxWidth = proposal.width ?? .infinity
        var currentX: CGFloat = 0
        var currentY: CGFloat = 0
        var lineHeight: CGFloat = 0
        var totalWidth: CGFloat = 0

        for subview in subviews {
            let size = subview.sizeThatFits(.unspecified)
            if currentX + size.width > maxWidth && currentX > 0 {
                currentX = 0
                currentY += lineHeight + spacing
                lineHeight = 0
            }
            lineHeight = max(lineHeight, size.height)
            currentX += size.width + spacing
            totalWidth = max(totalWidth, currentX - spacing)
        }
        return CGSize(width: min(maxWidth, totalWidth), height: currentY + lineHeight)
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        var currentX = bounds.minX
        var currentY = bounds.minY
        var lineHeight: CGFloat = 0

        for subview in subviews {
            let size = subview.sizeThatFits(.unspecified)
            if currentX + size.width > bounds.maxX && currentX > bounds.minX {
                currentX = bounds.minX
                currentY += lineHeight + spacing
                lineHeight = 0
            }
            subview.place(
                at: CGPoint(x: currentX, y: currentY),
                proposal: ProposedViewSize(width: size.width, height: size.height)
            )
            lineHeight = max(lineHeight, size.height)
            currentX += size.width + spacing
        }
    }
}

// MARK: - 标签化病史/过敏源编辑卡片

struct TagManagementSection: View {
    let title: String
    let subtitle: String
    @Binding var tags: [String]
    let presets: [String]
    let placeholder: String

    @State private var draftTag: String = ""

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            VStack(alignment: .leading, spacing: 2) {
                Text(title)
                    .font(.headline)
                Text(subtitle)
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }

            if tags.isEmpty {
                Text("暂未添加（如无相关情况可留空）")
                    .font(.footnote)
                    .foregroundStyle(.secondary)
                    .padding(.vertical, 2)
            } else {
                FlowLayout(spacing: 8) {
                    ForEach(tags, id: \.self) { tag in
                        Button {
                            tags.removeAll { $0 == tag }
                        } label: {
                            HStack(spacing: 4) {
                                Text(tag)
                                    .font(.footnote.weight(.medium))
                                Image(systemName: "xmark.circle.fill")
                                    .font(.caption)
                            }
                            .padding(.horizontal, 10)
                            .padding(.vertical, 6)
                            .background(Capsule().fill(Color.teal.opacity(0.15)))
                            .foregroundStyle(.teal)
                        }
                        .buttonStyle(.plain)
                    }
                }
            }

            HStack(spacing: 8) {
                TextField(placeholder, text: $draftTag)
                    .textFieldStyle(.roundedBorder)
                    .submitLabel(.done)
                    .onSubmit { appendDraft() }

                Button {
                    appendDraft()
                } label: {
                    Image(systemName: "plus.circle.fill")
                        .font(.title2)
                        .foregroundStyle(.teal)
                }
                .disabled(draftTag.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
            }

            let availablePresets = presets.filter { !tags.contains($0) }
            if !availablePresets.isEmpty {
                Text("快捷点选：")
                    .font(.caption2)
                    .foregroundStyle(.secondary)
                FlowLayout(spacing: 6) {
                    ForEach(availablePresets, id: \.self) { item in
                        Button {
                            if !tags.contains(item) {
                                tags.append(item)
                            }
                        } label: {
                            Text("+ \(item)")
                                .font(.caption)
                                .padding(.horizontal, 9)
                                .padding(.vertical, 5)
                                .background(
                                    Capsule()
                                        .strokeBorder(Color.secondary.opacity(0.35), lineWidth: 1)
                                )
                                .foregroundStyle(.primary)
                        }
                        .buttonStyle(.plain)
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

    private func appendDraft() {
        let cleaned = draftTag.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !cleaned.isEmpty else { return }
        if !tags.contains(cleaned) {
            tags.append(cleaned)
        }
        draftTag = ""
    }
}
