import SwiftUI
import UIKit
import PhotosUI
import UniformTypeIdentifiers

/// 病历与检查单管理主页：支持相机拍照、相册选图、PDF文件导入、隐私涂抹打码、AI识别人工核对及历史列表检索
struct RecordsView: View {
    @EnvironmentObject private var store: HealthStore

    // 采集流程状态
    @State private var showingCamera = false
    @State private var showingCameraUnavailableAlert = false
    @State private var selectedPhotoItem: PhotosPickerItem? = nil
    @State private var showingFileImporter = false

    // 隐私打码 -> 人工核对状态机
    @State private var pendingStagedFiles: StagedRecordFiles? = nil
    @State private var showingRedactorSheet = false
    @State private var nextReview: ReviewSessionPayload?
    @State private var reviewSession: ReviewSessionPayload? = nil

    // 历史列表筛选与搜索
    @State private var searchText: String = ""
    @State private var onlyShowAbnormal: Bool = false
    @State private var selectedTypeFilter: MedicalRecordType? = nil

    struct ReviewSessionPayload: Identifiable {
        let id = UUID()
        let stagedFiles: StagedRecordFiles?
        let previewImages: [UIImage]
        let existingRecord: MedicalRecordWithLabs?
    }

    private var filteredRecords: [MedicalRecordWithLabs] {
        store.records.filter { item in
            if onlyShowAbnormal && item.abnormalCount == 0 {
                return false
            }
            if let typeFilter = selectedTypeFilter, item.record.recordType != typeFilter {
                return false
            }
            let q = searchText.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
            if q.isEmpty { return true }
            let inHeader = item.record.hospitalName.lowercased().contains(q)
                || item.record.department.lowercased().contains(q)
                || item.record.diagnosis.lowercased().contains(q)
                || item.record.summary.lowercased().contains(q)
            let inLabs = item.labResults.contains {
                $0.itemName.lowercased().contains(q) || $0.normalizedName.lowercased().contains(q)
            }
            return inHeader || inLabs
        }
    }

    var body: some View {
        ScrollView {
            VStack(spacing: 14) {
                MedicalDisclaimerBanner(compact: true)

                // 1. 多源单据上传采集入口卡
                ingestionEntryCard

                // 2. 搜索与异常筛选栏
                filterSection

                // 3. 历史病历与检查单时间轴列表
                if filteredRecords.isEmpty {
                    emptyRecordsCard
                } else {
                    LazyVStack(spacing: 12) {
                        ForEach(filteredRecords) { item in
                            NavigationLink {
                                RecordDetailView(recordId: item.record.id)
                            } label: {
                                RecordHistoryCard(item: item)
                            }
                            .buttonStyle(.plain)
                        }
                    }
                }
            }
            .padding(16)
        }
        .background(Color(.systemGroupedBackground))
        .searchable(text: $searchText, prompt: "搜索医院、诊断或指标名（如：尿酸、TSH）")
        // 相机拍照
        .fullScreenCover(isPresented: $showingCamera) {
            CameraImagePicker { captured in
                handleCapturedOrPickedImage(captured)
            }
            .ignoresSafeArea()
        }
        .alert("当前设备不支持相机", isPresented: $showingCameraUnavailableAlert) {
            Button("知道了", role: .cancel) {}
        } message: {
            Text("请改用“相册选图”或“导入 PDF/图片”上传检查单。")
        }
        // 相册选图监听
        .onChange(of: selectedPhotoItem) { _, newItem in
            guard let newItem else { return }
            Task {
                if let data = try? await newItem.loadTransferable(type: Data.self),
                   let uiImage = UIImage(data: data) {
                    await MainActor.run {
                        handleCapturedOrPickedImage(uiImage)
                    }
                } else {
                    await MainActor.run {
                        store.bannerNotice = "读取相册图片失败，请重试"
                    }
                }
                await MainActor.run {
                    selectedPhotoItem = nil
                }
            }
        }
        // 文件 App 导入 PDF / 图片
        .fileImporter(
            isPresented: $showingFileImporter,
            allowedContentTypes: [.pdf, .image],
            allowsMultipleSelection: false
        ) { result in
            switch result {
            case .success(let urls):
                guard let url = urls.first else { return }
                do {
                    let staged = try RecordFileManager.stageImportedFile(from: url)
                    pendingStagedFiles = staged
                    showingRedactorSheet = true
                } catch {
                    store.bannerNotice = error.localizedDescription
                }
            case .failure(let err):
                store.bannerNotice = "导入取消或失败：\(err.localizedDescription)"
            }
        }
        // 隐私打码遮罩工作台
        .fullScreenCover(isPresented: $showingRedactorSheet, onDismiss: {
            pendingStagedFiles = nil
            reviewSession = nextReview
            nextReview = nil
        }) {
            if let staged = pendingStagedFiles {
                ImagePrivacyRedactorView(
                    originalImages: staged.previewImages,
                    onFinishRedaction: { redactedImages in
                        do {
                            guard redactedImages.count == staged.previewRelativePaths.count else {
                                throw RecordFileError.emptyImageData
                            }
                            for (index, image) in redactedImages.enumerated() {
                                try RecordFileManager.overwritePreviewImage(
                                    image, atRelativePath: staged.previewRelativePaths[index]
                                )
                            }
                            nextReview = ReviewSessionPayload(
                                stagedFiles: staged, previewImages: redactedImages, existingRecord: nil
                            )
                        } catch {
                            RecordFileManager.discard(staged)
                            store.bannerNotice = "打码后的图片保存失败，请重试"
                        }
                        showingRedactorSheet = false
                    },
                    onCancel: {
                        RecordFileManager.discard(staged)
                        showingRedactorSheet = false
                    }
                )
            }
        }
        // 人工核对与编辑工作台
        .sheet(item: $reviewSession) { session in
            RecordReviewView(
                stagedFiles: session.stagedFiles,
                previewImages: session.previewImages,
                existingRecord: session.existingRecord
            )
        }
    }

