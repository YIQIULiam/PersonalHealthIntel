import SwiftUI
import UIKit

/// 病历/检查单“AI 提取 + 原图对照 + 人工逐项核对与编辑”入库工作台
struct RecordReviewView: View {
    @EnvironmentObject private var store: HealthStore
    @Environment(\.dismiss) private var dismiss

    let stagedFiles: StagedRecordFiles?
    let previewImages: [UIImage]
    let existingRecord: MedicalRecordWithLabs?

    @State private var draftRecord: MedicalRecord
    @State private var draftLabs: [LabResult]

    @State private var isExtracting: Bool = false
    @State private var extractionError: String? = nil
    @State private var expandImagePreview: Bool = true
    @State private var editingLabIndex: Int? = nil
    @State private var showingNewLabSheet: Bool = false
    @State private var askBeforeUpload = false
    @State private var saving = false

    init(
        stagedFiles: StagedRecordFiles? = nil,
        previewImages: [UIImage] = [],
        existingRecord: MedicalRecordWithLabs? = nil
    ) {
        self.stagedFiles = stagedFiles
        self.previewImages = previewImages
        self.existingRecord = existingRecord

        if let existingRecord {
            _draftRecord = State(initialValue: existingRecord.record)
            _draftLabs = State(initialValue: existingRecord.labResults)
        } else {
            let initRec = MedicalRecord(
                id: 0,
                recordType: .lab,
                visitDate: MedicalRecordExtractor.todayDateString(),
                localFileRelativePath: stagedFiles?.originalRelativePath ?? "",
                previewImageRelativePaths: stagedFiles?.previewRelativePaths ?? [],
                mimeType: stagedFiles?.mimeType ?? "MANUAL",
                status: "PENDING_REVIEW"
            )
            _draftRecord = State(initialValue: initRec)
            _draftLabs = State(initialValue: [])
        }
    }

