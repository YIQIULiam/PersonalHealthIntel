import SwiftUI

struct HealthDayPicker: View {
    let title: String
    @Binding var key: String

    var body: some View {
        DatePicker(title, selection: Binding(
            get: { HealthDay.date(key) ?? Date() },
            set: { key = HealthDay.key($0) }
        ), in: ...Date(), displayedComponents: .date)
        .environment(\.locale, Locale(identifier: "zh_CN"))
    }
}
