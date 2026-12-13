import SwiftUI

struct ProfileHubView: View {
    @EnvironmentObject private var store: HealthStore
    @Environment(\.dynamicTypeSize) private var typeSize
    @Binding var selectedSegment: Int
    @State private var pendingProfile: UserProfile?

    var body: some View {
        VStack(spacing: 0) {
            Group {
                if typeSize.isAccessibilitySize {
                    modules.pickerStyle(.menu)
                } else {
                    modules.pickerStyle(.segmented)
                }
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 10)
            .background(Color(.systemGroupedBackground))

            switch selectedSegment {
            case 0:
                BasicProfileEditorView(draft: profileDraft)
            case 1:
                SymptomMedicationManagerView()
            default:
                AiPrivacySettingsView()
            }
        }
        .background(Color(.systemGroupedBackground))
        .tint(ProfileStyle.accent)
        .onChange(of: store.profile) { previous, updated in
            guard var pending = pendingProfile else { return }
            // A successful save can change the timestamp. Keep newer edits made during the save.
            pending.updatedAt = updated.updatedAt
            if pendingProfile == previous || pending == updated { pendingProfile = nil }
        }
    }

    private var profileDraft: Binding<UserProfile> {
        Binding(
            get: { pendingProfile ?? store.profile },
            set: { pendingProfile = $0 }
        )
    }

    private var modules: some View {
        Picker("档案模块", selection: $selectedSegment) {
            Text("基础档案").tag(0)
            Text("症状/用药").tag(1)
            Text("AI与隐私").tag(2)
        }
    }
}
