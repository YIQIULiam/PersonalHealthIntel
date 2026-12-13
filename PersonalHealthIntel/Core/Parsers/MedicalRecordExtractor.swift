import Foundation
import UIKit

struct ExtractedRecordDraft: Sendable {
    var record: MedicalRecord
    var labResults: [LabResult]
}

enum ExtractionError: LocalizedError {
    case invalidJsonPayload(String)

    var errorDescription: String? {
        switch self {
        case .invalidJsonPayload(let detail):
            return "无法解析模型返回的结构化数据：\(detail)"
        }
    }
}

/// 多模态病历与检查单结构化提取引擎（调用 Vision LLM 并强制 Schema 校验与指标标准化）
enum MedicalRecordExtractor {

    private static let visionSystemPrompt = """
    你是一位严谨的医疗检验单与病历结构化提取专家。请仔细识别用户上传的医疗检查单、体检报告或门诊病历图片，严格输出符合以下结构的纯 JSON 对象（不要包含任何 Markdown 代码块以外的解释文字）：

    {
      "recordType": "LAB 或 PHYSICAL_EXAM 或 OUTPATIENT 或 IMAGING 或 PRESCRIPTION",
      "visitDate": "YYYY-MM-DD（若单据无年份请结合当前年份合理补全，无法识别填今日日期）",
      "hospitalName": "医院或体检机构名称（若被打码遮挡则留空字符串）",
      "department": "就诊或送检科室",
      "doctorName": "医生或审核人姓名（若被遮挡则留空）",
      "chiefComplaint": "主诉或临床症状摘要（化验单无此项则留空）",
      "diagnosis": "临床诊断或核心体检结论摘要",
      "summary": "医嘱建议、影像结论或整张单据的客观概括（100字以内）",
      "labResults": [
        {
          "category": "检验分类（如：血常规、肝功能、肾功能/代谢、血脂、血糖代谢、甲状腺功能、尿常规、其他）",
          "itemName": "化验单上的项目原始名称（如：尿酸(UA)）",
          "valueText": "结果原始文本（如：486.0 或 阴性(-)）",
          "valueNumeric": 486.0,
          "unit": "单位（如：μmol/L，无单位则留空字符串）",
          "refRangeText": "参考区间原文（如：208 - 428）",
          "refLow": 208.0,
          "refHigh": 428.0,
          "abnormalFlag": "NORMAL 或 HIGH 或 LOW 或 CRITICAL_HIGH 或 CRITICAL_LOW 或 ABNORMAL",
          "notes": "备注（可选，通常留空字符串）"
        }
      ]
    }

    严格要求：
    1. 逐行完整提取图片中所有可辨认的检验指标，切勿遗漏带上下箭头（↑/↓/H/L）的异常项！
    2. 定性结果（如阴性/阳性）的 valueNumeric 填 null，refLow 与 refHigh 无数值时填 null。
    3. 严禁编造图片中不存在的数值；字迹模糊难以100%确认的字段请在 notes 中标注“字迹模糊请人工核对”。
    """

    static func extractFromImages(
        images: [UIImage],
        stagedFiles: StagedRecordFiles,
        aiConfig: AiPrivacyConfig,
        profile: UserProfile,
        llmClient: LlmClient
    ) async throws -> ExtractedRecordDraft {
        let payloads = try images.prefix(4).map { try RecordFileManager.encodeForVisionLLM($0) }

        let privacyInstruction = aiConfig.enablePrivacyRedaction
            ? "注意：用户已开启隐私脱敏保护，请在输出 JSON 时将 hospitalName 置为空字符串或“[医疗机构已脱敏]”，doctorName 置为空字符串，不要在 summary 中出现患者真实姓名或身份证号。"
            : "请如实提取单据抬头中的医院、科室与日期信息。"

        let today = todayDateString()
        let userPrompt = "当前参考日期：\(today)。请识别上传的医疗单据并输出严格 JSON。\n\(privacyInstruction)"

        let rawReply = try await llmClient.complete(
            config: aiConfig,
            systemPrompt: visionSystemPrompt,
            userPrompt: userPrompt,
            images: payloads,
            jsonMode: true
        )

        return try parseExtractionJSON(
            rawReply: rawReply,
            stagedFiles: stagedFiles,
            privacyRedactionOn: aiConfig.enablePrivacyRedaction,
            profile: profile
        )
    }

