package com.health.personalintel;

import android.app.Dialog;
import android.graphics.*;
import android.graphics.pdf.PdfRenderer;
import android.graphics.drawable.GradientDrawable;
import android.os.ParcelFileDescriptor;
import android.view.*;
import android.widget.*;
import java.io.*;
import java.util.concurrent.*;

/** The original never leaves the app. Only the visible page is rasterized. */
final class Preview {
    private final MainActivity owner;
    private final ExecutorService pages = Executors.newSingleThreadExecutor();
    private PdfRenderer pdf;
    private byte[] image;
    private int index, count = 1;
    private Dialog dialog;
    private ImageView photo;
    private Button prev, next;
    private TextView title;

    private Preview(MainActivity owner) { this.owner = owner; }

    static boolean isImage(byte[] bytes) {
        BitmapFactory.Options options = bounds(bytes);
        return options.outWidth > 0 && options.outHeight > 0;
    }

    /** Count total pages (1 for image, pageCount for PDF) without holding bitmaps in memory. */
    static int countPages(android.content.Context ctx, byte[] bytes, boolean isPdf) throws IOException {
        if (!isPdf) return isImage(bytes) ? 1 : 0;
        File temp = File.createTempFile("cnt", ".tmp", ctx.getCacheDir());
        ParcelFileDescriptor fd = ParcelFileDescriptor.open(temp, ParcelFileDescriptor.MODE_READ_WRITE);
        try (FileOutputStream out = new FileOutputStream(temp)) {
            if (!temp.delete()) throw new IOException();
            out.write(bytes);
            out.flush();
            try (PdfRenderer renderer = new PdfRenderer(fd)) {
                return renderer.getPageCount();
            }
        } finally {
            fd.close();
        }
    }

    /** Rasterize a specific [startPage, startPage + count) range into bounded JPEG base64 strings for Vision OCR. */
    static java.util.List<String> rasterizePageRange(android.content.Context ctx, byte[] bytes, boolean isPdf, int startPage, int count) throws IOException {
        java.util.List<String> outList = new java.util.ArrayList<>();
        if (count <= 0 || startPage < 0) return outList;
        if (!isPdf) {
            if (startPage > 0) return outList;
            BitmapFactory.Options opts = bounds(bytes);
            if (opts.outWidth <= 0 || opts.outHeight <= 0) throw new IOException("invalid image");
            opts.inJustDecodeBounds = false;
            opts.inSampleSize = 1;
            while (Math.max(opts.outWidth, opts.outHeight) / opts.inSampleSize > 1800) {
                opts.inSampleSize *= 2;
            }
            Bitmap decoded = BitmapFactory.decodeByteArray(bytes, 0, bytes.length, opts);
            if (decoded == null) throw new IOException("decode failed");
            try {
                outList.add(encodeBitmapToBase64(decoded, 1600));
            } finally {
                decoded.recycle();
            }
            return outList;
        }
        File temp = File.createTempFile("ocr", ".tmp", ctx.getCacheDir());
        ParcelFileDescriptor fd = ParcelFileDescriptor.open(temp, ParcelFileDescriptor.MODE_READ_WRITE);
        try (FileOutputStream out = new FileOutputStream(temp)) {
            if (!temp.delete()) throw new IOException();
            out.write(bytes);
            out.flush();
            try (PdfRenderer renderer = new PdfRenderer(fd)) {
                int total = renderer.getPageCount();
                int end = Math.min(total, startPage + count);
                for (int i = startPage; i < end; i++) {
                    try (PdfRenderer.Page page = renderer.openPage(i)) {
                        float factor = 1600f / Math.max(1, Math.max(page.getWidth(), page.getHeight()));
                        int w = Math.max(1, Math.round(factor * page.getWidth()));
                        int h = Math.max(1, Math.round(factor * page.getHeight()));
                        Bitmap bmp = Bitmap.createBitmap(w, h, Bitmap.Config.ARGB_8888);
                        try {
                            bmp.eraseColor(Color.WHITE);
                            page.render(bmp, null, null, PdfRenderer.Page.RENDER_MODE_FOR_DISPLAY);
                            outList.add(encodeBitmapToBase64(bmp, 1600));
                        } finally {
                            bmp.recycle();
                        }
                    }
                }
            }
        } finally {
            fd.close();
        }
        return outList;
    }