    // MARK: - Subviews

    private var ingestionEntryCard: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                VStack(alignment: .leading, spacing: 2) {
                    Text("添加病历或检查单")
                        .font(.headline)
                    Text("PDF 原件保存在本机，打码、预览和可选的 AI 识别仅处理前 4 页。")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
                Spacer()
            }

            HStack(spacing: 10) {
                // 1. 相机拍照
                Button {
                    if CameraImagePicker.isCameraAvailable {
                        showingCamera = true
                    } else {
                        showingCameraUnavailableAlert = true
                    }
                } label: {
                    entryTile(icon: "camera.fill", title: "拍照识单", color: .teal)
                }
                .buttonStyle(.plain)

                // 2. 相册选图
                PhotosPicker(selection: $selectedPhotoItem, matching: .images) {
                    entryTile(icon: "photo.on.rectangle.angled", title: "相册选图", color: .blue)
                }
                .buttonStyle(.plain)

                // 3. 导入 PDF/文件
                Button {
                    showingFileImporter = true
                } label: {
                    entryTile(icon: "doc.richtext.fill", title: "导入 PDF", color: .indigo)
                }
                .buttonStyle(.plain)

                // 4. 快速新建
                Button {
                    reviewSession = ReviewSessionPayload(
                        stagedFiles: nil,
                        previewImages: [],
                        existingRecord: nil
                    )
                } label: {
                    entryTile(icon: "square.and.pencil", title: "快速新建", color: .orange)
                }
                .buttonStyle(.plain)
            }
        }
        .padding(16)
        .background(
            RoundedRectangle(cornerRadius: 18, style: .continuous)
                .fill(Color(.secondarySystemGroupedBackground))
        )
    }

    private func entryTile(icon: String, title: String, color: Color) -> some View {
        VStack(spacing: 8) {
            Image(systemName: icon)
                .font(.title3)
                .foregroundStyle(color)
                .frame(width: 42, height: 42)
                .background(Circle().fill(color.opacity(0.14)))
            Text(title)
                .font(.caption.weight(.semibold))
                .foregroundStyle(.primary)
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 10)
        .background(
            RoundedRectangle(cornerRadius: 14, style: .continuous)
                .fill(Color(.tertiarySystemGroupedBackground))
        )
    }

    private var filterSection: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 8) {
                filterChip(
                    title: "全部 (\(store.records.count))",
                    selected: !onlyShowAbnormal && selectedTypeFilter == nil
                ) {
                    onlyShowAbnormal = false
                    selectedTypeFilter = nil
                }

                let abnormalRecordsCount = store.records.filter { $0.abnormalCount > 0 }.count
                filterChip(
                    title: "含异常指标 (\(abnormalRecordsCount))",
                    selected: onlyShowAbnormal,
                    tintColor: .red
                ) {
                    onlyShowAbnormal.toggle()
                }

                ForEach(MedicalRecordType.allCases, id: \.self) { type in
                    filterChip(
                        title: type.label,
                        selected: selectedTypeFilter == type
                    ) {
                        selectedTypeFilter = (selectedTypeFilter == type) ? nil : type
                    }
                }
            }
        }
    }

    private func filterChip(
        title: String,
        selected: Bool,
        tintColor: Color = .teal,
        action: @escaping () -> Void
    ) -> some View {
        Button(action: action) {
            Text(title)
                .font(.caption.weight(.semibold))
                .padding(.horizontal, 12)
                .padding(.vertical, 6)
                .background(
                    Capsule().fill(selected ? tintColor : Color(.secondarySystemGroupedBackground))
                )
                .foregroundStyle(selected ? .white : .primary)
        }
        .buttonStyle(.plain)
    }

    private var emptyRecordsCard: some View {
        VStack(spacing: 10) {
            Image(systemName: "doc.text.magnifyingglass")
                .font(.system(size: 36))
                .foregroundStyle(.teal)
            Text(store.records.isEmpty ? "尚无归档病历或体检检查单" : "没有匹配当前筛选条件的病历")
                .font(.headline)
            Text("点击上方“拍照识单”、“导入 PDF”或“快速新建”即可体验多模态指标提取与人工核对入库。")
                .font(.caption)
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
        }
        .padding(28)
        .frame(maxWidth: .infinity)
        .background(
            RoundedRectangle(cornerRadius: 18, style: .continuous)
                .fill(Color(.secondarySystemGroupedBackground))
        )
    }

    private func handleCapturedOrPickedImage(_ image: UIImage) {
        do {
            let staged = try RecordFileManager.stageUIImage(image)
            pendingStagedFiles = staged
            showingRedactorSheet = true
        } catch {
            store.bannerNotice = error.localizedDescription
        }
    }
}

