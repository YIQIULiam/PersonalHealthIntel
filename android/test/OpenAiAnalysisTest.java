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
        System.out.println("OpenAiAnalysisTest passed");
    }
}
