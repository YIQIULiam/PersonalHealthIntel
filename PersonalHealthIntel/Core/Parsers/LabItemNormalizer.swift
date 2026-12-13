import Foundation

/// 常见医疗检验指标跨医院同义词标准化词典与参考区间/异常标记推算器
/// 目的：让不同医院打印的“血尿酸”、“尿酸(UA)”、“Uric Acid”统一归并为“尿酸”，从而在看板上连成连续折线图。
enum LabItemNormalizer {

    private struct Rule {
        let normalizedName: String
        let category: String
        let aliases: [String]
    }

    private static let rules: [Rule] = [
        // 肾功能与尿酸代谢
        Rule(normalizedName: "尿酸", category: "肾功能/代谢", aliases: ["尿酸", "血尿酸", "ua", "uricacid", "尿酸(ua)"]),
        Rule(normalizedName: "血肌酐", category: "肾功能/代谢", aliases: ["肌酐", "血肌酐", "cr", "crea", "血清肌酐"]),
        Rule(normalizedName: "尿素氮", category: "肾功能/代谢", aliases: ["尿素", "尿素氮", "bun", "urea"]),
        Rule(normalizedName: "肾小球滤过率(eGFR)", category: "肾功能/代谢", aliases: ["egfr", "估算肾小球滤过率", "肾小球滤过率"]),

        // 血糖代谢
        Rule(normalizedName: "空腹血糖", category: "血糖代谢", aliases: ["空腹血糖", "葡萄糖", "血糖", "glu", "fpg", "血清葡萄糖"]),
        Rule(normalizedName: "糖化血红蛋白", category: "血糖代谢", aliases: ["糖化血红蛋白", "hba1c", "ghb"]),
        Rule(normalizedName: "空腹胰岛素", category: "血糖代谢", aliases: ["空腹胰岛素", "胰岛素", "ins"]),

        // 血脂四项
        Rule(normalizedName: "总胆固醇", category: "血脂", aliases: ["总胆固醇", "胆固醇", "tc", "chol", "tcho"]),
        Rule(normalizedName: "甘油三酯", category: "血脂", aliases: ["甘油三酯", "三酰甘油", "tg"]),
        Rule(normalizedName: "低密度脂蛋白(LDL-C)", category: "血脂", aliases: ["低密度脂蛋白胆固醇", "低密度脂蛋白", "ldl-c", "ldlc", "ldl"]),
        Rule(normalizedName: "高密度脂蛋白(HDL-C)", category: "血脂", aliases: ["高密度脂蛋白胆固醇", "高密度脂蛋白", "hdl-c", "hdlc", "hdl"]),

        // 肝功能
        Rule(normalizedName: "谷丙转氨酶(ALT)", category: "肝功能", aliases: ["丙氨酸氨基转移酶", "谷丙转氨酶", "alt", "gpt"]),
        Rule(normalizedName: "谷草转氨酶(AST)", category: "肝功能", aliases: ["天门冬氨酸氨基转移酶", "天冬氨酸氨基转移酶", "谷草转氨酶", "ast", "got"]),
        Rule(normalizedName: "谷氨酰转肽酶(GGT)", category: "肝功能", aliases: ["γ-谷氨酰转移酶", "谷氨酰转肽酶", "γ-谷氨酰基转移酶", "ggt", "γ-gt"]),
        Rule(normalizedName: "碱性磷酸酶(ALP)", category: "肝功能", aliases: ["碱性磷酸酶", "alp"]),
        Rule(normalizedName: "总胆红素", category: "肝功能", aliases: ["总胆红素", "tbil", "tbili"]),
        Rule(normalizedName: "直接胆红素", category: "肝功能", aliases: ["直接胆红素", "结合胆红素", "dbil"]),
        Rule(normalizedName: "白蛋白", category: "肝功能", aliases: ["白蛋白", "血清白蛋白", "alb"]),

        // 甲状腺功能
        Rule(normalizedName: "促甲状腺激素(TSH)", category: "甲状腺功能", aliases: ["促甲状腺激素", "超敏促甲状腺激素", "tsh", "ustsh"]),
        Rule(normalizedName: "游离甲状腺素(FT4)", category: "甲状腺功能", aliases: ["游离甲状腺素", "血清游离甲状腺素", "ft4"]),
        Rule(normalizedName: "游离三碘甲腺原氨酸(FT3)", category: "甲状腺功能", aliases: ["游离三碘甲状腺原氨酸", "游离三碘甲腺原氨酸", "ft3"]),
        Rule(normalizedName: "甲功过氧化物酶抗体(TPOAb)", category: "甲状腺功能", aliases: ["抗甲状腺过氧化物酶抗体", "甲状腺过氧化物酶抗体", "tpoab", "a-tpo"]),

        // 血常规
        Rule(normalizedName: "白细胞计数(WBC)", category: "血常规", aliases: ["白细胞计数", "白细胞", "wbc"]),
        Rule(normalizedName: "红细胞计数(RBC)", category: "血常规", aliases: ["红细胞计数", "红细胞", "rbc"]),
        Rule(normalizedName: "血红蛋白(HGB)", category: "血常规", aliases: ["血红蛋白", "血红蛋白浓度", "hgb", "hb"]),
        Rule(normalizedName: "血小板计数(PLT)", category: "血常规", aliases: ["血小板计数", "血小板", "plt"]),
        Rule(normalizedName: "中性粒细胞百分比", category: "血常规", aliases: ["中性粒细胞百分比", "中性粒细胞比率", "neut%"]),
        Rule(normalizedName: "淋巴细胞百分比", category: "血常规", aliases: ["淋巴细胞百分比", "淋巴细胞比率", "lymph%"]),

        // 炎症、电解质与维生素
        Rule(normalizedName: "C反应蛋白(CRP)", category: "炎症/免疫", aliases: ["超敏c反应蛋白", "c反应蛋白", "c-反应蛋白", "crp", "hscrp"]),
        Rule(normalizedName: "同型半胱氨酸", category: "心血管风险", aliases: ["同型半胱氨酸", "血同型半胱氨酸", "hcy"]),
        Rule(normalizedName: "25-羟维生素D", category: "营养与微量元素", aliases: ["25-羟基维生素d", "25-羟维生素d", "总25-羟基维生素d", "维生素d"]),
        Rule(normalizedName: "血清铁蛋白", category: "营养与微量元素", aliases: ["血清铁蛋白", "铁蛋白", "fer"]),
        Rule(normalizedName: "血钾", category: "电解质", aliases: ["钾", "血清钾", "血钾", "k", "k+"]),
        Rule(normalizedName: "血钠", category: "电解质", aliases: ["钠", "血清钠", "血钠", "na", "na+"])
    ]