    var body: some View {
        NavigationStack {
            VStack(spacing: 0) {
                ScrollView {
                    VStack(spacing: 14) {
                        MedicalDisclaimerBanner(compact: true)

                        // 1. 原件双指缩放对照区
                        if !previewImages.isEmpty {
                            originalPreviewSection
                        } else if existingRecord == nil {
                            manualEntryTipBanner
                        }

                        // 2. AI 提取加载状态或错误提示
                        if isExtracting {
                            extractingProgressCard
                        } else if let err = extractionError {
                            extractionErrorCard(err)
                        }

                        // 3. 人工核对提示条
                        reviewInstructionBanner

                        // 4. 就诊/检查基础元数据核对卡
                        basicMetadataSection

                        // 5. 结构化检验指标逐项核对与增删改列表
                        labResultsEditorSection
                    }
                    .padding(16)
                }

                // 底部固定“确认无误并入库”操作栏
                VStack(spacing: 6) {
                    Divider()
                    Button {
                        saving = true
                        Task {
                            let ok = await store.saveConfirmedRecord(
                                record: draftRecord,
                                labs: draftLabs
                            )
                            saving = false
                            if ok {
                                dismiss()
                            }
                        }
                    } label: {
                        Label(
                            existingRecord == nil
                            ? "人工核对无误，确认入库 (\(draftLabs.count) 项指标)"
                            : "保存修改 (\(draftLabs.count) 项指标)",
                            systemImage: "checkmark.seal.fill"
                        )
                        .font(.headline)
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 12)
                    }
                    .buttonStyle(.borderedProminent)
                    .tint(.teal)
                    .disabled(isExtracting || saving || !canSave)
                    .padding(.horizontal, 16)
                    .padding(.bottom, 8)
                }
                .background(Color(.systemBackground))
            }
            .background(Color(.systemGroupedBackground))
            .navigationTitle(existingRecord == nil ? "人工核对与编辑" : "编辑病历与指标")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("取消") {
                        if let stagedFiles { RecordFileManager.discard(stagedFiles) }
                        dismiss()
                    }
                    .disabled(saving || isExtracting)
                }
            }
            .interactiveDismissDisabled(stagedFiles != nil || saving || isExtracting)
            .confirmationDialog("要发送预览图片吗？", isPresented: $askBeforeUpload, titleVisibility: .visible) {
                Button("发送图片并识别") { Task { await runVisionExtraction() } }
                Button("取消", role: .cancel) {}
            } message: {
                let host = URL(string: store.aiConfig.baseUrl)?.host ?? "已配置的模型服务"
                Text("将向 \(host) 发送 \(previewImages.count) 张预览图片。文字脱敏无法遮住图中信息，请核对打码。识别结果会替换当前草稿。")
            }
            .sheet(isPresented: $showingNewLabSheet) {
                LabResultItemEditorSheet(
                    initialItem: LabResult(
                        category: "常规检验",
                        itemName: "",
                        normalizedName: "",
                        valueText: "",
                        testDate: draftRecord.visitDate
                    ),
                    isNew: true
                ) { created in
                    draftLabs.append(created)
                }
            }
            .sheet(
                isPresented: Binding(
                    get: { editingLabIndex != nil },
                    set: { if !$0 { editingLabIndex = nil } }
                )
            ) {
                if let idx = editingLabIndex, draftLabs.indices.contains(idx) {
                    LabResultItemEditorSheet(
                        initialItem: draftLabs[idx],
                        isNew: false
                    ) { updated in
                        draftLabs[idx] = updated
                    }
                }
            }
        }
    }

    private var canSave: Bool {
        let hasContent = !draftRecord.localFileRelativePath.isEmpty || !draftLabs.isEmpty ||
            [draftRecord.hospitalName, draftRecord.diagnosis, draftRecord.summary, draftRecord.chiefComplaint]
                .contains { !$0.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }
        return hasContent && HealthDay.date(draftRecord.visitDate) != nil && draftRecord.visitDate <= HealthDay.key()
    }

    // MARK: - Subviews

    private var originalPreviewSection: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Label("原件对照检视（支持双指缩放）", systemImage: "doc.viewfinder")
                    .font(.subheadline.bold())
                Spacer()
                Button(expandImagePreview ? "收起原图" : "展开原图") {
                    withAnimation { expandImagePreview.toggle() }
                }
                .font(.caption.weight(.semibold))
            }

            if expandImagePreview {
                ZoomableRecordImageView(images: previewImages, height: 240)
            }

            if stagedFiles != nil && store.aiConfig.isConfigured {
                Button { askBeforeUpload = true } label: {
                    Label(draftLabs.isEmpty ? "使用 AI 识别图片" : "重新识别", systemImage: "sparkles")
                        .frame(maxWidth: .infinity, minHeight: 32)
                }
                .buttonStyle(.bordered)
                .disabled(isExtracting || saving)
            } else if stagedFiles != nil {
                Text("可以直接保存原件。需要 AI 识别时，请先在档案中配置模型。")
                    .font(.caption).foregroundStyle(.secondary)
            }
        }
        .profileCard()
    }

    private var manualEntryTipBanner: some View {
        Text("先选单据类型，再添加检验指标或填写摘要。请以原单为准。")
            .font(.subheadline)
            .profileCard()
    }

    private var extractingProgressCard: some View {
        HStack(spacing: 12) {
            ProgressView()
            VStack(alignment: .leading, spacing: 2) {
                Text("正在通过多模态大模型识别医疗单据…")
                    .font(.subheadline.bold())
                Text("自动提取诊断摘要、检验数值、参考范围并执行指标标准化")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            Spacer()
        }
        .padding(14)
        .background(
            RoundedRectangle(cornerRadius: 14, style: .continuous)
                .fill(Color.teal.opacity(0.12))
        )
    }

    private func extractionErrorCard(_ message: String) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 6) {
                Image(systemName: "exclamationmark.circle.fill")
                    .foregroundStyle(.orange)
                Text("智能提取提示")
                    .font(.subheadline.bold())
            }
            Text(message)
                .font(.caption)
                .foregroundStyle(.secondary)
        }
        .padding(14)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(
            RoundedRectangle(cornerRadius: 14, style: .continuous)
                .fill(Color.orange.opacity(0.12))
        )
    }

    private var reviewInstructionBanner: some View {
        HStack(spacing: 8) {
            Image(systemName: "checkmark.shield.fill")
                .foregroundStyle(.teal)
            Text("请对照原图核对以下提取内容。点击任意指标可修正数值、小数点或异常标记，确认无误后再入库。")
                .font(.caption)
                .foregroundStyle(.secondary)
            Spacer(minLength: 0)
        }
        .padding(12)
        .background(
            RoundedRectangle(cornerRadius: 12, style: .continuous)
                .fill(Color.teal.opacity(0.08))
        )
    }

    private var basicMetadataSection: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("1. 就诊与单据基本信息")
                .font(.headline)

            VStack(alignment: .leading, spacing: 6) {
                Text("单据类型")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 8) {
                        ForEach(MedicalRecordType.allCases, id: \.self) { item in
                            Button {
                                draftRecord.recordType = item
                            } label: {
                                Text(item.label)
                                    .font(.caption.weight(.semibold))
                                    .padding(.horizontal, 12)
                                    .padding(.vertical, 6)
                                    .background(
                                        Capsule().fill(
                                            draftRecord.recordType == item
                                            ? Color.teal
                                            : Color.secondary.opacity(0.14)
                                        )
                                    )
                                    .foregroundStyle(draftRecord.recordType == item ? .white : .primary)
                            }
                            .buttonStyle(.plain)
                        }
                    }
                }
            }

            HealthDayPicker(title: "检查日期", key: $draftRecord.visitDate)
            ProfileChoiceField(title: "科室", value: $draftRecord.department,
                               options: ["体检中心", "内科", "外科", "眼科", "口腔科", "全科", "皮肤科", "儿科"])
            let hospitals = Array(Set(store.records.map(\.record.hospitalName).filter { !$0.isEmpty })).sorted()
            if !hospitals.isEmpty {
                ProfileChoiceGrid(options: Array(hospitals.prefix(6)),
                                  isSelected: { $0 == draftRecord.hospitalName }) {
                    draftRecord.hospitalName = $0
                }
            }
            fieldBox("医院或体检机构名称（可留空脱敏）", text: $draftRecord.hospitalName, placeholder: "如：市第一人民医院")
            fieldBox("核心诊断结论", text: $draftRecord.diagnosis, placeholder: "如：高尿酸血症、轻度脂肪肝")
            fieldBox("病历摘要 / 医嘱建议", text: $draftRecord.summary, placeholder: "单据关键结论或医嘱记录…")
        }
        .padding(16)
        .background(
            RoundedRectangle(cornerRadius: 16, style: .continuous)
                .fill(Color(.secondarySystemGroupedBackground))
        )
    }

    private var labResultsEditorSection: some View {
        let abnormalCount = draftLabs.filter { $0.abnormalFlag.isAbnormal }.count

        return VStack(alignment: .leading, spacing: 12) {
            HStack {
                VStack(alignment: .leading, spacing: 2) {
                    Text("2. 结构化检验指标核对 (\(draftLabs.count) 项)")
                        .font(.headline)
                    Text(abnormalCount > 0 ? "检测到 \(abnormalCount) 项异常指标，已标色高亮" : "当前无异常标记指标")
                        .font(.caption)
                        .foregroundStyle(abnormalCount > 0 ? .red : .secondary)
                }
                Spacer()
                Button {
                    showingNewLabSheet = true
                } label: {
                    Label("新增指标", systemImage: "plus")
                        .font(.caption.bold())
                }
                .buttonStyle(.borderedProminent)
                .tint(.teal)
            }

            if draftLabs.isEmpty {
                Text("暂未提取到结构化指标（如为纯文字门诊病历可直接保存，或点击右上角“+ 新增指标”手动补录）。")
                    .font(.footnote)
                    .foregroundStyle(.secondary)
                    .padding(.vertical, 8)
            } else {
                ForEach(Array(draftLabs.enumerated()), id: \.offset) { idx, item in
                    Button {
                        editingLabIndex = idx
                    } label: {
                        HStack(alignment: .center, spacing: 10) {
                            VStack(alignment: .leading, spacing: 4) {
                                HStack(spacing: 6) {
                                    Text(item.itemName)
                                        .font(.subheadline.bold())
                                        .foregroundStyle(.primary)
                                    if item.normalizedName != item.itemName {
                                        Text("归一: \(item.normalizedName)")
                                            .font(.caption2)
                                            .padding(.horizontal, 6)
                                            .padding(.vertical, 2)
                                            .background(Capsule().fill(Color.teal.opacity(0.12)))
                                            .foregroundStyle(.teal)
                                    }
                                }

                                HStack(spacing: 8) {
                                    Text("结果: \(item.valueText) \(item.unit)")
                                        .font(.footnote.weight(.semibold))
                                        .foregroundStyle(flagColor(item.abnormalFlag))

                                    if !item.refRangeText.isEmpty {
                                        Text("参考: \(item.refRangeText)")
                                            .font(.caption)
                                            .foregroundStyle(.secondary)
                                    }
                                }

                                if !item.notes.isEmpty {
                                    Text("提示: \(item.notes)")
                                        .font(.caption2)
                                        .foregroundStyle(.orange)
                                }
                            }

                            Spacer()

                            Text(item.abnormalFlag.label)
                                .font(.caption2.bold())
                                .padding(.horizontal, 8)
                                .padding(.vertical, 4)
                                .background(
                                    Capsule().fill(flagColor(item.abnormalFlag).opacity(0.14))
                                )
                                .foregroundStyle(flagColor(item.abnormalFlag))

                            Button(role: .destructive) {
                                draftLabs.remove(at: idx)
                            } label: {
                                Image(systemName: "trash")
                                    .font(.caption)
                                    .foregroundStyle(.red)
                                    .padding(6)
                            }
                            .buttonStyle(.plain)
                        }
                        .padding(12)
                        .background(
                            RoundedRectangle(cornerRadius: 12, style: .continuous)
                                .fill(
                                    item.abnormalFlag.isAbnormal
                                    ? flagColor(item.abnormalFlag).opacity(0.06)
                                    : Color(.tertiarySystemGroupedBackground)
                                )
                        )
                        .overlay(
                            RoundedRectangle(cornerRadius: 12, style: .continuous)
                                .stroke(
                                    item.abnormalFlag.isAbnormal
                                    ? flagColor(item.abnormalFlag).opacity(0.35)
                                    : Color.clear,
                                    lineWidth: 1
                                )
                        )
                    }
                    .buttonStyle(.plain)
                }
            }
        }
        .padding(16)
        .background(
            RoundedRectangle(cornerRadius: 16, style: .continuous)
                .fill(Color(.secondarySystemGroupedBackground))
        )
    }

    private func fieldBox(_ title: String, text: Binding<String>, placeholder: String) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(title)
                .font(.caption)
                .foregroundStyle(.secondary)
            TextField(placeholder, text: text)
                .textFieldStyle(.roundedBorder)
        }
    }

    private func flagColor(_ flag: AbnormalFlag) -> Color {
        switch flag {
        case .normal: return .green
        case .high, .abnormal: return .orange
        case .low: return .blue
        case .criticalHigh, .criticalLow: return .red
        }
    }

    private func runVisionExtraction() async {
        guard let stagedFiles else { return }
        isExtracting = true
        extractionError = nil
        do {
            let extracted = try await MedicalRecordExtractor.extractFromImages(
                images: previewImages,
                stagedFiles: stagedFiles,
                aiConfig: store.aiConfig,
                profile: store.profile,
                llmClient: store.llmClient
            )
            draftRecord = extracted.record
            draftLabs = extracted.labResults
        } catch {
            extractionError = "\(error.localizedDescription)\n仍可保存原件或按原单补充指标。"
        }
        isExtracting = false
    }
}

