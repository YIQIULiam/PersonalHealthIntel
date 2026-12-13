import SwiftUI
import UIKit

/// 上下文感知个人健康问答助手：自动挂载本机个人档案、历史病历指标、近30天穿戴趋势与症状用药，支持多轮流式对话
struct HealthChatView: View {
    @EnvironmentObject private var store: HealthStore
    @Environment(\.dismiss) private var dismiss

    let initialPrefilledQuestion: String?
    let onJumpToAiSettings: () -> Void

    @State private var inputText: String = ""
    @State private var showingSessionHistory: Bool = false
    @State private var didHandlePrefill: Bool = false

    private let suggestedPrompts: [String] = [
        "我最近睡眠不好或日间乏力，和上次查出的异常体检指标或甲功有关吗？",
        "结合我近 30 天的 HRV 和静息心率曲线，目前的睡眠恢复与运动强度合适吗？",
        "我的异常化验指标历次变化趋势说明了什么？日常饮食需要避开什么？",
        "结合我正在服用的补剂/药物和个人病史，下次复查重点看哪几项？"
    ]

    var body: some View {
        NavigationStack {
            VStack(spacing: 0) {
                // 顶部安全护栏与上下文状态栏
                VStack(spacing: 8) {
                    MedicalDisclaimerBanner(compact: true)

                    contextStatusStrip

                    if !store.activeChatRedFlags.isEmpty {
                        UrgentRedFlagCard(alerts: store.activeChatRedFlags)
                    }
                }
                .padding(.horizontal, 12)
                .padding(.vertical, 8)
                .background(Color(.systemGroupedBackground))

                Divider()

                // 消息滚动区
                ScrollViewReader { proxy in
                    ScrollView {
                        VStack(spacing: 12) {
                            if store.activeChatMessages.isEmpty && !store.isStreamingChat {
                                welcomeSuggestionsCard
                            } else {
                                ForEach(store.activeChatMessages) { msg in
                                    ChatBubbleRow(role: msg.role, text: msg.content)
                                        .id(msg.id)
                                }

                                if store.isStreamingChat {
                                    ChatBubbleRow(
                                        role: "ASSISTANT",
                                        text: store.streamingAssistantDraft.isEmpty ? "正在检索本机健康上下文并思考…" : store.streamingAssistantDraft,
                                        isStreaming: true
                                    )
                                    .id("streaming_draft")
                                }
                            }
                        }
                        .padding(14)
                    }
                    .onChange(of: store.activeChatMessages.count) { _, _ in
                        withAnimation {
                            if let lastId = store.activeChatMessages.last?.id {
                                proxy.scrollTo(lastId, anchor: .bottom)
                            }
                        }
                    }
                    .onChange(of: store.streamingAssistantDraft) { _, _ in
                        proxy.scrollTo("streaming_draft", anchor: .bottom)
                    }
                }
                .background(Color(.systemBackground))

                Divider()

                // 底部消息输入栏
                HStack(alignment: .bottom, spacing: 10) {
                    TextField("针对你的病历、化验指标或睡眠心率提问…", text: $inputText, axis: .vertical)
                        .lineLimit(1...4)
                        .padding(.horizontal, 12)
                        .padding(.vertical, 9)
                        .background(
                            RoundedRectangle(cornerRadius: 18, style: .continuous)
                                .fill(Color(.secondarySystemGroupedBackground))
                        )

                    Button {
                        submitQuestion()
                    } label: {
                        Image(systemName: "arrow.up.circle.fill")
                            .font(.system(size: 34))
                            .foregroundStyle(
                                inputText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty || store.isStreamingChat
                                ? Color.secondary.opacity(0.4)
                                : Color.teal
                            )
                    }
                    .disabled(inputText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty || store.isStreamingChat)
                }
                .padding(.horizontal, 12)
                .padding(.vertical, 10)
                .background(Color(.systemBackground))
            }
            .navigationTitle("个人健康问答助手")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    Button {
                        showingSessionHistory = true
                    } label: {
                        Image(systemName: "clock.arrow.circlepath")
                    }
                    .disabled(store.isStreamingChat)
                }
                ToolbarItemGroup(placement: .topBarTrailing) {
                    Button {
                        Task { await store.createNewChatSession() }
                    } label: {
                        Image(systemName: "square.and.pencil")
                    }
                    .disabled(store.isStreamingChat)
                    Button("关闭") { dismiss() }
                }
            }
            .task {
                await store.ensureActiveChatSession()
                if !didHandlePrefill, let prefill = initialPrefilledQuestion, !prefill.isEmpty {
                    didHandlePrefill = true
                    inputText = prefill
                }
            }
            .sheet(isPresented: $showingSessionHistory) {
                chatSessionListSheet
            }
        }
    }

    // MARK: - Subviews

    private var contextStatusStrip: some View {
        let recCount = store.records.filter { $0.record.status == "CONFIRMED" }.count
        let wearCount = HealthDay.recent(store.wearableMetrics, days: 30).count

        return HStack(spacing: 8) {
            Image(systemName: "link.badge.plus")
                .font(.caption)
                .foregroundStyle(.teal)
            Text("已关联档案 · \(recCount)份病历 · \(wearCount)天穿戴")
                .font(.caption2.weight(.medium))
                .foregroundStyle(.secondary)

            Spacer()

            Button {
                store.setPrivacyRedactionEnabled(!store.aiConfig.enablePrivacyRedaction)
            } label: {
                Text(store.aiConfig.enablePrivacyRedaction ? "发送脱敏开" : "发送脱敏关")
                    .font(.caption2.bold())
                    .padding(.horizontal, 8)
                    .padding(.vertical, 3)
                    .background(
                        Capsule().fill(
                            store.aiConfig.enablePrivacyRedaction
                            ? Color.teal.opacity(0.15)
                            : Color.orange.opacity(0.15)
                        )
                    )
                    .foregroundStyle(store.aiConfig.enablePrivacyRedaction ? .teal : .orange)
            }
            .buttonStyle(.plain)

            if !store.aiConfig.isConfigured {
                Button("配密钥") {
                    dismiss()
                    onJumpToAiSettings()
                }
                .font(.caption2.bold())
                .foregroundStyle(.blue)
            }
        }
    }

    private var welcomeSuggestionsCard: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 8) {
                Image(systemName: "sparkles")
                    .foregroundStyle(.teal)
                Text("基于你的本机健康数据自由提问")
                    .font(.headline)
            }

            Text("助手在回答时会自动参考你的个人基础档案（含过敏史）、历次体检异常指标趋势、近 30 天穿戴睡眠/心率/HRV 数据以及近期症状与在用补剂。点击下方示例问题可立即提问：")
                .font(.caption)
                .foregroundStyle(.secondary)

            ForEach(suggestedPrompts, id: \.self) { prompt in
                Button {
                    inputText = prompt
                    submitQuestion()
                } label: {
                    HStack {
                        Text(prompt)
                            .font(.footnote)
                            .foregroundStyle(.primary)
                            .multilineTextAlignment(.leading)
                        Spacer()
                        Image(systemName: "arrow.up.right")
                            .font(.caption)
                            .foregroundStyle(.teal)
                    }
                    .padding(12)
                    .background(
                        RoundedRectangle(cornerRadius: 12, style: .continuous)
                            .fill(Color(.secondarySystemGroupedBackground))
                    )
                }
                .buttonStyle(.plain)
            }
        }
        .padding(.vertical, 10)
    }

    private var chatSessionListSheet: some View {
        NavigationStack {
            List {
                ForEach(store.chatSessions) { session in
                    HStack {
                        Button {
                            Task {
                                await store.switchChatSession(session)
                                showingSessionHistory = false
                            }
                        } label: {
                            HStack {
                                Text(session.title)
                                    .font(.subheadline)
                                    .foregroundStyle(.primary)
                                Spacer()
                                if session.id == store.activeChatSessionId {
                                    Image(systemName: "checkmark")
                                        .foregroundStyle(.teal)
                                }
                            }
                        }
                    }
                    .swipeActions {
                        Button(role: .destructive) {
                            Task { await store.removeChatSession(id: session.id) }
                        } label: {
                            Label("删除", systemImage: "trash")
                        }
                    }
                }
            }
            .navigationTitle("历史问答会话")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("完成") { showingSessionHistory = false }
                }
            }
        }
    }

    private func submitQuestion() {
        let q = inputText.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !q.isEmpty else { return }
        inputText = ""
        Task {
            await store.sendHealthChatQuestion(q)
        }
    }
}

private struct ChatBubbleRow: View {
    let role: String
    let text: String
    var isStreaming: Bool = false

    var body: some View {
        let isUser = role == "USER"

        HStack {
            if isUser { Spacer(minLength: 42) }

            VStack(alignment: .leading, spacing: 4) {
                if !isUser {
                    HStack(spacing: 4) {
                        Image(systemName: "waveform.path.ecg")
                            .font(.caption2)
                            .foregroundStyle(.teal)
                        Text(isStreaming ? "健康助手 · 生成中…" : "健康助手")
                            .font(.caption2.bold())
                            .foregroundStyle(.teal)
                    }
                }

                Text(text)
                    .font(.subheadline)
                    .foregroundStyle(isUser ? .white : .primary)
                    .textSelection(.enabled)
            }
            .padding(.horizontal, 14)
            .padding(.vertical, 10)
            .background(
                RoundedRectangle(cornerRadius: 16, style: .continuous)
                    .fill(isUser ? Color.teal : Color(.secondarySystemGroupedBackground))
            )

            if !isUser { Spacer(minLength: 32) }
        }
    }
}
