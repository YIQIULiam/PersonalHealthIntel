import Foundation
import SwiftUI

@MainActor
final class HealthStore: ObservableObject {
    @Published var profile: UserProfile = UserProfile()
    @Published var symptoms: [SymptomLog] = []
    @Published var medications: [MedicationRecord] = []
    @Published var records: [MedicalRecordWithLabs] = []
    @Published var wearableMetrics: [WearableMetric] = []
    @Published var reports: [HealthReport] = []
    @Published var chatSessions: [ChatSession] = []
    @Published var activeChatSessionId: Int64? = nil
    @Published var activeChatMessages: [ChatMessage] = []
    @Published var aiConfig: AiPrivacyConfig = KeychainStore.loadConfig()

    @Published var isGeneratingReport: Bool = false
    @Published var isStreamingChat: Bool = false
    @Published var streamingAssistantDraft: String = ""
    @Published var activeChatRedFlags: [String] = []

    @Published var bannerNotice: String? = nil
    @Published var isTestingConnection: Bool = false
    @Published var connectionTestResult: String? = nil

    @Published var isImportingWearables: Bool = false
    @Published var lastWearableImportSummary: WearableImportSummary? = nil

    let database: SQLiteDatabase?
    let llmClient = LlmClient()

    init() {
        do {
            self.database = try SQLiteDatabase()
        } catch {
            self.database = nil
            self.bannerNotice = error.localizedDescription
        }
        Task {
            await reloadAll()
        }
    }

    func reloadAll() async {
        guard let database else { return }
        do {
            async let loadedProfile = database.fetchOrCreateProfile()
            async let loadedSymptoms = database.fetchSymptoms()
            async let loadedMeds = database.fetchMedications()
            async let loadedRecords = database.fetchRecordsWithLabs()
            async let loadedWearables = database.fetchWearableMetrics(limit: 120)
            async let loadedReports = database.fetchReports()
            async let loadedSessions = database.fetchChatSessions()

            self.profile = try await loadedProfile
            self.symptoms = try await loadedSymptoms
            self.medications = try await loadedMeds
            self.records = try await loadedRecords
            self.wearableMetrics = try await loadedWearables
            self.reports = try await loadedReports
            self.chatSessions = try await loadedSessions

            if let firstSession = self.chatSessions.first {
                if self.activeChatSessionId == nil {
                    self.activeChatSessionId = firstSession.id
                }
                if let sid = self.activeChatSessionId {
                    self.activeChatMessages = (try? await database.fetchChatMessages(sessionId: sid)) ?? []
                }
            }
        } catch {
            self.bannerNotice = "读取本地数据失败：\(error.localizedDescription)"
        }
    }
}
