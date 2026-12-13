import Foundation

enum ProfileOptions {
    static let genders = ["未指定", "男", "女", "其他"]
    static let bloodTypes = ["A型", "B型", "AB型", "O型", "Rh阴性", "未知"]
    static let allergies = ["青霉素", "头孢类", "磺胺类", "海鲜水产", "花生坚果", "乳糖不耐", "花粉", "尘螨"]
    static let conditions = ["轻度脂肪肝", "高尿酸血症", "血脂偏高", "高血压", "甲状腺结节", "慢性胃炎", "过敏性鼻炎"]
    static let family = ["高血压家族史", "2型糖尿病家族史", "冠心病家族史", "痛风/高尿酸史", "甲状腺疾病史"]

    static let sleep = ["作息规律", "经常熬夜", "轮班", "入睡困难", "容易早醒", "午睡"]
    static let diet = ["饮食均衡", "外卖较多", "偏素食", "偏咸", "常吃甜食", "常喝咖啡"]
    static let exerciseFrequency = ["很少运动", "每周1–2次", "每周3–5次", "每天运动"]
    static let exercise = exerciseFrequency + ["步行", "跑步", "力量训练"]
    static let smoking = ["不吸烟", "吸烟", "已戒烟"]
    static let alcohol = ["不饮酒", "偶尔饮酒", "经常饮酒"]
    static let pressure = ["压力较小", "中等压力", "压力较大"]
    static let stress = ["久坐办公", "经常站立", "体力劳动"] + pressure
    static let goals = ["改善睡眠", "管理体重", "规律运动", "改善饮食", "缓解压力", "跟踪体检指标"]
    static let symptoms = ["睡眠浅/早醒", "午后乏力", "头晕头痛", "心悸胸闷", "反酸胃胀", "关节酸痛"]
    static let bodyParts = ["头部", "颈肩", "咽喉", "胸部", "腹部", "腰背", "四肢", "关节", "全身"]
    static let durations = ["几分钟", "几小时", "1天", "2-3天", "约1周", "超过1周", "超过1个月"]
    static let frequencies = ["每日1次", "每日2次", "每日3次", "隔日1次", "每周1次", "按需"]
    static let supplements = ["维生素D3", "深海鱼油 Omega-3", "辅酶Q10", "甘氨酸镁", "复合维生素B"]
}

enum ProfileMeasurement: String {
    case birthYear = "出生年份"
    case height = "身高"
    case weight = "体重"

    var unit: String {
        switch self {
        case .birthYear: return "年"
        case .height: return "cm"
        case .weight: return "kg"
        }
    }

    var range: ClosedRange<Int> {
        switch self {
        case .birthYear: return 1900...Calendar(identifier: .gregorian).component(.year, from: Date())
        case .height: return 31...270
        case .weight: return 6...500
        }
    }

    func value(in profile: UserProfile) -> Double {
        switch self {
        case .birthYear: return Double(profile.birthYear)
        case .height: return profile.heightCm
        case .weight: return profile.weightKg
        }
    }

    func text(in profile: UserProfile) -> String {
        let number = value(in: profile)
        guard number > 0 else { return "" }
        let string = String(number)
        return string.hasSuffix(".0") ? String(string.dropLast(2)) : string
    }

    func parse(_ input: String) -> Double? {
        let text = input.trimmingCharacters(in: .whitespacesAndNewlines)
        if text.isEmpty { return 0 }
        if self == .birthYear {
            guard let year = Int(text), range.contains(year) else { return nil }
            return Double(year)
        }
        let decimal = text.replacingOccurrences(of: ",", with: ".").replacingOccurrences(of: "٫", with: ".")
        guard decimal.allSatisfy({ $0.isNumber || $0 == "." }),
              let number = Double(decimal), number.isFinite,
              number > Double(range.lowerBound - 1), number <= Double(range.upperBound) else { return nil }
        return number
    }
}

struct ProfileAIProvider {
    let name: String
    let api: LlmProtocol
    let baseURL: String
    let visionModel: String
    let textModel: String

    static let gemini = ProfileAIProvider(
        name: "Google Gemini", api: .geminiNative, baseURL: "https://generativelanguage.googleapis.com",
        visionModel: "gemini-2.5-flash", textModel: "gemini-2.5-flash"
    )
    static let openAI = ProfileAIProvider(
        name: "OpenAI GPT-4o", api: .openAICompat, baseURL: "https://api.openai.com/v1",
        visionModel: "gpt-4o", textModel: "gpt-4o"
    )
    static let presets: [ProfileAIProvider] = [
        gemini, openAI,
        ProfileAIProvider(
            name: "阿里百炼 Qwen-VL", api: .openAICompat,
            baseURL: "https://dashscope.aliyuncs.com/compatible-mode/v1",
            visionModel: "qwen-vl-max", textModel: "qwen-plus"
        ),
        ProfileAIProvider(
            name: "SiliconFlow 硅基流动", api: .openAICompat, baseURL: "https://api.siliconflow.cn/v1",
            visionModel: "Qwen/Qwen2.5-VL-72B-Instruct", textModel: "deepseek-ai/DeepSeek-V3"
        )
    ]

    func apply(to draft: inout AiPrivacyConfig) {
        if URL(string: baseURL)?.host != URL(string: draft.baseUrl)?.host { draft.apiKey = "" }
        draft.llmProtocol = api
        draft.baseUrl = baseURL
        draft.visionModel = visionModel
        draft.textModel = textModel
    }

    func matches(_ draft: AiPrivacyConfig) -> Bool {
        api == draft.llmProtocol && baseURL == draft.baseUrl
            && visionModel == draft.visionModel && textModel == draft.textModel
    }
}
