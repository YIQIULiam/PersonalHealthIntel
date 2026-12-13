import Foundation

extension HealthStore {
    // MARK: - AI 与隐私配置操作

    func saveAiPrivacyConfig(_ config: AiPrivacyConfig) {
        if KeychainStore.saveConfig(config) {
            self.aiConfig = KeychainStore.loadConfig()
            self.bannerNotice = "AI 密钥与隐私设置已写入 iOS Keychain"
        } else {
            self.bannerNotice = "Keychain 写入失败，请重试"
        }
    }

    func testAiConnection(draft: AiPrivacyConfig) async {
        isTestingConnection = true
        connectionTestResult = nil
        let start = Date()
        do {
            let reply = try await llmClient.testConnection(config: draft)
            let ms = Int(Date().timeIntervalSince(start) * 1000)
            connectionTestResult = "连接成功 (\(ms)ms)：\(reply.prefix(60))"
        } catch {
            connectionTestResult = "连接失败：\(error.localizedDescription)"
        }
        isTestingConnection = false
    }

    func setPrivacyRedactionEnabled(_ enabled: Bool) {
        var updated = aiConfig
        updated.enablePrivacyRedaction = enabled
        if KeychainStore.saveConfig(updated) {
            self.aiConfig = updated
        }
    }

    // MARK: - AI 综合健康分析报告操作 (Phase 4)

    func generateHealthReport(windowDays: Int, forceOfflineEngine: Bool = false) async -> HealthReport? {
        guard let database else { return nil }
        isGeneratingReport = true
        defer { isGeneratingReport = false }

        let assembled = HealthContextBuilder.build(
            profile: profile,
            records: records,
            wearablesDesc: wearableMetrics,
            symptoms: symptoms,
            medications: medications,
            windowDays: windowDays,
            enablePrivacyRedaction: aiConfig.enablePrivacyRedaction
        )

        do {
            let report: HealthReport
            if forceOfflineEngine || !aiConfig.isConfigured {
                report = HealthAnalysisEngine.generateOfflineSmartReport(
                    profile: profile,
                    records: records,
                    wearablesDesc: wearableMetrics,
                    symptoms: symptoms,
                    assembled: assembled,
                    windowDays: windowDays
                )
            } else {
                report = try await HealthAnalysisEngine.generateAIReport(
                    assembled: assembled,
                    windowDays: windowDays,
                    config: aiConfig,
                    llmClient: llmClient
                )
            }
            _ = try await database.insertReport(report)
            self.reports = try await database.fetchReports()
            self.bannerNotice = forceOfflineEngine || !aiConfig.isConfigured
                ? "已生成本机记录汇总"
                : "AI 跨模态健康评估报告已生成"
            return self.reports.first
        } catch {
            self.bannerNotice = "生成报告失败：\(error.localizedDescription)"
            return nil
        }
    }

    func deleteHealthReport(id: Int64) async {
        guard let database else { return }
        do {
            try await database.deleteReport(id: id)
            self.reports = try await database.fetchReports()
        } catch {
            self.bannerNotice = error.localizedDescription
        }
    }
}
