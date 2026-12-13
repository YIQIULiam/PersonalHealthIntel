import Foundation

/// 本地 PII 隐私敏感信息脱敏过滤器（在发送文本上下文至外部大模型前自动替换敏感标识）
enum PrivacySanitizer {

    static func sanitize(
        text: String,
        profile: UserProfile,
        knownHospitals: [String] = [],
        knownDoctors: [String] = []
    ) -> String {
        guard !text.isEmpty else { return text }
        var output = text

        // 1. 替换用户档案中登记的真实姓名
        let realName = profile.realName.trimmingCharacters(in: .whitespacesAndNewlines)
        if realName.count >= 2 {
            output = output.replacingOccurrences(of: realName, with: "[患者本人]")
        }

        // 2. 替换已知具体医院名称与医生姓名
        for hospital in knownHospitals where hospital.trimmingCharacters(in: .whitespaces).count >= 3 {
            output = output.replacingOccurrences(of: hospital, with: "[某医疗机构]")
        }
        for doctor in knownDoctors where doctor.trimmingCharacters(in: .whitespaces).count >= 2 {
            output = output.replacingOccurrences(of: doctor, with: "[接诊医生]")
        }

        // 3. 18位或15位中国居民身份证号
        output = replaceRegex(
            in: output,
            pattern: #"(?<!\d)\d{6}(?:(?:18|19|20)\d{2}(?:0[1-9]|1[0-2])(?:0[1-9]|[12]\d|3[01])\d{3}[\dXx]|\d{2}(?:0[1-9]|1[0-2])(?:0[1-9]|[12]\d|3[01])\d{3})(?!\d)"#,
            replacement: "[身份证号已脱敏]"
        )

        // 4. 中国大陆 11 位手机号码
        output = replaceRegex(
            in: output,
            pattern: #"(?<!\d)1[3-9]\d{9}(?!\d)"#,
            replacement: "[手机号已脱敏]"
        )

        // 5. 门诊号 / 住院号 / 病历号 / 就诊卡号 / 标本条码号
        output = replaceRegex(
            in: output,
            pattern: #"(?:门诊号|住院号|病历号|体检号|就诊卡号|卡号|条码号|样本号)\s*[:：]?\s*[A-Za-z0-9\-]{5,24}"#,
            replacement: "[就诊编号已脱敏]"
        )

        // 6. 通用医院/体检机构抬头正则匹配
        output = replaceRegex(
            in: output,
            pattern: #"[\u4e00-\u9fa5]{2,12}(?:大学附属[\u4e00-\u9fa5]{1,10})?(?:人民医院|中心医院|第一医院|第二医院|第三医院|中医院|妇幼保健院|总医院|医院|体检中心|门诊部)"#,
            replacement: "[某医疗机构]"
        )

        return output
    }

    private static func replaceRegex(in source: String, pattern: String, replacement: String) -> String {
        guard let regex = try? NSRegularExpression(pattern: pattern) else { return source }
        let range = NSRange(source.startIndex..<source.endIndex, in: source)
        return regex.stringByReplacingMatches(in: source, range: range, withTemplate: replacement)
    }
}