    private static String encodeBitmapToBase64(Bitmap src, int maxEdge) throws IOException {
        int w = src.getWidth(), h = src.getHeight();
        float scale = Math.max(w, h) > maxEdge ? (maxEdge / (float) Math.max(w, h)) : 1f;
        int tw = Math.max(1, Math.round(w * scale));
        int th = Math.max(1, Math.round(h * scale));
        Bitmap canvasBmp = Bitmap.createBitmap(tw, th, Bitmap.Config.RGB_565);
        try {
            Canvas canvas = new Canvas(canvasBmp);
            canvas.drawColor(Color.WHITE);
            canvas.drawBitmap(src, null, new Rect(0, 0, tw, th), new Paint(Paint.FILTER_BITMAP_FLAG));
            ByteArrayOutputStream baos = new ByteArrayOutputStream();
            if (!canvasBmp.compress(Bitmap.CompressFormat.JPEG, 82, baos)) throw new IOException("jpeg encode failed");
            return android.util.Base64.encodeToString(baos.toByteArray(), android.util.Base64.NO_WRAP);
        } finally {
            canvasBmp.recycle();
        }
    }

    private static BitmapFactory.Options bounds(byte[] bytes) {
        BitmapFactory.Options options = new BitmapFactory.Options();
        options.inJustDecodeBounds = true;
        BitmapFactory.decodeByteArray(bytes, 0, bytes.length, options);
        return options;
    }

    static void open(MainActivity owner, byte[] bytes, boolean isPdf) throws IOException {
        Preview viewer = new Preview(owner);
        if (isPdf) {
            // PdfRenderer requires a seekable descriptor. Unlink before writing any plaintext.
            File temp = File.createTempFile("page", ".tmp", owner.getCacheDir());
            ParcelFileDescriptor fd = ParcelFileDescriptor.open(temp, ParcelFileDescriptor.MODE_READ_WRITE);
            try (FileOutputStream out = new FileOutputStream(temp)) {
                if (!temp.delete()) throw new IOException();
                out.write(bytes);
                out.flush();
                viewer.pdf = new PdfRenderer(fd);
                viewer.count = viewer.pdf.getPageCount();
            } catch (IOException | RuntimeException e) {
                fd.close();
                throw e;
            }
        } else viewer.image = bytes;
        owner.runOnUiThread(viewer::show);
    }

    private int dp(int n) {
        return Math.round(owner.getResources().getDisplayMetrics().density * n);
    }

    private Button button(String label, LinearLayout bar, Runnable action) {
        Button b = new Button(owner);
        b.setText(label);
        b.setOnClickListener(v -> action.run());
        GradientDrawable shape = new GradientDrawable();
        shape.setCornerRadius(dp(16));
        boolean close = label.equals("关闭");
        shape.setColor(Color.parseColor(close ? "#9DEED1" : "#23363B"));
        b.setBackground(shape);
        b.setStateListAnimator(null);
        b.setTextColor(Color.parseColor(close ? "#103C39" : "#FFFFFF"));
        LinearLayout.LayoutParams params = new LinearLayout.LayoutParams(0, dp(48), 1);
        params.setMargins(dp(4), 0, dp(4), 0);
        bar.addView(b, params);
        return b;
    }

