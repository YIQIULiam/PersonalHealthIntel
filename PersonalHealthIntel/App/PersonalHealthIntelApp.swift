import SwiftUI

@main
struct PersonalHealthIntelApp: App {
    @StateObject private var store = HealthStore()

    var body: some Scene {
        WindowGroup {
            MainTabView()
                .environmentObject(store)
        }
    }
}
