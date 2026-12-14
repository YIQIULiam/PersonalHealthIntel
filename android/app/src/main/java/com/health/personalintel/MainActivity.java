package com.health.personalintel;

import android.annotation.SuppressLint;
import android.app.Activity;
import android.content.*;
import android.graphics.Color;
import android.net.Uri;
import android.os.*;
import android.view.*;
import android.webkit.*;
import android.widget.*;
import java.io.*;
import java.nio.charset.StandardCharsets;
import java.util.concurrent.*;
import org.json.*;

/** The WebView stays offline. Explicit transfers and API calls run in native code. */
public final class MainActivity extends Activity {
    private static final String ORIGIN = "https://appassets.androidplatform.net/";
    private static final int DOCUMENT = 1, TABLE = 2, TEMPLATE = 3, APPLE = 4;
    private final ExecutorService io = Executors.newSingleThreadExecutor();
    private FrameLayout frame;
    private WebView web;
    private Vault vault;
    private AnalysisController analysis;
    private ImportController imports;
    private String template;

    @Override @SuppressLint("SetJavaScriptEnabled")
    protected void onCreate(Bundle saved) {
        super.onCreate(saved);
        vault = new Vault(this);
        imports = new ImportController(this);
        analysis = new AnalysisController(this,vault);
        frame = new FrameLayout(this);
        web = new WebView(this);
        frame.addView(web);
        setContentView(frame);
        if (Build.VERSION.SDK_INT >= 30) {
            getWindow().setDecorFitsSystemWindows(false);
            frame.setOnApplyWindowInsetsListener((v, insets) -> {
                android.graphics.Insets edges = insets.getInsets(WindowInsets.Type.systemBars()
                    | WindowInsets.Type.displayCutout() | WindowInsets.Type.ime());
                v.setPadding(edges.left, edges.top, edges.right, edges.bottom);
                return WindowInsets.CONSUMED;
            });
        }
        if (Build.VERSION.SDK_INT >= 33) {
            setRecentsScreenshotEnabled(false);
            getOnBackInvokedDispatcher().registerOnBackInvokedCallback(0, this::back);
        }
        if (Build.VERSION.SDK_INT >= 29) getWindow().setNavigationBarContrastEnforced(false);
        theme(false);
        WebSettings settings = web.getSettings();
        settings.setJavaScriptEnabled(true);
        settings.setAllowFileAccess(false);
        settings.setAllowContentAccess(false);
        settings.setBlockNetworkLoads(true);
        settings.setCacheMode(WebSettings.LOAD_NO_CACHE);
        settings.setSaveFormData(false);
        settings.setSupportZoom(false);
        web.setImportantForAutofill(View.IMPORTANT_FOR_AUTOFILL_NO_EXCLUDE_DESCENDANTS);
        web.setWebViewClient(new WebViewClient() {
            @Override public boolean shouldOverrideUrlLoading(WebView view, WebResourceRequest request) {
                return true;
            }
            @Override public WebResourceResponse shouldInterceptRequest(WebView view, WebResourceRequest req) {
                String url = req.getUrl().toString();
                if (url.startsWith(ORIGIN)) {
                    String name = url.substring(ORIGIN.length());
                    if (name.matches("[a-z0-9-]+\\.(html|mjs|css)")) {
                        String mime = name.endsWith(".mjs") ? "text/javascript"
                            : name.endsWith(".css") ? "text/css" : "text/html";
                        try {
                            return new WebResourceResponse(mime, "utf-8", getAssets().open(name));
                        } catch (IOException ignored) { }
                    }
                }
                return new WebResourceResponse("text/plain", "utf-8", null);
            }
        });
        web.addJavascriptInterface(new Bridge(), "Journal");
        web.loadUrl(ORIGIN + "index.html");
    }

