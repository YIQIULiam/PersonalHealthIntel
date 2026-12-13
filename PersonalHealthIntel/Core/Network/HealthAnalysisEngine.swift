import Foundation

/// AI 跨模态综合健康分析引擎（含高质量医学分析 System Prompt、JSON 容错解析、以及无网/无 Key 本地智能规则评估引擎）
enum HealthAnalysisEngine {

    static let comprehensiveReportSystemPrompt = """
    你是一位资深全科医学健康管理顾问、预防医学专家及运动营养师。请基于用户提供的【个人基础档案 + 历次异常检查指标变化 + 近期穿戴设备时间序列趋势 + 日常症状与在用药物补剂】进行跨模态综合评估。

    你必须严格遵守以下医疗安全与专业准则：
    1. 非诊断声明边界：提供循证健康分析与生活方式干预建议，严禁下达确定性临床诊断，严禁擅自指示患者停用或增减处方药剂量。
    2. 过敏源零容忍：在饮食与营养建议中，必须严格核查并避开用户档案中的【过敏史】条目。
    3. 跨模态关联深度：重点分析客观生理信号（如近 7-30 天 HRV 波动、静息心率抬升、深睡不足、运动量）与体检异常指标（如尿酸、血脂、血糖、甲功、肝酶、维生素D）及主观症状之间的潜在生理或生活方式关联（使用“可能与…存在关联”、“提示近期自主神经恢复欠佳可能加剧…”等严谨表述）。
    4. 若上下文中存在高危红旗指标或危险症状，必须在总览开头明确建议优先及时线下就医，并将 riskLevel 设为 "URGENT" 或 "HIGH"。

    请严格输出符合以下 Schema 的纯 JSON 对象（不要输出额外的前缀或解释）：
    {
      "riskLevel": "LOW 或 MODERATE 或 HIGH 或 URGENT",
      "overviewText": "1. 近期身体状态总览（150~260字，融合客观体检、穿戴趋势与主观感受给出清晰定性）",
      "abnormalItems": [
        {
          "indicator": "异常指标或关键风险项名称（如：血尿酸持续偏高 442->492 μmol/L）",
          "interpretation": "通俗准确的医学含义与长期风险解读",
          "wearableCorrelation": "与近期穿戴数据（HRV/静息心率/深睡/步数）或作息饮食/症状的跨模态关联推测"
        }
      ],
      "actionPlan": {
        "dietAdvice": ["具体可落地的饮食调整建议1（定量、明确食物类别，避开过敏源）", "建议2", "建议3"],
        "exercisePrescription": ["具体运动处方1（频次、时长、目标心率区间或强度）", "建议2"],
        "sleepAndRoutine": ["作息与恢复改善建议1（针对睡眠结构或HRV表现）", "建议2"],
        "followUpReminders": ["复查提醒1（建议复查周期、挂号科室及具体复查项目）", "提醒2"]
      },
      "doctorQuestions": [
        "下次线下就医时建议咨询医生的具体高价值问题1",
        "具体问题2",
        "具体问题3",
        "具体问题4"
      ]
    }
    """

    static let contextChatSystemPrompt = """
    你是用户的专属“个性化健康问答助手”。系统已在下方为你挂载了该用户保存在本机沙盒中的【个人基础档案、历次病历与化验指标、近期穿戴设备睡眠/心率/HRV趋势、以及近期症状与在用药物补剂】。

    回答规范：
    1. 紧密结合用户的真实个人数据作答（直接引用其具体的化验指标数值、检查日期、参考范围或近期睡眠/HRV均值），拒绝空泛套话。
    2. 结构清晰、温和专业：先直接回答核心疑问，再拆解可能的原因或数据关联，最后给出 2~3 条可执行的观察或生活建议。
    3. 严守医疗安全底线：所有建议不替代执业医师面诊，不擅自更改处方药方案；若用户描述急性危险症状（如胸痛、呼吸困难、晕厥、黑便、高热不退等），第一时间督促其立即线下急诊/门诊就医。
    4. 饮食或补剂建议必须严格避开用户档案中的过敏源。
    """

