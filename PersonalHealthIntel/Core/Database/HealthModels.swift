import Foundation

// MARK: - 1. 个人基础档案模型

struct UserProfile: Codable, Equatable, Sendable {
    var id: Int = 1
    var nickname: String = "我的健康档案"
    var realName: String = ""
    var birthYear: Int = 0
    var gender: String = "未指定"
    var bloodType: String = "未知"
    var heightCm: Double = 0
    var weightKg: Double = 0
    var allergies: [String] = []
    var chronicConditions: [String] = []
    var familyHistory: [String] = []
    var sleepHabit: String = ""
    var dietHabit: String = ""
    var exerciseHabit: String = ""
    var smokingAlcohol: String = ""
    var occupationStress: String = ""
    var healthGoals: String = ""
    var updatedAt: TimeInterval = Date().timeIntervalSince1970

    var age: Int {
        guard birthYear > 0 else { return 0 }
        let currentYear = Calendar.current.component(.year, from: Date())
        return max(0, min(120, currentYear - birthYear))
    }

    var bmi: Double {
        guard heightCm > 30, weightKg > 5 else { return 0 }
        let hMeters = heightCm / 100.0
        let raw = weightKg / (hMeters * hMeters)
        return (raw * 10).rounded() / 10.0
    }

    var summary: String {
        var fields: [String] = []
        if !gender.isEmpty && gender != "未指定" { fields.append(gender) }
        if birthYear > 0 { fields.append("\(age) 岁") }
        if heightCm > 0 { fields.append(String(format: "%.1f cm", heightCm)) }
        if weightKg > 0 { fields.append(String(format: "%.1f kg", weightKg)) }
        if bmi > 0 { fields.append(String(format: "BMI %.1f", bmi)) }
        return fields.isEmpty ? "基础信息待补充" : fields.joined(separator: " · ")
    }

    /// 中国成人 BMI 分类标准 (WS/T 428)
    var bmiStatus: String {
        guard bmi > 0 else { return "待完善" }
        guard age >= 18 else { return "仅显示数值" }
        switch bmi {
        case ..<0.1: return "待完善"
        case ..<18.5: return "偏瘦"
        case ..<24.0: return "正常"
        case ..<28.0: return "超重"
        default: return "肥胖"
        }
    }
}

// MARK: - 2. 医疗病历与结构化检验指标模型

enum MedicalRecordType: String, CaseIterable, Codable, Sendable {
    case outpatient = "OUTPATIENT"
    case physicalExam = "PHYSICAL_EXAM"
    case lab = "LAB"
    case imaging = "IMAGING"
    case prescription = "PRESCRIPTION"

    var label: String {
        switch self {
        case .outpatient: return "门诊病历"
        case .physicalExam: return "体检报告"
        case .lab: return "检验化验单"
        case .imaging: return "影像检查"
        case .prescription: return "处方用药单"
        }
    }
}

enum AbnormalFlag: String, CaseIterable, Codable, Sendable {
    case normal = "NORMAL"
    case high = "HIGH"
    case low = "LOW"
    case criticalHigh = "CRITICAL_HIGH"
    case criticalLow = "CRITICAL_LOW"
    case abnormal = "ABNORMAL"

    var label: String {
        switch self {
        case .normal: return "正常"
        case .high: return "偏高 ↑"
        case .low: return "偏低 ↓"
        case .criticalHigh: return "危急偏高 ↑↑"
        case .criticalLow: return "危急偏低 ↓↓"
        case .abnormal: return "异常"
        }
    }

    var isAbnormal: Bool {
        self != .normal
    }
}

struct MedicalRecord: Identifiable, Codable, Equatable, Sendable {
    var id: Int64 = 0
    var recordType: MedicalRecordType = .lab
    var visitDate: String // YYYY-MM-DD
    var hospitalName: String = ""
    var department: String = ""
    var doctorName: String = ""
    var chiefComplaint: String = ""
    var diagnosis: String = ""
    var summary: String = ""
    var localFileRelativePath: String = ""
    var previewImageRelativePaths: [String] = []
    var mimeType: String = "IMAGE" // IMAGE | PDF | MANUAL
    var status: String = "CONFIRMED" // PENDING_REVIEW | CONFIRMED
    var createdAt: TimeInterval = Date().timeIntervalSince1970
}

struct LabResult: Identifiable, Codable, Equatable, Sendable {
    var id: Int64 = 0
    var medicalRecordId: Int64 = 0
    var category: String = "常规检验"
    var itemName: String
    var normalizedName: String
    var valueNumeric: Double? = nil
    var valueText: String
    var unit: String = ""
    var refLow: Double? = nil
    var refHigh: Double? = nil
    var refRangeText: String = ""
    var abnormalFlag: AbnormalFlag = .normal
    var seriesKey: String {
        let unit = unit.trimmingCharacters(in: .whitespacesAndNewlines)
        return unit.isEmpty ? normalizedName : "\(normalizedName) · \(unit)"
    }

