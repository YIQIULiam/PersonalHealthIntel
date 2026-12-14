package com.health.personalintel;

import android.app.AlertDialog;
import android.text.*;
import android.view.*;
import android.widget.*;
import java.util.concurrent.*;

/** Secrets only enter a secure native dialog. WebView sees a status, never the key. */
final class AnalysisController {
    private final MainActivity app;
    private final Vault vault;
    private final ExecutorService network=Executors.newSingleThreadExecutor();
    private volatile String sessionKey;
    private volatile OpenAiAnalysis job;
    private AlertDialog dialog;

    AnalysisController(MainActivity app, Vault vault) {
        this.app=app;
        this.vault=vault;
    }

    private String key() {
        if(sessionKey!=null) return sessionKey;
        try { return vault.loadApiKey(); }
        catch(Exception ignored) { return null; }
    }

    String status() {
        return sessionKey!=null ? "仅本次" : key()==null ? "未设置" : "已在本机加密保存";
    }

    void setup() {
        if (dialog!=null || app.isDestroyed() || job!=null) return;
        LinearLayout panel=new LinearLayout(app);
        panel.setOrientation(LinearLayout.VERTICAL);
        int pad=(int)(22*app.getResources().getDisplayMetrics().density);
        panel.setPadding(pad,0,pad,0);
        EditText input=new EditText(app);
        input.setHint("粘贴你的 API Key");
        input.setInputType(InputType.TYPE_CLASS_TEXT | InputType.TYPE_TEXT_VARIATION_PASSWORD | InputType.TYPE_TEXT_FLAG_NO_SUGGESTIONS);
        input.setSingleLine(true);
        input.setSaveEnabled(false);
        input.setImportantForAutofill(View.IMPORTANT_FOR_AUTOFILL_NO);
        input.setImeOptions(android.view.inputmethod.EditorInfo.IME_FLAG_NO_PERSONALIZED_LEARNING);
        panel.addView(input);
        CheckBox remember=new CheckBox(app);
        remember.setText("在这台手机上加密保存");
        panel.addView(remember);
        AlertDialog.Builder b=new AlertDialog.Builder(app)
            .setTitle("OpenAI API Key")
            .setMessage("仅用于你确认的分析。建议使用独立项目密钥，API 可能产生费用。默认仅在本次打开时有效。")
            .setView(panel).setNegativeButton("取消",null).setPositiveButton("使用密钥",null);
        if(key()!=null || vault.hasApiKeyFile()) b.setNeutralButton("移除密钥",(d,id)->set(null,false));
        dialog=b.create();
        dialog.getWindow().addFlags(WindowManager.LayoutParams.FLAG_SECURE);
        dialog.setOnDismissListener(d->{input.setText("");dialog=null;});
        dialog.show();
        dialog.getButton(AlertDialog.BUTTON_POSITIVE).setOnClickListener(v->{
            String text=input.getText().toString().trim();
            if(!text.matches("sk-[A-Za-z0-9_.-]{15,500}")) {
                input.setError("请检查密钥格式");return;
            }
            if(set(text,remember.isChecked())) dialog.dismiss();
        });
    }

    private boolean set(String text, boolean remember) {
        try {
            vault.setApiKey(remember ? text:null);
            sessionKey=remember ? null:text;
            app.deliver("keyState",status());
            return true;
        } catch(Exception e) {app.feedback("无法更新密钥，请检查设备存储");return false;}
    }

    void analyze(String summary) {
        if(job!=null || dialog!=null || app.isDestroyed()) return;
        String secret=key();
        if(secret==null){ app.deliver("aiError","请先设置 API Key");return; }
        if(summary.trim().isEmpty() || summary.length()>18000) {
            app.deliver("aiError","请缩短时间范围后再试");return;
        }
        // A native confirmation also guards the bridge against unintended requests.
        dialog=new AlertDialog.Builder(app)
            .setTitle("向 OpenAI 发送摘要？")
            .setMessage("将发送预览的文字和分析指令。健康数据会离开手机，费用由你的 API 项目承担。")
            .setPositiveButton("确认发送",(d,i)->request(secret,summary))
            .setNegativeButton("取消",null).create();
        dialog.setOnDismissListener(d->{dialog=null;if(job==null) app.deliver("aiCancel","");});
        dialog.show();
    }