    static func generateAIReport(
        assembled: AssembledHealthContext,
        windowDays: Int,
        config: AiPrivacyConfig,
        llmClient: LlmClient
    ) async throws -> HealthReport {
        let userPrompt = """
        请基于以下用户的多源健康数据（时间窗口：近 \(windowDays) 天），生成结构化四段式综合健康分析报告 JSON：

        \(assembled.contextText)
        """

        let rawReply = try await llmClient.complete(
            config: config,
            systemPrompt: comprehensiveReportSystemPrompt,
            userPrompt: userPrompt,
            images: [],
            jsonMode: true
        )

        return try parseReportJSON(
            rawReply: rawReply,
            assembled: assembled,
            windowDays: windowDays,
            modelUsed: config.textModel
        )
    }

    static func parseReportJSON(
        rawReply: String,
        assembled: AssembledHealthContext,
        windowDays: Int,
        modelUsed: String
    ) throws -> HealthReport {
        let clean = extractJSONObject(from: rawReply)
        guard let data = clean.data(using: .utf8),
              let root = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else {
            throw ExtractionError.invalidJsonPayload("评估报告未返回合法 JSON")
        }

        var riskLevel = ((root["riskLevel"] as? String) ?? "MODERATE").uppercased()
        if !assembled.redFlags.isEmpty {
            riskLevel = "URGENT"
        } else if !["LOW", "MODERATE", "HIGH", "URGENT"].contains(riskLevel) {
            riskLevel = "MODERATE"
        }

        let overview = (root["overviewText"] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines)
            ?? "已完成近期多源健康数据综合评估，请重点关注下方异常指标解读与个性化行动建议。"

        var abnormalItems: [AbnormalCorrelationItem] = []
        if let arr = root["abnormalItems"] as? [[String: Any]] {
            for item in arr {
                let ind = (item["indicator"] as? String) ?? "关注指标"
                let interp = (item["interpretation"] as? String) ?? ""
                let corr = (item["wearableCorrelation"] as? String) ?? ""
                if !interp.isEmpty || !corr.isEmpty {
                    abnormalItems.append(
                        AbnormalCorrelationItem(
                            indicator: ind,
                            interpretation: interp,
                            wearableCorrelation: corr
                        )
                    )
                }
            }
        }

        var plan = ActionPlanPayload()
        if let planObj = root["actionPlan"] as? [String: Any] {
            plan.dietAdvice = stringArray(planObj["dietAdvice"])
            plan.exercisePrescription = stringArray(planObj["exercisePrescription"])
            plan.sleepAndRoutine = stringArray(planObj["sleepAndRoutine"])
            plan.followUpReminders = stringArray(planObj["followUpReminders"])
        }

        let questions = stringArray(root["doctorQuestions"])

        return HealthReport(
            windowDays: windowDays,
            riskLevel: riskLevel,
            hasRedFlags: !assembled.redFlags.isEmpty,
            redFlags: assembled.redFlags,
            overviewText: overview,
            abnormalItems: abnormalItems,
            actionPlan: plan,
            doctorQuestions: questions,
            contextMetaSummary: assembled.metaSummary,
            modelUsed: modelUsed,
            privacyRedacted: assembled.privacyRedacted
        )
    }

    // MARK: - Helpers

    private static func extractJSONObject(from raw: String) -> String {
        var text = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        if text.hasPrefix("```") {
            if let nl = text.firstIndex(of: "\n") {
                text = String(text[text.index(after: nl)...])
            }
            if let endFence = text.range(of: "```", options: .backwards) {
                text = String(text[..<endFence.lowerBound])
            }
        }
        if let start = text.firstIndex(of: "{"),
           let end = text.lastIndex(of: "}") {
            return String(text[start...end])
        }
        return text
    }

    private static func stringArray(_ any: Any?) -> [String] {
        if let arr = any as? [String] {
            return arr.map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }.filter { !$0.isEmpty }
        }
        if let arr = any as? [Any] {
            return arr.compactMap { ($0 as? String)?.trimmingCharacters(in: .whitespacesAndNewlines) }.filter { !$0.isEmpty }
        }
        return []
    }
}
