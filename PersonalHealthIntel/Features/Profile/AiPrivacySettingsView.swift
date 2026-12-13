import SwiftUI

struct AiPrivacySettingsView: View {
    @EnvironmentObject private var store: HealthStore

    @Environment(\.dynamicTypeSize) private var typeSize
    @State private var draft = AiPrivacyConfig()
    @State private var revealApiKey = false

    var body: some View {
        ScrollView {
            VStack(spacing: 14) {
                // 隐私脱敏卡片
                VStack(alignment: .leading, spacing: 10) {
                    Label("本机数据与发送范围", systemImage: "lock.shield.fill")
                        .font(.headline)
                        .foregroundStyle(ProfileStyle.accent)

                    Text("本机保存档案与对话原文。启用在线问答、评估时会向所选服务发送健康资料。文字脱敏会尝试替换姓名、证件号等信息，可能有遗漏。图片请手动打码。")
                        .font(.footnote)
                        .foregroundStyle(.secondary)

                    Toggle("发送前尝试隐藏文字中的身份信息", isOn: $draft.enablePrivacyRedaction)
                        .font(.subheadline.weight(.semibold))
                        .tint(ProfileStyle.accent)
                        .padding(.top, 4)
                }
                .profileCard()

                // Keychain 模型设置卡片
                VStack(alignment: .leading, spacing: 12) {
                    Text("多模态大模型接口 (iOS Keychain 加密)")
                        .font(.headline)

                    Picker("协议类型", selection: protocolBinding) {
                        Text("OpenAI 兼容协议").tag(LlmProtocol.openAICompat)
                        Text("Google Gemini 原生").tag(LlmProtocol.geminiNative)
                    }
                    .pickerStyle(.menu)

                    Text("主流服务商一键预设")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                    ProfileChoiceGrid(
                        options: ProfileAIProvider.presets.map(\.name),
                        isSelected: { name in
                            ProfileAIProvider.presets.contains { $0.name == name && $0.matches(draft) }
                        }
                    ) { name in
                        ProfileAIProvider.presets.first { $0.name == name }?.apply(to: &draft)
                    }

                    VStack(alignment: .leading, spacing: 4) {
                        Text("API Base URL")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                        TextField("https://api.openai.com/v1", text: Binding(
                            get: { draft.baseUrl },
                            set: { value in
                                if URL(string: value)?.host != URL(string: draft.baseUrl)?.host {
                                    draft.apiKey = ""
                                }
                                draft.baseUrl = value
                            }
                        ))
                            .keyboardType(.URL)
                            .textInputAutocapitalization(.never)
                            .autocorrectionDisabled()
                            .textFieldStyle(.roundedBorder)
                    }

                    VStack(alignment: .leading, spacing: 4) {
                        Text("API Key（写入系统 Keychain 仅本机可解）")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                        HStack {
                            if revealApiKey {
                                TextField("sk-... 或 AIza...", text: $draft.apiKey)
                                    .textInputAutocapitalization(.never)
                                    .autocorrectionDisabled()
                                    .textFieldStyle(.roundedBorder)
                            } else {
                                SecureField("sk-... 或 AIza...", text: $draft.apiKey)
                                    .textInputAutocapitalization(.never)
                                    .autocorrectionDisabled()
                                    .textFieldStyle(.roundedBorder)
                            }
                            Button {
                                revealApiKey.toggle()
                            } label: {
                                Image(systemName: revealApiKey ? "eye.slash" : "eye")
                                    .foregroundStyle(.secondary)
                            }
                            .accessibilityLabel(revealApiKey ? "隐藏 API Key" : "显示 API Key")
                        }
                    }

                    VStack(alignment: .leading, spacing: 10) {
                        VStack(alignment: .leading, spacing: 4) {
                            Text("多模态视觉模型 (识单)")
                                .font(.caption)
                                .foregroundStyle(.secondary)
                            TextField("gpt-4o", text: $draft.visionModel)
                                .textInputAutocapitalization(.never)
                                .autocorrectionDisabled()
                                .textFieldStyle(.roundedBorder)
                        }
                        VStack(alignment: .leading, spacing: 4) {
                            Text("综合分析/问答模型")
                                .font(.caption)
                                .foregroundStyle(.secondary)
                            TextField("gpt-4o", text: $draft.textModel)
                                .textInputAutocapitalization(.never)
                                .autocorrectionDisabled()
                                .textFieldStyle(.roundedBorder)
                        }
                    }

                    if let result = store.connectionTestResult {
                        let ok = result.hasPrefix("连接成功")
                        Text(result)
                            .font(.footnote)
                            .foregroundStyle(ok ? .green : .red)
                            .padding(10)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .background(
                                RoundedRectangle(cornerRadius: 10, style: .continuous)
                                    .fill((ok ? Color.green : Color.red).opacity(0.12))
                            )
                    }

                    responsiveActions {
                        Button {
                            Task { await store.testAiConnection(draft: draft) }
                        } label: {
                            HStack {
                                if store.isTestingConnection {
                                    ProgressView().controlSize(.small)
                                } else {
                                    Image(systemName: "antenna.radiowaves.left.and.right")
                                }
                                Text("测试连通性")
                            }
                            .frame(maxWidth: .infinity)
                        }
                        .buttonStyle(.bordered)
                        .disabled(store.isTestingConnection || !draft.isConfigured)

                        Button {
                            store.saveAiPrivacyConfig(draft)
                        } label: {
                            Label("保存配置", systemImage: "key.fill")
                                .frame(maxWidth: .infinity)
                        }
                        .buttonStyle(.borderedProminent)
                        .tint(ProfileStyle.mint)
                        .foregroundStyle(ProfileStyle.ink)
                    }
                }
                .profileCard()
            }
            .padding(16)
        }
        .onAppear {
            draft = store.aiConfig
        }
    }

    private var responsiveActions: AnyLayout {
        typeSize.isAccessibilitySize
            ? AnyLayout(VStackLayout(spacing: 12))
            : AnyLayout(HStackLayout(spacing: 12))
    }

    // Apply protocol defaults only on a user change, never when loading a custom configuration.
    private var protocolBinding: Binding<LlmProtocol> {
        Binding(get: { draft.llmProtocol }, set: { newValue in
            guard newValue != draft.llmProtocol else { return }
            if newValue == .geminiNative {
                ProfileAIProvider.gemini.apply(to: &draft)
            } else if draft.baseUrl.contains("googleapis") {
                ProfileAIProvider.openAI.apply(to: &draft)
            } else {
                draft.llmProtocol = newValue
            }
        })
    }
}