    private void show() {
        if (owner.isDestroyed() || owner.isFinishing()) { close(); return; }
        dialog = new Dialog(owner, android.R.style.Theme_Material_NoActionBar);
        LinearLayout layout = new LinearLayout(owner);
        layout.setOrientation(LinearLayout.VERTICAL);
        layout.setBackgroundColor(Color.parseColor("#10191B"));
        layout.setFitsSystemWindows(true);
        title = new TextView(owner);
        title.setGravity(Gravity.CENTER);
        title.setPadding(0, dp(16), 0, dp(16));
        title.setTextColor(Color.parseColor("#C9E5DD"));
        layout.addView(title);
        photo = new ImageView(owner);
        photo.setScaleType(ImageView.ScaleType.FIT_CENTER);
        photo.setContentDescription("病历原件，双指缩放");
        FrameLayout canvas = new FrameLayout(owner);
        canvas.addView(photo);
        layout.addView(canvas, new LinearLayout.LayoutParams(-1, 0, 1));
        ScaleGestureDetector scale = new ScaleGestureDetector(owner,
            new ScaleGestureDetector.SimpleOnScaleGestureListener() {
                @Override public boolean onScale(ScaleGestureDetector d) {
                    float s = Math.max(1f, Math.min(5f, photo.getScaleX() * d.getScaleFactor()));
                    photo.setScaleX(s);
                    photo.setScaleY(s);
                    move(0, 0);
                    return true;
                }
            });
        GestureDetector pan = new GestureDetector(owner, new GestureDetector.SimpleOnGestureListener() {
            @Override public boolean onDown(MotionEvent e) { return true; }
            @Override public boolean onScroll(MotionEvent start, MotionEvent current, float dx, float dy) {
                move(dx, dy);
                return true;
            }
        });
        canvas.setOnTouchListener((v, e) -> {
            scale.onTouchEvent(e);
            pan.onTouchEvent(e);
            return true;
        });
        LinearLayout bar = new LinearLayout(owner);
        bar.setPadding(dp(12), dp(12), dp(12), dp(16));
        layout.addView(bar);
        prev = button("上一页", bar, () -> render(index - 1));
        button("关闭", bar, dialog::dismiss);
        next = button("下一页", bar, () -> render(index + 1));
        if (count < 2) { prev.setVisibility(View.GONE); next.setVisibility(View.GONE); }
        dialog.setContentView(layout);
        dialog.setOnDismissListener(d -> close());
        dialog.show();
        render(0);
    }

    private void move(float dx, float dy) {
        float x = photo.getWidth() * (photo.getScaleX() - 1) / 2;
        float y = photo.getHeight() * (photo.getScaleY() - 1) / 2;
        photo.setTranslationX(Math.max(-x, Math.min(x, photo.getTranslationX() - dx)));
        photo.setTranslationY(Math.max(-y, Math.min(y, photo.getTranslationY() - dy)));
    }

    private void render(int pageIndex) {
        index = pageIndex;
        prev.setEnabled(false);
        next.setEnabled(false);
        title.setText("正在打开…");
        pages.execute(() -> {
            try {
                Bitmap bmp;
                if (pdf == null) {
                    BitmapFactory.Options opts = bounds(image);
                    opts.inJustDecodeBounds = false;
                    opts.inSampleSize = 1;
                    while (Math.max(opts.outWidth, opts.outHeight) / opts.inSampleSize > 3000)
                        opts.inSampleSize *= 2;
                    bmp = BitmapFactory.decodeByteArray(image, 0, image.length, opts);
                } else {
                    try (PdfRenderer.Page page = pdf.openPage(pageIndex)) {
                        float factor = 2400f / Math.max(page.getWidth(), page.getHeight());
                        bmp = Bitmap.createBitmap(Math.round(factor * page.getWidth()),
                            Math.round(factor * page.getHeight()), Bitmap.Config.ARGB_8888);
                        bmp.eraseColor(Color.WHITE);
                        page.render(bmp, null, null, PdfRenderer.Page.RENDER_MODE_FOR_DISPLAY);
                    }
                }
                if (bmp == null) throw new IOException();
                owner.runOnUiThread(() -> {
                    if (!dialog.isShowing()) return;
                    photo.setImageBitmap(bmp);
                    photo.setScaleX(1);
                    photo.setScaleY(1);
                    move(0, 0);
                    title.setText((index + 1) + " / " + count + "   ·   双指缩放");
                    prev.setEnabled(index > 0);
                    next.setEnabled(index + 1 < count);
                    prev.setAlpha(prev.isEnabled() ? 1f : 0.4f);
                    next.setAlpha(next.isEnabled() ? 1f : 0.4f);
                });
            } catch (Exception e) {
                owner.runOnUiThread(() -> {
                    owner.feedback("无法预览该页");
                    dialog.dismiss();
                });
            }
        });
    }

    private void close() {
        pages.execute(() -> { if (pdf != null) pdf.close(); });
        pages.shutdown();
    }
}
