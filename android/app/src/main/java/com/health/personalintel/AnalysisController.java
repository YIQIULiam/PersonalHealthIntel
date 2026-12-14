package com.health.personalintel;

import android.app.AlertDialog;
import android.text.*;
import android.view.*;
import android.widget.*;
import java.util.*;
import java.util.concurrent.*;

/** Secrets only enter a secure native dialog. WebView sees a status, never the key. */
final class AnalysisController {
    private final MainActivity app;
    private final Vault vault;
    private final ExecutorService network = Executors.newSingleThreadExecutor();
    private volatile OpenAiAnalysis.Config sessionConfig;
    private volatile OpenAiAnalysis job;
    private AlertDialog dialog;

    private static final String[][] PRESETS = {
        {"OpenAI 官方（自动降级 gpt-4o）", "https://api.openai.com/v1", "gpt-6.3-astra"},
        {"阿里百炼 DashScope（国内直连）", "https://dashscope.aliyuncs.com/compatible-mode/v1", "qwen-vl-max"},
        {"硅基流动 SiliconFlow（国内直连）", "https://api.siliconflow.cn/v1", "Qwen/Qwen2.5-VL-72B-Instruct"},
        {"自定义 OpenAI 兼容 HTTPS 接口", "", ""}
    };

    AnalysisController(MainActivity app, Vault vault) {
        this.app = app;
        this.vault = vault;
    }

    private OpenAiAnalysis.Config config() {
        if (sessionConfig != null) return sessionConfig;
        try { return OpenAiAnalysis.Config.parse(vault.loadApiKey()); }
        catch (Exception ignored) { return null; }
    }

    String status() {
        OpenAiAnalysis.Config cfg = config();
        if (cfg == null) return "未设置";
        String tag = sessionConfig != null ? "仅本次" : "已加密保存";
        return tag + " · " + cfg.model;
    }

