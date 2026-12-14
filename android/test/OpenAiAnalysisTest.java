package com.health.personalintel;

import org.json.JSONObject;

/** Standalone contract tests for Android's built-in org.json. Never opens a connection. */
public final class OpenAiAnalysisTest {
    private static void reject(String data) throws Exception {
        try { OpenAiAnalysis.answer(new JSONObject(data)); }
        catch(OpenAiAnalysis.Failure expected){return;}
        throw new AssertionError("Expected rejection");
    }

    public static void main(String[] args) throws Exception {
        String summary="合成趋势摘要";
        JSONObject body=OpenAiAnalysis.body(summary);
        if (!"gpt-6.3-astra".equals(body.getString("model"))
                || !"medium".equals(body.getJSONObject("reasoning").getString("effort"))
                || body.getBoolean("store") || !body.getString("input").equals(summary)
                || body.has("tools") || body.has("previous_response_id")) throw new AssertionError();
        String output="{\"status\":\"completed\",\"output\":[{\"type\":\"reasoning\"},"
            +"{\"type\":\"message\",\"role\":\"assistant\",\"content\":["
            +"{\"type\":\"output_text\",\"text\":\"趋势\"},{\"type\":\"output_text\",\"text\":\"缺测\"}]}]}";
        if(!"趋势\n缺测".equals(OpenAiAnalysis.answer(new JSONObject(output)))) throw new AssertionError();
        reject(output.replace("completed","incomplete"));
        reject(output.replace("assistant","user"));
        reject(output.replace("output_text","refusal"));
        reject("{\"status\":\"completed\",\"output\":[]}");
        if(!OpenAiAnalysis.error(401).contains("密钥") || !OpenAiAnalysis.error(429).contains("额度"))
            throw new AssertionError("Missing error guidance");

        // Multimodal OCR contract & JSON normalization tests
        JSONObject ocrReq = OpenAiAnalysis.ocrBody(java.util.Arrays.asList("QUJD", "REVG"), "2026-12-14");
        if (!"gpt-6.3-astra".equals(ocrReq.getString("model")) || ocrReq.getBoolean("store"))
            throw new AssertionError("Invalid OCR request meta");
        org.json.JSONArray content = ocrReq.getJSONArray("input").getJSONObject(0).getJSONArray("content");
        if (content.length() != 3 || !"input_image".equals(content.getJSONObject(1).getString("type")))
            throw new AssertionError("Missing multimodal input_image parts");

        String rawOcr = "```json\n{\"date\":\"2026/12/10\",\"kind\":\"门诊病历\",\"hospital\":\"测试医院\",\"department\":\"内科\","
            + "\"diagnosis\":\"高尿酸血症\",\"notes\":\"多饮水\",\"labs\":[{\"name\":\"尿酸\",\"value\":\"490↑\",\"unit\":\"μmol/L\",\"ref\":\"208-428\",\"flag\":\"HIGH\"}],"
            + "\"meds\":[{\"name\":\"碳酸氢钠片\",\"dose\":\"0.5g\",\"frequency\":\"每日三次\"}]}\n```";
        JSONObject parsed = OpenAiAnalysis.parseOcrJson(rawOcr, "2026-12-14");
        if (!"2026-12-10".equals(parsed.getString("date"))
                || !"偏高".equals(parsed.getJSONArray("labs").getJSONObject(0).getString("flag"))
                || !"碳酸氢钠片".equals(parsed.getJSONArray("meds").getJSONObject(0).getString("name")))
            throw new AssertionError("OCR JSON normalization failed: " + parsed);

        JSONObject futureParsed = OpenAiAnalysis.parseOcrJson("{\"date\":\"2099-01-01\",\"kind\":\"未知\",\"labs\":[],\"meds\":[]}", "2026-12-14");
        if (!futureParsed.getString("date").isEmpty() || !futureParsed.getString("kind").isEmpty())
            throw new AssertionError("Future date or invalid kind must be rejected");

        JSONObject batch2 = OpenAiAnalysis.parseOcrJson(
            "{\"date\":\"\",\"kind\":\"检验单\",\"hospital\":\"\",\"department\":\"\",\"diagnosis\":\"血脂轻度偏高\",\"notes\":\"建议复查\","
            + "\"labs\":[{\"name\":\"尿酸\",\"value\":\"490↑\",\"unit\":\"μmol/L\",\"ref\":\"208-428\",\"flag\":\"HIGH\"},"
            + "{\"name\":\"低密度脂蛋白\",\"value\":\"3.65\",\"unit\":\"mmol/L\",\"ref\":\"<3.37\",\"flag\":\"偏高\"}],\"meds\":[]}",
            "2026-12-14"
        );
        JSONObject merged = OpenAiAnalysis.mergeOcrResults(java.util.Arrays.asList(parsed, batch2));
        if (!"2026-12-10".equals(merged.getString("date"))
                || !"门诊病历".equals(merged.getString("kind"))
                || merged.getJSONArray("labs").length() != 2
                || !merged.getString("diagnosis").contains("血脂轻度偏高"))
            throw new AssertionError("Batch OCR merge failed: " + merged);

        // Multi-provider Config & Chat Completions fallback contract tests
        OpenAiAnalysis.Config legacyCfg = OpenAiAnalysis.Config.parse("sk-legacy1234567890");
        if (!"sk-legacy1234567890".equals(legacyCfg.apiKey)
                || !legacyCfg.isOfficialOpenAi()
                || !"gpt-6.3-astra".equals(legacyCfg.model))
            throw new AssertionError("Legacy plaintext key parsing failed");

        OpenAiAnalysis.Config dashCfg = OpenAiAnalysis.Config.parse(
            new OpenAiAnalysis.Config("sk-dash1234567890", "https://dashscope.aliyuncs.com/compatible-mode/v1", "qwen-vl-max").serialize());
        if (dashCfg.isOfficialOpenAi() || !"qwen-vl-max".equals(dashCfg.model))
            throw new AssertionError("Custom provider config roundtrip failed");

        JSONObject chatReq = OpenAiAnalysis.chatBody("sys", "user text", java.util.Arrays.asList("QUJD"), "qwen-vl-max");
        if (!"qwen-vl-max".equals(chatReq.getString("model"))
                || chatReq.getJSONArray("messages").length() != 2)
            throw new AssertionError("Chat completions body invalid");

        String chatResp = "{\"choices\":[{\"message\":{\"content\":\"分析完成\"}}]}";
        if (!"分析完成".equals(OpenAiAnalysis.chatAnswer(new JSONObject(chatResp))))
            throw new AssertionError("Chat completions answer parsing failed");

        System.out.println("OpenAiAnalysisTest passed");
    }
}