    private void theme(boolean dark) {
        int color = Color.parseColor(dark ? "#10191B" : "#F4F6F3");
        frame.setBackgroundColor(color);
        web.setBackgroundColor(color);
        if (Build.VERSION.SDK_INT >= 30) {
            int flags = WindowInsetsController.APPEARANCE_LIGHT_STATUS_BARS
                | WindowInsetsController.APPEARANCE_LIGHT_NAVIGATION_BARS;
            getWindow().getInsetsController().setSystemBarsAppearance(dark ? 0 : flags, flags);
        } else {
            getWindow().getDecorView().setSystemUiVisibility(dark ? 0 :
                View.SYSTEM_UI_FLAG_LIGHT_STATUS_BAR | View.SYSTEM_UI_FLAG_LIGHT_NAVIGATION_BAR);
            getWindow().setStatusBarColor(color);
            getWindow().setNavigationBarColor(color);
        }
    }

    @Override public void onBackPressed() { back(); }

    private void back() {
        web.evaluateJavascript("window.goBack && window.goBack()", result -> {
            if (!"true".equals(result)) moveTaskToBack(true);
        });
    }

    @Override protected void onStop() {
        imports.background();
        super.onStop();
    }

    @Override protected void onDestroy() {
        imports.destroy();
        analysis.destroy();
        io.shutdownNow();
        frame.removeView(web);
        web.destroy();
        super.onDestroy();
    }

    final class Bridge {
        @JavascriptInterface public void receiveApple() { runOnUiThread(()->imports.start(null)); }
        @JavascriptInterface public void stopApple() { runOnUiThread(imports::stop); }
        @JavascriptInterface public void chooseApple() {
            runOnUiThread(()->launch(new Intent(Intent.ACTION_OPEN_DOCUMENT)
                .addCategory(Intent.CATEGORY_OPENABLE).setType("*/*"),APPLE));
        }
        @JavascriptInterface public String keyStatus() { return analysis.status(); }
        @JavascriptInterface public void setupKey() { runOnUiThread(analysis::setup); }
        @JavascriptInterface public void analyze(String summary) { runOnUiThread(()->analysis.analyze(summary)); }
        @JavascriptInterface public void extractRecord(String filesJson, String today) {
            runOnUiThread(()->analysis.extractRecord(filesJson, today));
        }
        @JavascriptInterface public void cancelAnalysis() { runOnUiThread(analysis::cancel); }
        @JavascriptInterface public void notices() {
            io.execute(()->{
                try(InputStream in=getAssets().open("notices.txt");
                    ByteArrayOutputStream bytes=new ByteArrayOutputStream()) {
                    byte[] buffer = new byte[4096];
                    for(int n;(n=in.read(buffer))!=-1;) bytes.write(buffer,0,n);
                    deliver("notices",bytes.toString("UTF-8"));
                } catch(IOException e) {feedback("无法读取许可信息");}
            });
        }
        @JavascriptInterface public String load() {
            try { return vault.load(); } catch (Exception e) { return null; }
        }
        @JavascriptInterface public boolean save(String text) {
            try { vault.commit(text); return true; } catch (Exception e) { return false; }
        }
        @JavascriptInterface public void dark(boolean enabled) {
            runOnUiThread(() -> theme(enabled));
        }
        @JavascriptInterface public void discard(String id) { vault.discard(id); }
        @JavascriptInterface public void preview(String id, boolean pdf) {
            if(id==null || !id.matches("[0-9a-f-]{36}")) return;
            io.execute(() -> {
                try {
                    byte[] data = vault.read(id);
                    Preview.open(MainActivity.this, data, pdf);
                } catch (Exception e) { feedback("无法打开附件，请检查原件"); }
            });
        }
        @JavascriptInterface public void choose(boolean table) {
            runOnUiThread(() -> {
                Intent intent = new Intent(Intent.ACTION_OPEN_DOCUMENT)
                    .addCategory(Intent.CATEGORY_OPENABLE).setType("*/*");
                if (!table) {
                    intent.putExtra(Intent.EXTRA_MIME_TYPES, new String[]{"image/*", "application/pdf"});
                    intent.putExtra(Intent.EXTRA_ALLOW_MULTIPLE, true);
                }
                launch(intent, table ? TABLE : DOCUMENT);
            });
        }
        @JavascriptInterface public void exportTemplate(String csv) {
            runOnUiThread(() -> {
                template = csv;
                launch(new Intent(Intent.ACTION_CREATE_DOCUMENT)
                    .addCategory(Intent.CATEGORY_OPENABLE).setType("text/csv")
                    .putExtra(Intent.EXTRA_TITLE, "wearable.csv"), TEMPLATE);
            });
        }
    }