    void setup() {
        if (dialog != null || app.isDestroyed() || job != null) return;
        OpenAiAnalysis.Config existing = config();

        ScrollView scroll = new ScrollView(app);
        LinearLayout panel = new LinearLayout(app);
        panel.setOrientation(LinearLayout.VERTICAL);
        int pad = (int) (20 * app.getResources().getDisplayMetrics().density);
        panel.setPadding(pad, pad / 2, pad, 0);
        scroll.addView(panel);

        TextView presetLabel = new TextView(app);
        presetLabel.setText("服务商预设（国内无代理推荐选阿里百炼或硅基流动）");
        panel.addView(presetLabel);

        Spinner spinner = new Spinner(app);
        String[] labels = new String[PRESETS.length];
        for (int i = 0; i < PRESETS.length; i++) labels[i] = PRESETS[i][0];
        spinner.setAdapter(new ArrayAdapter<>(app, android.R.layout.simple_spinner_dropdown_item, labels));
        panel.addView(spinner);

        EditText urlInput = new EditText(app);
        urlInput.setHint("HTTPS Base URL（如 https://api.openai.com/v1）");
        urlInput.setSingleLine(true);
        urlInput.setInputType(InputType.TYPE_CLASS_TEXT | InputType.TYPE_TEXT_VARIATION_URI);
        urlInput.setText(existing != null ? existing.baseUrl : OpenAiAnalysis.DEFAULT_BASE_URL);
        panel.addView(urlInput);

        EditText modelInput = new EditText(app);
        modelInput.setHint("模型名（如 gpt-4o / qwen-vl-max）");
        modelInput.setSingleLine(true);
        modelInput.setText(existing != null ? existing.model : OpenAiAnalysis.MODEL);
        panel.addView(modelInput);

        EditText keyInput = new EditText(app);
        keyInput.setHint(existing != null ? "留空保持当前密钥，或粘贴新 API Key" : "粘贴你的 API Key");
        keyInput.setInputType(InputType.TYPE_CLASS_TEXT | InputType.TYPE_TEXT_VARIATION_PASSWORD | InputType.TYPE_TEXT_FLAG_NO_SUGGESTIONS);
        keyInput.setSingleLine(true);
        keyInput.setSaveEnabled(false);
        keyInput.setImportantForAutofill(View.IMPORTANT_FOR_AUTOFILL_NO);
        keyInput.setImeOptions(android.view.inputmethod.EditorInfo.IME_FLAG_NO_PERSONALIZED_LEARNING);
        panel.addView(keyInput);

        CheckBox remember = new CheckBox(app);
        remember.setText("在这台手机上加密保存");
        remember.setChecked(existing != null && sessionConfig == null);
        panel.addView(remember);

        // Pre-select matching preset
        int initIdx = 3;
        if (existing != null) {
            for (int i = 0; i < 3; i++) {
                if (existing.baseUrl.equals(PRESETS[i][1])) { initIdx = i; break; }
            }
        } else {
            initIdx = 0;
        }
        final int[] lastSelected = {initIdx};
        spinner.setSelection(initIdx, false);
        spinner.setOnItemSelectedListener(new AdapterView.OnItemSelectedListener() {
            @Override public void onItemSelected(AdapterView<?> parent, View view, int pos, long id) {
                if (pos == lastSelected[0]) return;
                lastSelected[0] = pos;
                if (!PRESETS[pos][1].isEmpty()) {
                    urlInput.setText(PRESETS[pos][1]);
                    modelInput.setText(PRESETS[pos][2]);
                }
            }
            @Override public void onNothingSelected(AdapterView<?> parent) { }
        });

        AlertDialog.Builder b = new AlertDialog.Builder(app)
            .setTitle("AI 接口与密钥设置")
            .setMessage("兼容 OpenAI 官方与国内 OpenAI 兼容视觉接口。如接口异常，应用也提供离线兜底分析与本地文本提取。")
            .setView(scroll).setNegativeButton("取消", null).setPositiveButton("保存使用", null);
        if (existing != null || vault.hasApiKeyFile()) {
            b.setNeutralButton("移除密钥", (d, id) -> set(null, false));
        }
        dialog = b.create();
        dialog.getWindow().addFlags(WindowManager.LayoutParams.FLAG_SECURE);
        dialog.setOnDismissListener(d -> { keyInput.setText(""); dialog = null; });
        dialog.show();
        dialog.getButton(AlertDialog.BUTTON_POSITIVE).setOnClickListener(v -> {
            String rawKey = keyInput.getText().toString().trim();
            String finalKey = rawKey.isEmpty() && existing != null ? existing.apiKey : rawKey;
            if (finalKey.length() < 10 || finalKey.contains(" ")) {
                keyInput.setError("请填写有效的 API Key");
                return;
            }
            String u = urlInput.getText().toString().trim();
            if (!u.startsWith("https://")) {
                urlInput.setError("接口地址必须以 https:// 开头");
                return;
            }
            String m = modelInput.getText().toString().trim();
            if (m.isEmpty()) {
                modelInput.setError("请填写模型名称");
                return;
            }
            OpenAiAnalysis.Config next = new OpenAiAnalysis.Config(finalKey, u, m);
            if (set(next, remember.isChecked())) dialog.dismiss();
        });
    }

    private boolean set(OpenAiAnalysis.Config cfg, boolean remember) {
        try {
            vault.setApiKey(cfg != null && remember ? cfg.serialize() : null);
            sessionConfig = (cfg != null && !remember) ? cfg : null;
            app.deliver("keyState", status());
            return true;
        } catch (Exception e) {
            app.feedback("无法更新密钥，请检查设备存储");
            return false;
        }
    }

    void analyze(String summary) {
        if (job != null || dialog != null || app.isDestroyed()) return;
        OpenAiAnalysis.Config cfg = config();
        if (cfg == null) { app.deliver("aiError", "请先设置 API Key，或直接点击下方“本机离线综合分析”"); return; }
        if (summary.trim().isEmpty() || summary.length() > 18000) {
            app.deliver("aiError", "摘要为空或过长，请调整周期与勾选项"); return;
        }
        dialog = new AlertDialog.Builder(app)
            .setTitle("发送摘要至 AI 分析？")
            .setMessage("将发送预览文字至 " + cfg.baseUrl + "（模型：" + cfg.model + "）。如请求失败可随时一键切换本机离线兜底分析。")
            .setPositiveButton("确认发送", (d, i) -> request(cfg, summary))
            .setNegativeButton("取消", null).create();
        dialog.setOnDismissListener(d -> { dialog = null; if (job == null) app.deliver("aiCancel", ""); });
        dialog.show();
    }

    private static final class PageRef {
        final String fileId;
        final boolean isPdf;
        final int pageIndex;
        PageRef(String fileId, boolean isPdf, int pageIndex) {
            this.fileId = fileId; this.isPdf = isPdf; this.pageIndex = pageIndex;
        }
    }