    static var options: [String] { rules.map(\.normalizedName) }

    /// 标准化指标名与分类
    static func normalize(rawName: String, rawCategory: String = "") -> (normalizedName: String, category: String) {
        let cleaned = rawName
            .trimmingCharacters(in: .whitespacesAndNewlines)
        let compactKey = cleaned
            .lowercased()
            .replacingOccurrences(of: "（", with: "(")
            .replacingOccurrences(of: "）", with: ")")
            .replacingOccurrences(of: " ", with: "")

        // 1. 精确别名或括号前主名匹配
        let basePart = compactKey.components(separatedBy: "(").first ?? compactKey
        for rule in rules {
            if rule.normalizedName == cleaned || rule.aliases.contains(compactKey) || rule.aliases.contains(basePart) {
                return (rule.normalizedName, rawCategory.isEmpty ? rule.category : rawCategory)
            }
        }

        // 2. 包含关键词匹配（限长度>=2的中文别名）
        for rule in rules {
            for alias in rule.aliases where alias.count >= 2 && alias.unicodeScalars.contains(where: { $0.value > 127 }) {
                if compactKey.contains(alias) {
                    return (rule.normalizedName, rawCategory.isEmpty ? rule.category : rawCategory)
                }
            }
        }

        return (cleaned.isEmpty ? "未命名指标" : cleaned, rawCategory.isEmpty ? "常规检验" : rawCategory)
    }

    /// 从结果文本中尝试提取纯数值（如 "468.5 ↑" -> 468.5；"阴性(-)" -> nil）
    static func parseNumericValue(from text: String) -> Double? {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        if trimmed.contains("阴性") || trimmed.contains("阳性") || trimmed == "-" || trimmed == "+" {
            return nil
        }
        let cleaned = trimmed
            .replacingOccurrences(of: "↑", with: "")
            .replacingOccurrences(of: "↓", with: "")
            .replacingOccurrences(of: "H", with: "")
            .replacingOccurrences(of: "L", with: "")
            .replacingOccurrences(of: ",", with: "")
            .trimmingCharacters(in: .whitespacesAndNewlines)

        if let direct = Double(cleaned) {
            return direct
        }

        let pattern = #"[-+]?\d+(?:\.\d+)?"#
        if let range = cleaned.range(of: pattern, options: .regularExpression),
           !cleaned.hasPrefix("<"), !cleaned.hasPrefix(">") {
            return Double(cleaned[range])
        }
        return nil
    }