// MARK: - 单项检验指标精细编辑弹窗

private struct LabResultItemEditorSheet: View {
    @Environment(\.dismiss) private var dismiss

    let initialItem: LabResult
    let isNew: Bool
    let onSave: (LabResult) -> Void

    @State private var itemName: String
    @State private var category: String
    @State private var valueText: String
    @State private var unit: String
    @State private var refRangeText: String
    @State private var refLowText: String
    @State private var refHighText: String
    @State private var abnormalFlag: AbnormalFlag
    @State private var autoCalculateFlag: Bool = true
    @State private var notes: String

    private let categoryPresets = ["常规检验", "电解质", "炎症/免疫", "心血管风险", "血常规", "肝功能", "肾功能/代谢", "血脂", "血糖代谢", "甲状腺功能", "营养与微量元素", "尿常规", "其他"]

    init(initialItem: LabResult, isNew: Bool, onSave: @escaping (LabResult) -> Void) {
        self.initialItem = initialItem
        self.isNew = isNew
        self.onSave = onSave
        _itemName = State(initialValue: initialItem.itemName)
        _category = State(initialValue: initialItem.category)
        _valueText = State(initialValue: initialItem.valueText)
        _unit = State(initialValue: initialItem.unit)
        _refRangeText = State(initialValue: initialItem.refRangeText)
        _refLowText = State(initialValue: initialItem.refLow.map { String($0) } ?? "")
        _refHighText = State(initialValue: initialItem.refHigh.map { String($0) } ?? "")
        _abnormalFlag = State(initialValue: initialItem.abnormalFlag)
        _notes = State(initialValue: initialItem.notes)
    }