    var testDate: String // YYYY-MM-DD
    var notes: String = ""
}

struct MedicalRecordWithLabs: Identifiable, Equatable, Sendable {
    var record: MedicalRecord
    var labResults: [LabResult]

    var id: Int64 { record.id }
    var abnormalCount: Int { labResults.filter { $0.abnormalFlag.isAbnormal }.count }
}

// MARK: - 3. 穿戴设备按日聚合指标模型

struct WearableMetric: Identifiable, Codable, Equatable, Sendable {
    var date: String // YYYY-MM-DD 主键
    var source: String = "APPLE_HEALTH" // APPLE_HEALTH | CSV_IMPORT | JSON_IMPORT | MANUAL
    var restingHeartRate: Double? = nil
    var avgHeartRate: Double? = nil
    var maxHeartRate: Double? = nil
    var minHeartRate: Double? = nil
    var hrvMs: Double? = nil
    var sleepTotalMins: Int? = nil
    var deepSleepMins: Int? = nil
    var remSleepMins: Int? = nil
    var lightSleepMins: Int? = nil
    var awakeMins: Int? = nil
    var spo2Avg: Double? = nil
    var spo2Min: Double? = nil
    var steps: Int? = nil
    var activeCalories: Double? = nil
    var exerciseMins: Int? = nil
    var updatedAt: TimeInterval = Date().timeIntervalSince1970

    var id: String { date }

    var deepSleepRatioPercent: Double? {
        guard let total = sleepTotalMins, let deep = deepSleepMins, total > 0 else { return nil }
        return ((Double(deep) / Double(total)) * 1000.0).rounded() / 10.0
    }
}

// MARK: - 4. 日常症状与用药/补剂模型

struct SymptomLog: Identifiable, Codable, Equatable, Sendable {
    var id: Int64 = 0
    var loggedDate: String // YYYY-MM-DD
    var symptomName: String
    var bodyPart: String = ""
    var severity: Int = 3 // 1...10
    var duration: String = ""
    var notes: String = ""
    var createdAt: TimeInterval = Date().timeIntervalSince1970
}

enum MedicationCategory: String, CaseIterable, Codable, Sendable {
    case prescription = "PRESCRIPTION"
    case otc = "OTC"
    case supplement = "SUPPLEMENT"

    var label: String {
        switch self {
        case .prescription: return "处方药"
        case .otc: return "OTC非处方"
        case .supplement: return "营养补剂"
        }
    }
}

struct MedicationRecord: Identifiable, Codable, Equatable, Sendable {
    var id: Int64 = 0
    var name: String
    var category: MedicationCategory = .supplement
    var dosage: String = ""
    var frequency: String = "每日1次"
    var startDate: String = ""
    var endDate: String = ""
    var isActive: Bool = true
    var purpose: String = ""
    var createdAt: TimeInterval = Date().timeIntervalSince1970
}

// MARK: - 5. AI 健康评估报告与上下文问答模型

struct AbnormalCorrelationItem: Codable, Equatable, Sendable, Identifiable {
    var id: String { indicator }
    var indicator: String
    var interpretation: String
    var wearableCorrelation: String
}

struct ActionPlanPayload: Codable, Equatable, Sendable {
    var dietAdvice: [String] = []
    var exercisePrescription: [String] = []
    var sleepAndRoutine: [String] = []
    var followUpReminders: [String] = []
}

struct HealthReport: Identifiable, Codable, Equatable, Sendable {
    var id: Int64 = 0
    var createdAt: TimeInterval = Date().timeIntervalSince1970
    var windowDays: Int = 30
    var riskLevel: String = "LOW" // LOW | MODERATE | HIGH | URGENT
    var hasRedFlags: Bool = false
    var redFlags: [String] = []
    var overviewText: String
    var abnormalItems: [AbnormalCorrelationItem] = []
    var actionPlan: ActionPlanPayload = ActionPlanPayload()
    var doctorQuestions: [String] = []
    var contextMetaSummary: String = ""
    var modelUsed: String = ""
    var privacyRedacted: Bool = true
}

struct ChatSession: Identifiable, Codable, Equatable, Sendable {
    var id: Int64 = 0
    var title: String
    var updatedAt: TimeInterval = Date().timeIntervalSince1970
}

struct ChatMessage: Identifiable, Codable, Equatable, Sendable {
    var id: Int64 = 0
    var sessionId: Int64
    var role: String // USER | ASSISTANT
    var content: String
    var createdAt: TimeInterval = Date().timeIntervalSince1970
}