    /// 解析参考范围原文，支持 "208 - 428", "3.9~6.1", "< 5.2", "≤1.7", "> 1.04"
    static func parseReferenceRange(_ text: String) -> (low: Double?, high: Double?) {
        let s = text
            .replacingOccurrences(of: "～", with: "~")
            .replacingOccurrences(of: "—", with: "-")
            .replacingOccurrences(of: "–", with: "-")
            .trimmingCharacters(in: .whitespacesAndNewlines)

        if s.isEmpty { return (nil, nil) }

        // 小于上限型: <5.2 或 <=5.2 或 ≤5.2
        if s.hasPrefix("<") || s.hasPrefix("≤") {
            let numStr = s.drop(while: { "<≤= ".contains($0) })
            if let high = Double(numStr) {
                return (0.0, high)
            }
        }

        // 大于下限型: >1.04 或 >=1.04 或 ≥1.04
        if s.hasPrefix(">") || s.hasPrefix("≥") {
            let numStr = s.drop(while: { ">≥= ".contains($0) })
            if let low = Double(numStr) {
                return (low, nil)
            }
        }

        // 区间型: a - b 或 a ~ b
        let numberPattern = #"[-+]?\d+(?:\.\d+)?"#
        guard let regex = try? NSRegularExpression(pattern: numberPattern) else {
            return (nil, nil)
        }
        let nsRange = NSRange(s.startIndex..<s.endIndex, in: s)
        let matches = regex.matches(in: s, range: nsRange)
        if matches.count >= 2,
           let r1 = Range(matches[0].range, in: s),
           let r2 = Range(matches[1].range, in: s),
           let v1 = Double(s[r1]),
           let v2 = Double(s[r2]) {
            return (min(v1, v2), max(v1, v2))
        }
        return (nil, nil)
    }

    /// 结合定量数值、参考上下限、原始文本与医学危急值阈值综合判定异常标记
    static func evaluateAbnormalFlag(
        normalizedName: String,
        valueNumeric: Double?,
        valueText: String,
        refLow: Double?,
        refHigh: Double?,
        unit: String = "",
        hintedFlag: AbnormalFlag? = nil
    ) -> AbnormalFlag {
        // 1. 常见临床危急值硬阈值预检
        if let val = valueNumeric {
            let unitKey = unit.lowercased().replacingOccurrences(of: " ", with: "")
            if hintedFlag == .criticalHigh || hintedFlag == .criticalLow { return hintedFlag ?? .abnormal }
            if normalizedName == "空腹血糖" && unitKey == "mmol/l" {
                if val >= 16.7 { return .criticalHigh }
                if val <= 2.8 { return .criticalLow }
            } else if normalizedName == "血钾" && unitKey == "mmol/l" {
                if val >= 6.0 { return .criticalHigh }
                if val <= 2.8 { return .criticalLow }
            } else if normalizedName == "血红蛋白(HGB)" && unitKey == "g/l" && val > 0 && val < 70 {
                return .criticalLow
            } else if normalizedName == "血小板计数(PLT)" && ["10^9/l", "×10^9/l", "10⁹/l"].contains(unitKey) && val > 0 && val < 50 {
                return .criticalLow
            }

            if let high = refHigh, val > high {
                return .high
            }
            if let low = refLow, val < low {
                return .low
            }
            if refLow != nil || refHigh != nil {
                return .normal
            }
        }

        // 2. 定性检验或无参考区间时依据原单箭头/阴阳关键字判定
        if valueText.contains("↑") { return .high }
        if valueText.contains("↓") { return .low }
        if valueText.contains("强阳性") || valueText.contains("阳性(+)") || valueText == "阳性" {
            return .abnormal
        }

        return hintedFlag ?? .normal
    }

    /// 对单条 LabResult 进行一键标准化与异常校核
    static func enrich(_ draft: LabResult) -> LabResult {
        var item = draft
        let (normName, category) = normalize(rawName: item.itemName, rawCategory: item.category)
        item.normalizedName = normName
        item.category = category

        if item.valueNumeric == nil {
            item.valueNumeric = parseNumericValue(from: item.valueText)
        }

        if item.refLow == nil && item.refHigh == nil && !item.refRangeText.isEmpty {
            let bounds = parseReferenceRange(item.refRangeText)
            item.refLow = bounds.low
            item.refHigh = bounds.high
        } else if item.refRangeText.isEmpty {
            if let l = item.refLow, let h = item.refHigh {
                item.refRangeText = "\(cleanNumber(l)) - \(cleanNumber(h))"
            } else if let h = item.refHigh {
                item.refRangeText = "< \(cleanNumber(h))"
            } else if let l = item.refLow {
                item.refRangeText = "> \(cleanNumber(l))"
            }
        }

        item.abnormalFlag = evaluateAbnormalFlag(
            normalizedName: item.normalizedName,
            valueNumeric: item.valueNumeric,
            valueText: item.valueText,
            refLow: item.refLow,
            refHigh: item.refHigh,
            unit: item.unit,
            hintedFlag: item.abnormalFlag
        )
        return item
    }

    private static func cleanNumber(_ val: Double) -> String {
        if val.truncatingRemainder(dividingBy: 1) == 0 {
            return String(format: "%.0f", val)
        }
        return String(val)
    }
}