    void extractRecord(String filesJson, String today) {
        if (job != null || dialog != null || app.isDestroyed()) return;
        OpenAiAnalysis.Config cfg = config();
        if (cfg == null) {
            app.deliver("ocrError", "尚未配置 API Key（请点“设置密钥”配置，或使用下方“离线文本解析兜底”）");
            setup();
            return;
        }
        final org.json.JSONArray list;
        try { list = new org.json.JSONArray(filesJson); }
        catch (Exception e) { app.deliver("ocrError", "附件列表无效"); return; }
        if (list.length() == 0) {
            app.deliver("ocrError", "请先添加至少一张图片或 PDF 检查单"); return;
        }
        app.deliver("ocrProgress", "正在统计原件总页数…");
        network.execute(() -> {
            List<PageRef> pages = new ArrayList<>();
            int maxSafetyPages = 60;
            try {
                for (int i = 0; i < list.length() && pages.size() < maxSafetyPages; i++) {
                    org.json.JSONObject f = list.optJSONObject(i);
                    if (f == null) continue;
                    String id = f.optString("id", "");
                    if (!id.matches("[0-9a-f-]{36}")) continue;
                    boolean isPdf = "PDF".equals(f.optString("type"));
                    byte[] raw = vault.read(id);
                    int pCount = Preview.countPages(app, raw, isPdf);
                    for (int p = 0; p < pCount && pages.size() < maxSafetyPages; p++) {
                        pages.add(new PageRef(id, isPdf, p));
                    }
                }
            } catch (Exception e) {
                app.runOnUiThread(() -> app.deliver("ocrError", "读取原件页数失败，请检查附件是否损坏"));
                return;
            }
            if (pages.isEmpty()) {
                app.runOnUiThread(() -> app.deliver("ocrError", "未在附件中找到可识别的图像或 PDF 页面"));
                return;
            }
            int totalPages = pages.size();
            int batches = (totalPages + OpenAiAnalysis.OCR_BATCH_SIZE - 1) / OpenAiAnalysis.OCR_BATCH_SIZE;
            String batchHint = batches > 1
                ? "，将自动按每批 " + OpenAiAnalysis.OCR_BATCH_SIZE + " 页分 " + batches + " 批发送并合并"
                : "";
            app.runOnUiThread(() -> {
                if (app.isDestroyed() || dialog != null || job != null) return;
                app.deliver("ocrCancel", "");
                dialog = new AlertDialog.Builder(app)
                    .setTitle("使用 AI 识别全部单据？")
                    .setMessage("本次就诊共 " + list.length() + " 份原件（合计 " + totalPages + " 页）" + batchHint
                        + "。接口：" + cfg.model + "。若单批过大将自动缩小单页重试。")
                    .setPositiveButton("开始识别", (d, i) -> requestOcrBatches(cfg, pages, today))
                    .setNegativeButton("取消", null).create();
                dialog.setOnDismissListener(d -> { dialog = null; if (job == null) app.deliver("ocrCancel", ""); });
                dialog.show();
            });
        });
    }

