import SwiftUI
import UIKit

enum AppTab: Int, CaseIterable {
    case dashboard = 0
    case records = 1
    case wearables = 2
    case analysis = 3
    case profile = 4

    var title: String {
        switch self {
        case .dashboard: return "看板"
        case .records: return "病历"
        case .wearables: return "穿戴"
        case .analysis: return "评估"
        case .profile: return "档案"
        }
    }

    var icon: String {
        switch self {
        case .dashboard: return "heart.text.square.fill"
        case .records: return "doc.text.viewfinder"
        case .wearables: return "waveform.path.ecg"
        case .analysis: return "chart.bar.doc.horizontal.fill"
        case .profile: return "person.crop.circle.fill"
        }
    }
}

struct MainTabView: View {
    @EnvironmentObject private var store: HealthStore
    @State private var selectedTab: AppTab = .dashboard
    @State private var profileSegment: Int = 0
    @State private var showingChatSheet: Bool = false
    @State private var chatPrefilledQuestion: String? = nil

    var body: some View {
        ZStack(alignment: .top) {
            TabView(selection: $selectedTab) {
                NavigationStack {
                    DashboardView(onOpenWearables: { selectedTab = .wearables }) { segment in
                        profileSegment = segment
                        selectedTab = .profile
                    }
                    .navigationTitle("智健档案")
                    .navigationBarTitleDisplayMode(.inline)
                    .toolbar { sharedToolbar }
                }
                .tabItem { Label(AppTab.dashboard.title, systemImage: AppTab.dashboard.icon) }
                .tag(AppTab.dashboard)

                NavigationStack {
                    RecordsView()
                        .navigationTitle("病历与检查单")
                        .navigationBarTitleDisplayMode(.inline)
                        .toolbar { sharedToolbar }
                }
                .tabItem { Label(AppTab.records.title, systemImage: AppTab.records.icon) }
                .tag(AppTab.records)

                NavigationStack {
                    WearablesView()
                        .navigationTitle("穿戴健康数据")
                        .navigationBarTitleDisplayMode(.inline)
                        .toolbar { sharedToolbar }
                }
                .tabItem { Label(AppTab.wearables.title, systemImage: AppTab.wearables.icon) }
                .tag(AppTab.wearables)

                NavigationStack {
                    AnalysisView(
                        onAskQuestionInChat: { question in
                            chatPrefilledQuestion = question
                            showingChatSheet = true
                        },
                        onJumpToAiSettings: {
                            profileSegment = 2
                            selectedTab = .profile
                        }
                    )
                    .navigationTitle("综合健康评估")
                    .navigationBarTitleDisplayMode(.inline)
                    .toolbar { sharedToolbar }
                }
                .tabItem { Label(AppTab.analysis.title, systemImage: AppTab.analysis.icon) }
                .tag(AppTab.analysis)

                NavigationStack {
                    ProfileHubView(selectedSegment: $profileSegment)
                        .navigationTitle("个人档案与隐私设置")
                        .navigationBarTitleDisplayMode(.inline)
                        .toolbar { sharedToolbar }
                }
                .tabItem { Label(AppTab.profile.title, systemImage: AppTab.profile.icon) }
                .tag(AppTab.profile)
            }
            .tint(ProfileStyle.accent)

            if let notice = store.bannerNotice {
                Text(notice)
                    .font(.footnote.weight(.semibold))
                    .foregroundStyle(.white)
                    .padding(.horizontal, 16)
                    .padding(.vertical, 10)
                    .background(Capsule().fill(Color.black.opacity(0.82)))
                    .padding(.top, 54)
                    .transition(.move(edge: .top).combined(with: .opacity))
                    .task(id: notice) {
                        try? await Task.sleep(nanoseconds: 2_200_000_000)
                        if store.bannerNotice == notice {
                            withAnimation { store.bannerNotice = nil }
                        }
                    }
            }
        }
        .animation(.easeInOut(duration: 0.25), value: store.bannerNotice)
        .sheet(
            isPresented: $showingChatSheet,
            onDismiss: { chatPrefilledQuestion = nil }
        ) {
            HealthChatView(
                initialPrefilledQuestion: chatPrefilledQuestion,
                onJumpToAiSettings: {
                    profileSegment = 2
                    selectedTab = .profile
                }
            )
        }
    }

    @ToolbarContentBuilder
    private var sharedToolbar: some ToolbarContent {
        ToolbarItem(placement: .topBarLeading) {
            PrivacyStatusHeaderBadge(
                privacyRedactionOn: store.aiConfig.enablePrivacyRedaction,
                aiConfigured: store.aiConfig.isConfigured
            )
        }
        ToolbarItem(placement: .topBarTrailing) {
            Button {
                chatPrefilledQuestion = nil
                showingChatSheet = true
            } label: {
                Image(systemName: "bubble.left.and.bubble.right.fill")
                    .foregroundStyle(.teal)
            }
        }
    }
}