// MARK: - 历史病历列表卡片

private struct RecordHistoryCard: View {
    let item: MedicalRecordWithLabs

    var body: some View {
        let abnormalLabs = item.labResults.filter { $0.abnormalFlag.isAbnormal }

        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Text(item.record.recordType.label)
                    .font(.caption2.bold())
                    .padding(.horizontal, 8)
                    .padding(.vertical, 3)
                    .background(Capsule().fill(Color.teal.opacity(0.14)))
                    .foregroundStyle(.teal)

                Text(item.record.visitDate)
                    .font(.footnote.weight(.semibold))
                    .foregroundStyle(.secondary)

                if item.record.mimeType == "PDF" {
                    Text("PDF")
                        .font(.caption2.bold())
                        .padding(.horizontal, 6)
                        .padding(.vertical, 2)
                        .background(Capsule().fill(Color.indigo.opacity(0.14)))
                        .foregroundStyle(.indigo)
                }

                Spacer()

                Text("共 \(item.labResults.count) 项")
                    .font(.caption)
                    .foregroundStyle(.secondary)

                Image(systemName: "chevron.right")
                    .font(.caption)
                    .foregroundStyle(.tertiary)
            }

            if !item.record.hospitalName.isEmpty || !item.record.department.isEmpty {
                Text(
                    [item.record.hospitalName, item.record.department]
                        .filter { !$0.isEmpty }
                        .joined(separator: " · ")
                )
                .font(.subheadline.bold())
                .foregroundStyle(.primary)
            }

