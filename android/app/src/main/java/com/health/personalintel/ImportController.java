package com.health.personalintel;

import android.content.Context;
import android.net.*;
import android.view.WindowManager;
import java.io.*;
import java.net.*;
import java.time.LocalDate;
import java.util.*;
import java.util.concurrent.*;
import org.json.JSONArray;

/** One foreground Wi-Fi receiver or one local archive at a time. */
final class ImportController {
    private final MainActivity app;
    private final ExecutorService worker=Executors.newSingleThreadExecutor();
    private Future<?> task;
    private volatile int generation;
    private volatile TransferServer server;
    private boolean listening;

    ImportController(MainActivity app) {
        this.app=app;
        File[] old=app.getCacheDir().listFiles((dir,name)->name.startsWith("incoming-") && name.endsWith(".enc"));
        if(old!=null) for(File f:old) f.delete();
    }

    private Inet4Address wifiAddress() {
        ConnectivityManager net=(ConnectivityManager)app.getSystemService(Context.CONNECTIVITY_SERVICE);
        for(Network n:net.getAllNetworks()) {
            NetworkCapabilities caps=net.getNetworkCapabilities(n);
            if(caps==null || !caps.hasTransport(NetworkCapabilities.TRANSPORT_WIFI)
                    || !caps.hasCapability(NetworkCapabilities.NET_CAPABILITY_NOT_VPN)) continue;
            LinkProperties props=net.getLinkProperties(n);
            if(props==null) continue;
            for(LinkAddress link:props.getLinkAddresses()) {
                InetAddress addr=link.getAddress();
                if(addr instanceof Inet4Address && addr.isSiteLocalAddress()) return (Inet4Address)addr;
            }
        }
        return null;
    }

    void start(Uri uri) {
        stop();
        if(app.isDestroyed()) return;
        int run=generation;
        listening=uri==null;
        hold(true);
        task=worker.submit(()->{
            try {
                if(uri!=null) {
                    post(run,"appleProgress","100");
                    try(InputStream in=app.getContentResolver().openInputStream(uri)) { parse(in,run); }
                } else {
                    Inet4Address address=wifiAddress();
                    if(address==null) {
                        post(run,"appleError","请先连接可信 Wi-Fi，或选择本机 ZIP 文件");return;
                    }
                    byte[] page;
                    try (InputStream in=app.getAssets().open("sender.html");
                         ByteArrayOutputStream buf=new ByteArrayOutputStream()) {
                        byte[] b=new byte[8192];
                        for(int n;(n=in.read(b))!=-1;) buf.write(b,0,n);
                        page=buf.toByteArray();
                    }
                    try (TransferServer receiver=new TransferServer(address,page)) {
                        server=receiver;
                        if(run!=generation) return;
                        File spool=File.createTempFile("incoming-",".enc",app.getCacheDir());
                        post(run,"appleUrl",receiver.url());
                        receiver.receive(spool,new TransferServer.Events(){
                            int last=-1;
                            public void progress(int pct) {
                                if(pct!=last){last=pct;post(run,"appleProgress",Integer.toString(pct));}
                            }
                            public void read(InputStream in)throws Exception {parse(in,run);}
                        });
                    } finally {server=null;}
                }
            } catch(SocketTimeoutException e) {post(run,"appleError","接收超时，请重新生成二维码");}
            catch(HealthArchive.Limit e) {post(run,"appleError","文件超过上限。ZIP 最多 1 GB，解压总量最多 4 GB。");}
            catch(Exception e) {
                post(run,"appleError","无法读取有效数据。请检查 Wi-Fi、存储空间，并选择「健康」导出的完整 ZIP。");
            }
        });
    }

    private void parse(InputStream in, int run)throws Exception {
        List<Map<String,Object>> rows=HealthArchive.parse(in, LocalDate.now());
        if(run==generation) post(run,"appleRows",new JSONArray(rows).toString());
    }

    private void post(int run,String type,String data) {
        app.runOnUiThread(()->{
            if(run!=generation || app.isDestroyed()) return;
            if(type.equals("appleRows") || type.equals("appleError")) {
                hold(false);
                listening=false;
            }
            app.deliver(type,data);
        });
    }

    void background() {
        if(listening) {
            stop();
            app.deliver("appleError","已停止接收，请保持页面打开并重新扫码");
        }
    }
    private void hold(boolean on) {
        int flags=WindowManager.LayoutParams.FLAG_KEEP_SCREEN_ON | WindowManager.LayoutParams.FLAG_SECURE;
        if(on) app.getWindow().addFlags(flags);
        else app.getWindow().clearFlags(flags);
    }
    void stop() {
        ++generation;
        listening=false;
        TransferServer current=server;
        if(current!=null) current.close();
        if(task!=null) task.cancel(true);
        hold(false);
    }
    void destroy() {stop();worker.shutdownNow();}
}