    void extractRecord(String filesJson, String today) {
        if(job!=null || dialog!=null || app.isDestroyed()) return;
        String secret=key();
        if(secret==null){
            app.deliver("ocrError","请先设置 OpenAI API Key 后再使用 OCR 自动提取");
            setup();
            return;
        }
        final org.json.JSONArray list;
        try {
            list = new org.json.JSONArray(filesJson);
        } catch(Exception e) {
            app.deliver("ocrError","附件列表无效");
            return;
        }
        if(list.length()==0) {
            app.deliver("ocrError","请先添加至少一张图片或 PDF 检查单");
            return;
        }
        int count = Math.min(list.length(), 8);
        dialog=new AlertDialog.Builder(app)
            .setTitle("使用 OpenAI 识别单据内容？")
            .setMessage("将把本次就诊的 " + count + " 份原件转为压缩图片（总计最多 6 页）发送给 OpenAI，用于自动提取日期、医院、诊断、处方与检验指标。图像会离开手机，费用由你的 API 项目承担。")
            .setPositiveButton("开始识别",(d,i)->requestOcr(secret, list, today))
            .setNegativeButton("取消",null).create();
        dialog.setOnDismissListener(d->{dialog=null;if(job==null) app.deliver("ocrCancel","");});
        dialog.show();
    }

    private void requestOcr(String secret, org.json.JSONArray files, String today) {
        OpenAiAnalysis task=new OpenAiAnalysis();
        job=task;
        app.deliver("ocrStart","");
        network.execute(()->{
            String result;
            boolean ok=false;
            try {
                java.util.List<String> images = new java.util.ArrayList<>();
                int maxTotalPages = 6;
                for (int i = 0; i < files.length() && images.size() < maxTotalPages; i++) {
                    org.json.JSONObject f = files.optJSONObject(i);
                    if (f == null) continue;
                    String id = f.optString("id", "");
                    if (!id.matches("[0-9a-f-]{36}")) continue;
                    boolean isPdf = "PDF".equals(f.optString("type"));
                    byte[] raw = vault.read(id);
                    int remain = maxTotalPages - images.size();
                    images.addAll(Preview.rasterizeForOcr(app, raw, isPdf, Math.min(remain, isPdf ? 3 : 1)));
                }
                if (images.isEmpty()) throw new OpenAiAnalysis.Failure("未能从附件中渲染出可识别页面");
                result = task.extractRecord(secret, images, today);
                ok = true;
            }
            catch(OpenAiAnalysis.Failure e) { result=e.getMessage(); }
            catch(Exception e) { result="单据识别连接失败或超时，请检查网络与 API 权限。"; }
            String value=result;
            String type=ok?"ocrResult":"ocrError";
            app.runOnUiThread(()->{
                if(job!=task) return;
                job=null;
                app.deliver(type,value);
            });
        });
    }

    private void request(String secret,String summary) {
        OpenAiAnalysis task=new OpenAiAnalysis();
        job=task;
        network.execute(()->{
            String result;
            boolean ok=false;
            try { result=task.call(secret,summary); ok=true; }
            catch(OpenAiAnalysis.Failure e) { result=e.getMessage(); }
            catch(Exception e) { result="连接 OpenAI 失败或超时，请检查网络。重试前请留意 API 用量。"; }
            String value=result;
            String type=ok?"aiAnswer":"aiError";
            app.runOnUiThread(()->{
                if(job!=task) return;
                job=null;
                app.deliver(type,value);
            });
        });
    }

    void cancel() {
        OpenAiAnalysis current=job;
        job=null;
        if(current!=null) new Thread(current::cancel,"cancel-api").start();
    }
    void destroy() {
        cancel();
        if(dialog!=null) dialog.dismiss();
        sessionKey=null;
        network.shutdownNow();
    }
}