    private void requestOcrBatches(OpenAiAnalysis.Config cfg, List<PageRef> pages, String today) {
        OpenAiAnalysis task = new OpenAiAnalysis();
        job = task;
        int total = pages.size();
        app.deliver("ocrStart", "正在准备分批识别（共 " + total + " 页）…");
        network.execute(() -> {
            String result = "";
            boolean ok = false;
            List<org.json.JSONObject> batchOutputs = new ArrayList<>();
            int failedPages = 0;
            String lastError = "";
            try {
                int step = OpenAiAnalysis.OCR_BATCH_SIZE;
                for (int offset = 0; offset < total; offset += step) {
                    if (job != task) throw new java.io.InterruptedIOException();
                    int end = Math.min(total, offset + step);
                    String progressText = total > step
                        ? "正在识别第 " + (offset + 1) + "–" + end + " 页 / 共 " + total + " 页…"
                        : "正在识别单据（共 " + total + " 页）…";
                    app.deliver("ocrProgress", progressText);

                    List<String> batchImages = renderSlice(pages, offset, end);
                    if (batchImages.isEmpty()) continue;

                    try {
                        String batchJson = task.extractRecordBatch(cfg, batchImages, today);
                        batchOutputs.add(new org.json.JSONObject(batchJson));
                    } catch (java.io.InterruptedIOException ie) {
                        throw ie;
                    } catch (Exception batchErr) {
                        lastError = describeException(batchErr, cfg);
                        // Auto-fallback: if a multi-page batch failed, retry each page individually
                        if (batchImages.size() > 1) {
                            for (int p = 0; p < batchImages.size(); p++) {
                                if (job != task) throw new java.io.InterruptedIOException();
                                app.deliver("ocrProgress", "第 " + (offset + p + 1) + "/" + total + " 页单页重试中…");
                                try {
                                    String singleJson = task.extractRecordBatch(cfg, Collections.singletonList(batchImages.get(p)), today);
                                    batchOutputs.add(new org.json.JSONObject(singleJson));
                                } catch (Exception singleErr) {
                                    failedPages++;
                                    lastError = describeException(singleErr, cfg);
                                }
                            }
                        } else {
                            failedPages++;
                        }
                    }
                }
                if (!batchOutputs.isEmpty()) {
                    org.json.JSONObject merged = OpenAiAnalysis.mergeOcrResults(batchOutputs);
                    if (failedPages > 0) {
                        merged.put("partialWarning", "部分页面（" + failedPages + " 页）识别失败，已保留其余页提取结果：" + lastError);
                    }
                    result = merged.toString();
                    ok = true;
                } else {
                    result = lastError.isEmpty() ? "未能识别出有效内容，请改用下方“离线文本解析兜底”或手动录入。" : lastError;
                }
            } catch (java.io.InterruptedIOException e) {
                result = "";
            } catch (Exception e) {
                result = describeException(e, cfg);
            }

            final String value = result;
            final boolean success = ok;
            final String type = success ? "ocrResult" : "ocrError";
            app.runOnUiThread(() -> {
                if (job != task) return;
                job = null;
                if (!success && value.isEmpty()) app.deliver("ocrCancel", "");
                else app.deliver(type, value);
            });
        });
    }

    private List<String> renderSlice(List<PageRef> pages, int start, int end) throws Exception {
        List<String> out = new ArrayList<>();
        int idx = start;
        while (idx < end) {
            PageRef first = pages.get(idx);
            int runLen = 1;
            while (idx + runLen < end && pages.get(idx + runLen).fileId.equals(first.fileId)
                    && pages.get(idx + runLen).pageIndex == first.pageIndex + runLen) {
                runLen++;
            }
            byte[] raw = vault.read(first.fileId);
            out.addAll(Preview.rasterizePageRange(app, raw, first.isPdf, first.pageIndex, runLen));
            idx += runLen;
        }
        return out;
    }

    private void request(OpenAiAnalysis.Config cfg, String summary) {
        OpenAiAnalysis task = new OpenAiAnalysis();
        job = task;
        network.execute(() -> {
            String result;
            boolean ok = false;
            try { result = task.call(cfg, summary); ok = true; }
            catch (Exception e) { result = describeException(e, cfg); }
            final String value = result;
            final String type = ok ? "aiAnswer" : "aiError";
            app.runOnUiThread(() -> {
                if (job != task) return;
                job = null;
                app.deliver(type, value);
            });
        });
    }

    private static String describeException(Exception e, OpenAiAnalysis.Config cfg) {
        if (e instanceof OpenAiAnalysis.Failure) return e.getMessage();
        String cls = e.getClass().getSimpleName();
        String hint = cfg.isOfficialOpenAi()
            ? "（国内网络直连 api.openai.com 需代理，可在“设置密钥”中切换阿里百炼/硅基流动，或使用本机离线兜底）"
            : "（请检查网络与接口地址，或改用本机离线兜底）";
        if (cls.contains("Timeout") || cls.contains("Connect") || cls.contains("UnknownHost") || cls.contains("SSL")) {
            return "连接接口失败（" + cls + "）" + hint;
        }
        String msg = e.getMessage();
        return "请求异常：" + cls + (msg != null && !msg.isEmpty() ? " - " + msg.substring(0, Math.min(80, msg.length())) : "") + hint;
    }

    void cancel() {
        OpenAiAnalysis current = job;
        job = null;
        if (current != null) new Thread(current::cancel, "cancel-api").start();
    }

    void destroy() {
        cancel();
        if (dialog != null) dialog.dismiss();
        sessionConfig = null;
        network.shutdownNow();
    }
}