    private void launch(Intent intent, int code) {
        try { startActivityForResult(intent, code); }
        catch (ActivityNotFoundException e) { feedback("未找到系统文件选择器"); }
    }

    void feedback(String text) {
        runOnUiThread(() -> Toast.makeText(this, text, Toast.LENGTH_LONG).show());
    }

    void deliver(String kind, String value) {
        runOnUiThread(() -> {
            if (!isDestroyed()) web.evaluateJavascript("window.receiveFile(" + JSONObject.quote(kind)
                + "," + JSONObject.quote(value) + ")", null);
        });
    }

    @Override protected void onActivityResult(int request, int result, Intent data) {
        super.onActivityResult(request, result, data);
        if (result != RESULT_OK || data == null) return;
        java.util.List<Uri> uris = new java.util.ArrayList<>();
        if (request == DOCUMENT && data.getClipData() != null) {
            ClipData clip = data.getClipData();
            for (int i = 0; i < clip.getItemCount() && uris.size() < 8; i++) {
                Uri u = clip.getItemAt(i).getUri();
                if (u != null && "content".equals(u.getScheme())) uris.add(u);
            }
        } else if (data.getData() != null && "content".equals(data.getData().getScheme())) {
            uris.add(data.getData());
        }
        if (uris.isEmpty()) return;
        Uri uri = uris.get(0);
        if (request==APPLE) { imports.start(uri); return; }
        io.execute(() -> {
            try {
                if (request == TEMPLATE) {
                    if (template == null) return;
                    try (OutputStream out = getContentResolver().openOutputStream(uri, "wt")) {
                        out.write(("\uFEFF" + template).getBytes(StandardCharsets.UTF_8));
                    }
                    feedback("模板已保存");
                    return;
                }
                if (request == TABLE) {
                    byte[] bytes = readBounded(uri, 4);
                    deliver("table", new String(bytes, StandardCharsets.UTF_8));
                } else if (request == DOCUMENT) {
                    JSONArray staged = new JSONArray();
                    int skipped = 0;
                    for (Uri docUri : uris) {
                        try {
                            byte[] bytes = readBounded(docUri, 16);
                            boolean pdf = new String(bytes, 0, Math.min(5, bytes.length),
                                StandardCharsets.US_ASCII).equals("%PDF-");
                            if (!pdf && !Preview.isImage(bytes)) { skipped++; continue; }
                            String id = vault.stage(bytes);
                            String name = displayName(docUri);
                            staged.put(new JSONObject()
                                .put("id", id)
                                .put("type", pdf ? "PDF" : "图片")
                                .put("name", name));
                        } catch (Exception ignored) {
                            skipped++;
                        }
                    }
                    if (staged.length() == 0) {
                        feedback("请选择有效的图片或 PDF（单份不超过 16 MB）");
                        return;
                    }
                    if (skipped > 0) feedback("已添加 " + staged.length() + " 份，跳过 " + skipped + " 份无效或超限文件");
                    deliver("files", staged.toString());
                }
            } catch (EOFException e) { feedback(e.getMessage()); }
            catch (Exception e) { feedback("文件处理失败，请检查文件与可用空间"); }
        });
    }

    private String displayName(Uri uri) {
        try (android.database.Cursor c = getContentResolver().query(
                uri, new String[]{android.provider.OpenableColumns.DISPLAY_NAME}, null, null, null)) {
            if (c != null && c.moveToFirst()) {
                String name = c.getString(0);
                if (name != null) return name.length() > 48 ? name.substring(0, 48) : name;
            }
        } catch (Exception ignored) { }
        return "";
    }

    private byte[] readBounded(Uri uri, int megabytes) throws IOException {
        try (InputStream in = getContentResolver().openInputStream(uri);
             ByteArrayOutputStream buffer = new ByteArrayOutputStream()) {
            byte[] chunk = new byte[32768];
            int count;
            while ((count = in.read(chunk)) != -1) {
                if (buffer.size() + count > megabytes * 1024 * 1024)
                    throw new EOFException("文件超过 " + megabytes + " MB，请选择较小的文件");
                buffer.write(chunk, 0, count);
            }
            return buffer.toByteArray();
        }
    }
}
