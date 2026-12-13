import Foundation

extension HealthStore {
    // MARK: - 上下文感知流式健康问答操作 (Phase 4)

    func ensureActiveChatSession() async {
        guard let database else { return }
        if let sid = activeChatSessionId, chatSessions.contains(where: { $0.id == sid }) {
            activeChatMessages = (try? await database.fetchChatMessages(sessionId: sid)) ?? []
            return
        }
        if let first = chatSessions.first {
            activeChatSessionId = first.id
            activeChatMessages = (try? await database.fetchChatMessages(sessionId: first.id)) ?? []
            return
        }
        await createNewChatSession()
    }

    func createNewChatSession() async {
        guard let database else { return }
        do {
            let created = try await database.createChatSession(title: "新健康咨询")
            self.chatSessions = try await database.fetchChatSessions()
            self.activeChatSessionId = created.id
            self.activeChatMessages = []
            self.activeChatRedFlags = []
        } catch {
            self.bannerNotice = error.localizedDescription
        }
    }

    func switchChatSession(_ session: ChatSession) async {
        guard let database else { return }
        self.activeChatSessionId = session.id
        self.activeChatMessages = (try? await database.fetchChatMessages(sessionId: session.id)) ?? []
        self.activeChatRedFlags = []
    }

    func removeChatSession(id: Int64) async {
        guard let database else { return }
        do {
            try await database.deleteChatSession(id: id)
            self.chatSessions = try await database.fetchChatSessions()
            if activeChatSessionId == id {
                activeChatSessionId = chatSessions.first?.id
                if let nextId = activeChatSessionId {
                    activeChatMessages = (try? await database.fetchChatMessages(sessionId: nextId)) ?? []
                } else {
                    activeChatMessages = []
                }
            }
        } catch {
            self.bannerNotice = error.localizedDescription
        }
    }

    func sendHealthChatQuestion(_ rawQuestion: String) async {
        let question = rawQuestion.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !question.isEmpty, !isStreamingChat, let database else { return }

        isStreamingChat = true
        defer {
            isStreamingChat = false
            streamingAssistantDraft = ""
        }
        await ensureActiveChatSession()
        guard let sessionId = activeChatSessionId else { return }

        let isFirstUserMsg = activeChatMessages.isEmpty
        do {
            let savedUserMsg = try await database.insertChatMessage(
                ChatMessage(sessionId: sessionId, role: "USER", content: question)
            )
            activeChatMessages.append(savedUserMsg)

            if isFirstUserMsg {
                let shortTitle = String(question.prefix(18))
                try await database.updateChatSession(id: sessionId, title: shortTitle)
                chatSessions = try await database.fetchChatSessions()
            }
        } catch {
            bannerNotice = error.localizedDescription
            return
        }

        let assembled = HealthContextBuilder.build(
            profile: profile,
            records: records,
            wearablesDesc: wearableMetrics,
            symptoms: symptoms,
            medications: medications,
            windowDays: 30,
            enablePrivacyRedaction: aiConfig.enablePrivacyRedaction,
            extraQueryText: question
        )
        self.activeChatRedFlags = assembled.redFlags

        streamingAssistantDraft = ""

        if !aiConfig.isConfigured {
            let report = HealthAnalysisEngine.generateOfflineSmartReport(
                profile: profile, records: records, wearablesDesc: wearableMetrics,
                symptoms: symptoms, assembled: assembled, windowDays: 30
            )
            let reply = ["本机记录摘要 · 未连接在线模型，无法自由问答。", report.overviewText]
                + assembled.redFlags
            await saveAnswer(reply.joined(separator: "\n"), sessionId: sessionId)
            return
        }

        let systemWithContext = """
        \(HealthAnalysisEngine.contextChatSystemPrompt)

        ====================
        以下为该用户的实时本机健康档案与近期多源监测数据（隐私脱敏状态：\(assembled.privacyRedacted ? "已脱敏" : "原始")）：
        \(assembled.contextText)
        ====================
        """

        let historyPairs: [(role: String, content: String)] = activeChatMessages.suffix(10).map { msg in
            let text = aiConfig.enablePrivacyRedaction
                ? PrivacySanitizer.sanitize(text: msg.content, profile: profile,
                    knownHospitals: records.map(\.record.hospitalName),
                    knownDoctors: records.map(\.record.doctorName))
                : msg.content
            return (role: msg.role, content: text)
        }

        do {
            let fullReply = try await llmClient.streamChat(
                config: aiConfig,
                systemPrompt: systemWithContext,
                history: historyPairs
            ) { [weak self] delta in
                await MainActor.run {
                    self?.streamingAssistantDraft += delta
                }
            }
            let finalText = fullReply.isEmpty ? streamingAssistantDraft : fullReply
            await saveAnswer(finalText, sessionId: sessionId)
        } catch {
            bannerNotice = "模型请求失败，请检查服务地址、密钥和模型名称。"
        }
    }

    private func saveAnswer(_ answer: String, sessionId: Int64) async {
        guard let database else { return }
        do {
            let saved = try await database.insertChatMessage(
                ChatMessage(sessionId: sessionId, role: "ASSISTANT", content: answer)
            )
            if activeChatSessionId == sessionId { activeChatMessages.append(saved) }
            chatSessions = try await database.fetchChatSessions()
        } catch {
            bannerNotice = "问答保存失败，请检查本机存储空间。"
        }
    }
}