            if !item.record.diagnosis.isEmpty {
                Text("诊断：\(item.record.diagnosis)")
                    .font(.footnote)
                    .foregroundStyle(.primary)
                    .lineLimit(2)
            } else if !item.record.summary.isEmpty {
                Text(item.record.summary)
                    .font(.footnote)
                    .foregroundStyle(.secondary)
                    .lineLimit(2)
            }

            if !abnormalLabs.isEmpty {
                FlowLayout(spacing: 6) {
                    ForEach(abnormalLabs.prefix(5)) { lab in
                        let isCritical = lab.abnormalFlag == .criticalHigh || lab.abnormalFlag == .criticalLow
                        let color: Color = isCritical ? .red : (lab.abnormalFlag == .low ? .blue : .orange)
                        Text("\(lab.normalizedName) \(lab.valueText) \(lab.abnormalFlag.label)")
                            .font(.caption2.bold())
                            .padding(.horizontal, 8)
                            .padding(.vertical, 4)
                            .background(Capsule().fill(color.opacity(0.14)))
                            .foregroundStyle(color)
                    }
                    if abnormalLabs.count > 5 {
                        Text("+\(abnormalLabs.count - 5) 项异常")
                            .font(.caption2)
                            .foregroundStyle(.secondary)
                    }
                }
            }
        }
        .padding(16)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(
            RoundedRectangle(cornerRadius: 16, style: .continuous)
                .fill(Color(.secondarySystemGroupedBackground))
        )
    }
}

// MARK: - 单份病历与化验指标详情页（支持查看原图、分类对比表、二次编辑与彻底删除）

struct RecordDetailView: View {
    @EnvironmentObject private var store: HealthStore
    @Environment(\.dismiss) private var dismiss

    let recordId: Int64

    @State private var showingEditSheet = false
    @State private var showingDeleteConfirm = false

    private var currentItem: MedicalRecordWithLabs? {
        store.records.first { $0.record.id == recordId }
    }

