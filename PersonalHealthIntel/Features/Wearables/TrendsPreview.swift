import SwiftUI

struct TrendsPreview: View {
    @Environment(\.dismiss) private var dismiss
    private let samples = Array(PreviewData.generateDemo30DaysWearables().reversed())
    private let checks: [MedicalRecordWithLabs] = PreviewData.generateDemoHistoricalCheckups()
        .reversed().enumerated().map { index, entry in
            var record = entry.0
            record.id = -Int64(index + 1)
            return MedicalRecordWithLabs(record: record, labResults: entry.1)
        }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: 14) {
                    Text("以下均为示例，不会写入个人档案或参与评估。")
                        .font(.subheadline)
                    WearableTrendChartsCard(allMetricsDesc: samples) { dismiss() }
                    AbnormalLabTrendChartCard(recordsWithLabs: checks)
                }
                .padding()
            }
            .background(Color(.systemGroupedBackground))
            .navigationTitle("示例预览")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) { Button("完成") { dismiss() } }
            }
        }
    }
}