    /// 容错解析大模型输出的 JSON，并逐项运行指标标准化与参考范围高低复核
    static func parseExtractionJSON(
        rawReply: String,
        stagedFiles: StagedRecordFiles,
        privacyRedactionOn: Bool,
        profile: UserProfile
    ) throws -> ExtractedRecordDraft {
        let cleanedJson = extractJSONObjectSubstring(from: rawReply)
        guard let data = cleanedJson.data(using: .utf8),
              let root = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else {
            throw ExtractionError.invalidJsonPayload("模型未返回合法 JSON 结构")
        }

        let typeRaw = (root["recordType"] as? String)?.uppercased() ?? "LAB"
        let recordType = MedicalRecordType(rawValue: typeRaw) ?? .lab
        let visitDate = normalizeDateString(root["visitDate"] as? String)

        var hospital = stringValue(root["hospitalName"])
        var doctor = stringValue(root["doctorName"])
        var chiefComplaint = stringValue(root["chiefComplaint"])
        var diagnosis = stringValue(root["diagnosis"])
        var summary = stringValue(root["summary"])

        if privacyRedactionOn {
            hospital = hospital.isEmpty ? "" : PrivacySanitizer.sanitize(text: hospital, profile: profile)
            doctor = ""
            chiefComplaint = PrivacySanitizer.sanitize(text: chiefComplaint, profile: profile)
            diagnosis = PrivacySanitizer.sanitize(text: diagnosis, profile: profile)
            summary = PrivacySanitizer.sanitize(text: summary, profile: profile)
        }

        let record = MedicalRecord(
            id: 0,
            recordType: recordType,
            visitDate: visitDate,
            hospitalName: hospital,
            department: stringValue(root["department"]),
            doctorName: doctor,
            chiefComplaint: chiefComplaint,
            diagnosis: diagnosis,
            summary: summary,
            localFileRelativePath: stagedFiles.originalRelativePath,
            previewImageRelativePaths: stagedFiles.previewRelativePaths,
            mimeType: stagedFiles.mimeType,
            status: "PENDING_REVIEW"
        )

        var parsedLabs: [LabResult] = []
        if let rawLabs = root["labResults"] as? [[String: Any]] {
            for obj in rawLabs {
                let itemName = stringValue(obj["itemName"])
                if itemName.isEmpty { continue }

                let valNum = doubleValue(obj["valueNumeric"])
                var valText = stringValue(obj["valueText"])
                if valText.isEmpty, let valNum {
                    valText = String(valNum)
                }

                let flagStr = stringValue(obj["abnormalFlag"]).uppercased()
                let hintedFlag = AbnormalFlag(rawValue: flagStr)

                let rawLab = LabResult(
                    id: 0,
                    medicalRecordId: 0,
                    category: stringValue(obj["category"]),
                    itemName: itemName,
                    normalizedName: itemName,
                    valueNumeric: valNum,
                    valueText: valText,
                    unit: stringValue(obj["unit"]),
                    refLow: doubleValue(obj["refLow"]),
                    refHigh: doubleValue(obj["refHigh"]),
                    refRangeText: stringValue(obj["refRangeText"]),
                    abnormalFlag: hintedFlag ?? .normal,
                    testDate: visitDate,
                    notes: stringValue(obj["notes"])
                )
                parsedLabs.append(LabItemNormalizer.enrich(rawLab))
            }
        }

        return ExtractedRecordDraft(record: record, labResults: parsedLabs)
    }

    // MARK: - Helpers

    private static func extractJSONObjectSubstring(from raw: String) -> String {
        var text = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        if text.hasPrefix("```") {
            if let firstNewline = text.firstIndex(of: "\n") {
                text = String(text[text.index(after: firstNewline)...])
            }
            if let closingFence = text.range(of: "```", options: .backwards) {
                text = String(text[..<closingFence.lowerBound])
            }
        }
        if let firstBrace = text.firstIndex(of: "{"),
           let lastBrace = text.lastIndex(of: "}") {
            return String(text[firstBrace...lastBrace])
        }
        return text
    }

    private static func stringValue(_ any: Any?) -> String {
        if let s = any as? String {
            return s.trimmingCharacters(in: .whitespacesAndNewlines)
        }
        if let n = any as? NSNumber {
            return n.stringValue
        }
        return ""
    }

    private static func doubleValue(_ any: Any?) -> Double? {
        if let d = any as? Double { return d }
        if let i = any as? Int { return Double(i) }
        if let n = any as? NSNumber { return n.doubleValue }
        if let s = any as? String {
            return LabItemNormalizer.parseNumericValue(from: s)
        }
        return nil
    }

    private static func normalizeDateString(_ raw: String?) -> String {
        guard let raw = raw?.trimmingCharacters(in: .whitespacesAndNewlines), !raw.isEmpty else {
            return todayDateString()
        }
        let replaced = raw
            .replacingOccurrences(of: "年", with: "-")
            .replacingOccurrences(of: "月", with: "-")
            .replacingOccurrences(of: "日", with: "")
            .replacingOccurrences(of: "/", with: "-")
            .replacingOccurrences(of: ".", with: "-")

        let parts = replaced.prefix(10).split(separator: "-")
        if parts.count == 3,
           let y = Int(parts[0]), (1950...2100).contains(y),
           let m = Int(parts[1]), (1...12).contains(m),
           let d = Int(parts[2]), (1...31).contains(d) {
            return String(format: "%04d-%02d-%02d", y, m, d)
        }
        return todayDateString()
    }

    static func todayDateString() -> String {
        let f = DateFormatter()
        f.dateFormat = "yyyy-MM-dd"
        return f.string(from: Date())
    }
}