    var body: some View {
        NavigationStack {
            Form {
                Section("指标名称与分类") {
                    Menu("从常用指标中选择") {
                        ForEach(LabItemNormalizer.options, id: \.self) { name in
                            Button(name) {
                                itemName = name
                                category = LabItemNormalizer.normalize(rawName: name).category
                            }
                        }
                    }
                    TextField("指标名称（可自定义）", text: $itemName)
                    if !itemName.trimmingCharacters(in: .whitespaces).isEmpty {
                        let norm = LabItemNormalizer.normalize(rawName: itemName)
                        Text("自动归并标准名：\(norm.normalizedName)（\(norm.category)）")
                            .font(.caption)
                            .foregroundStyle(.teal)
                    }
                    Picker("检验分类", selection: $category) {
                        ForEach(categoryPresets, id: \.self) { Text($0).tag($0) }
                    }
                }

                Section("检测数值与参考范围") {
                    HStack {
                        TextField("检测结果（如 486.0 或 阴性）", text: $valueText)
                        TextField("单位（如 μmol/L）", text: $unit)
                            .frame(width: 115)
                    }

                    ProfileChoiceGrid(options: ["mmol/L", "μmol/L", "mg/dL", "g/L", "U/L", "%"],
                                      isSelected: { $0 == unit }) { unit = $0 }
                    TextField("参考范围原文（如 208 - 428 或 < 3.37）", text: $refRangeText)
                        .onChange(of: refRangeText) { _, newText in
                            let parsed = LabItemNormalizer.parseReferenceRange(newText)
                            refLowText = parsed.low.map { String($0) } ?? ""
                            refHighText = parsed.high.map { String($0) } ?? ""
                        }

                    HStack {
                        TextField("参考下限(选填)", text: $refLowText)
                            .keyboardType(.decimalPad)
                        TextField("参考上限(选填)", text: $refHighText)
                            .keyboardType(.decimalPad)
                    }
                }

                Section("异常状态判定") {
                    Toggle("根据数值与参考上下限自动计算异常标记", isOn: $autoCalculateFlag)
                    if !autoCalculateFlag {
                        Picker("手动指定状态", selection: $abnormalFlag) {
                            ForEach(AbnormalFlag.allCases, id: \.self) {
                                Text($0.label).tag($0)
                            }
                        }
                    }
                    TextField("备注说明（选填）", text: $notes)
                }
            }
            .navigationTitle(isNew ? "新增检验指标" : "修正检验指标")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("取消") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("确定") {
                        let parsedNum = LabItemNormalizer.parseNumericValue(from: valueText)
                        let low = Double(refLowText)
                        let high = Double(refHighText)
                        var draft = LabResult(
                            id: initialItem.id,
                            medicalRecordId: initialItem.medicalRecordId,
                            category: category,
                            itemName: itemName.trimmingCharacters(in: .whitespacesAndNewlines),
                            normalizedName: itemName.trimmingCharacters(in: .whitespacesAndNewlines),
                            valueNumeric: parsedNum,
                            valueText: valueText.trimmingCharacters(in: .whitespacesAndNewlines),
                            unit: unit.trimmingCharacters(in: .whitespacesAndNewlines),
                            refLow: low,
                            refHigh: high,
                            refRangeText: refRangeText.trimmingCharacters(in: .whitespacesAndNewlines),
                            abnormalFlag: autoCalculateFlag ? .normal : abnormalFlag,
                            testDate: initialItem.testDate,
                            notes: notes.trimmingCharacters(in: .whitespacesAndNewlines)
                        )
                        var enriched = LabItemNormalizer.enrich(draft)
                        if !autoCalculateFlag {
                            enriched.abnormalFlag = abnormalFlag
                        }
                        draft = enriched
                        onSave(draft)
                        dismiss()
                    }
                    .disabled(
                        itemName.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ||
                        valueText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
                    )
                }
            }
        }
    }
}