    var body: some View {
        Group {
            if let item = currentItem {
                let previewImages = item.record.previewImageRelativePaths.compactMap {
                    RecordFileManager.loadImage(relativePath: $0)
                }
                let criticalAlerts = item.labResults
                    .filter { $0.abnormalFlag == .criticalHigh || $0.abnormalFlag == .criticalLow }
                    .map { "\($0.normalizedName) 检测值为 \($0.valueText) \($0.unit)（参考 \($0.refRangeText)），属于危急异常区间，建议尽快线下就医复核！" }

                ScrollView {
                    VStack(alignment: .leading, spacing: 14) {
                        MedicalDisclaimerBanner(compact: true)
                        UrgentRedFlagCard(alerts: criticalAlerts)

                        // 1. 原件预览卡
                        if !previewImages.isEmpty {
                            VStack(alignment: .leading, spacing: 8) {
                                Text("归档原件预览")
                                    .font(.headline)
                                ZoomableRecordImageView(images: previewImages, height: 260)
                            }
                            .padding(14)
                            .background(
                                RoundedRectangle(cornerRadius: 16, style: .continuous)
                                    .fill(Color(.secondarySystemGroupedBackground))
                            )
                        }

                        // 2. 临床摘要卡
                        VStack(alignment: .leading, spacing: 8) {
                            HStack {
                                Text(item.record.recordType.label)
                                    .font(.caption.bold())
                                    .padding(.horizontal, 9)
                                    .padding(.vertical, 4)
                                    .background(Capsule().fill(Color.teal.opacity(0.14)))
                                    .foregroundStyle(.teal)
                                Spacer()
                                Text("检查日期：\(item.record.visitDate)")
                                    .font(.footnote)
                                    .foregroundStyle(.secondary)
                            }

                            if !item.record.hospitalName.isEmpty || !item.record.department.isEmpty {
                                Text(
                                    [item.record.hospitalName, item.record.department]
                                        .filter { !$0.isEmpty }
                                        .joined(separator: " · ")
                                )
                                .font(.title3.bold())
                            }

                            if !item.record.diagnosis.isEmpty {
                                Text("诊断结论：\(item.record.diagnosis)")
                                    .font(.subheadline.weight(.semibold))
                            }
                            if !item.record.summary.isEmpty {
                                Text("摘要/医嘱：\(item.record.summary)")
                                    .font(.footnote)
                                    .foregroundStyle(.secondary)
                            }
                        }
                        .padding(16)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .background(
                            RoundedRectangle(cornerRadius: 16, style: .continuous)
                                .fill(Color(.secondarySystemGroupedBackground))
                        )

                        // 3. 按分类聚合的结构化检验指标详情表
                        let grouped = Dictionary(grouping: item.labResults, by: { $0.category })
                        ForEach(grouped.keys.sorted(), id: \.self) { cat in
                            if let rows = grouped[cat] {
                                VStack(alignment: .leading, spacing: 10) {
                                    Text("\(cat) (\(rows.count))")
                                        .font(.headline)

                                    ForEach(rows) { lab in
                                        HStack {
                                            VStack(alignment: .leading, spacing: 2) {
                                                Text(lab.normalizedName)
                                                    .font(.subheadline.weight(.semibold))
                                                if !lab.refRangeText.isEmpty {
                                                    Text("参考范围: \(lab.refRangeText) \(lab.unit)")
                                                        .font(.caption2)
                                                        .foregroundStyle(.secondary)
                                                }
                                            }
                                            Spacer()
                                            VStack(alignment: .trailing, spacing: 2) {
                                                Text("\(lab.valueText) \(lab.unit)")
                                                    .font(.subheadline.bold())
                                                    .foregroundStyle(detailFlagColor(lab.abnormalFlag))
                                                Text(lab.abnormalFlag.label)
                                                    .font(.caption2.bold())
                                                    .foregroundStyle(detailFlagColor(lab.abnormalFlag))
                                            }
                                        }
                                        .padding(10)
                                        .background(
                                            RoundedRectangle(cornerRadius: 10, style: .continuous)
                                                .fill(
                                                    lab.abnormalFlag.isAbnormal
                                                    ? detailFlagColor(lab.abnormalFlag).opacity(0.08)
                                                    : Color(.tertiarySystemGroupedBackground)
                                                )
                                        )
                                    }
                                }
                                .padding(16)
                                .background(
                                    RoundedRectangle(cornerRadius: 16, style: .continuous)
                                        .fill(Color(.secondarySystemGroupedBackground))
                                )
                            }
                        }
                    }
                    .padding(16)
                }
                .background(Color(.systemGroupedBackground))
                .navigationTitle("病历详情")
                .navigationBarTitleDisplayMode(.inline)
                .toolbar {
                    ToolbarItemGroup(placement: .topBarTrailing) {
                        Button {
                            showingEditSheet = true
                        } label: {
                            Label("编辑", systemImage: "slider.horizontal.3")
                        }
                        Button(role: .destructive) {
                            showingDeleteConfirm = true
                        } label: {
                            Image(systemName: "trash")
                                .foregroundStyle(.red)
                        }
                    }
                }
                .sheet(isPresented: $showingEditSheet) {
                    RecordReviewView(
                        stagedFiles: nil,
                        previewImages: previewImages,
                        existingRecord: item
                    )
                }
                .alert("确认删除该份病历？", isPresented: $showingDeleteConfirm) {
                    Button("删除病历与原图", role: .destructive) {
                        Task {
                            await store.deleteMedicalRecord(item)
                            dismiss()
                        }
                    }
                    Button("取消", role: .cancel) {}
                } message: {
                    Text("删除后将同步移除本机 SQLite 中的结构化指标以及私有沙盒中的原件图像，不可恢复。")
                }
            } else {
                ContentUnavailableView("未找到该病历", systemImage: "doc.text.magnifyingglass")
            }
        }
    }

    private func detailFlagColor(_ flag: AbnormalFlag) -> Color {
        switch flag {
        case .normal: return .primary
        case .high, .abnormal: return .orange
        case .low: return .blue
        case .criticalHigh, .criticalLow: return .red
        }
    }
}
