package com.health.personalintel;

import java.io.*;
import java.net.*;
import java.nio.charset.StandardCharsets;
import java.security.*;
import java.util.*;
import java.util.concurrent.TimeUnit;
import javax.crypto.Cipher;
import javax.crypto.spec.GCMParameterSpec;
import javax.crypto.spec.SecretKeySpec;

/** Single-use receiver. Only ciphertext is spooled, never the clear health archive.
 * The file key lives in the QR fragment and is never included in the HTTP request. */
final class TransferServer implements Closeable {
    static final int BLOCK = 1024 * 1024;
    private final SecureRandom random = new SecureRandom();
    private final byte[] key = randomBytes(32);
    private final String path = "/" + token(randomBytes(18));
    private final ServerSocket server = new ServerSocket();
    private final String host;
    private final byte[] page;
    private volatile Socket client;
    private volatile boolean closed;
    private int sequence;
    private long expected, received;
    private long idleUntil, deadline;

    interface Events {
        void progress(int percent);
        void read(InputStream stream) throws Exception;
    }

    TransferServer(Inet4Address bind, byte[] page) throws IOException {
        this.page = page;
        server.bind(new InetSocketAddress(bind, 0), 5);
        server.setSoTimeout(1000);
        host = bind.getHostAddress() + ":" + server.getLocalPort();
    }

    String url() { return "http://" + host + path + "#" + token(key); }

    private byte[] randomBytes(int size) {
        byte[] bytes = new byte[size];
        random.nextBytes(bytes);
        return bytes;
    }

    private static String token(byte[] buf) {
        return Base64.getUrlEncoder().withoutPadding().encodeToString(buf);
    }

    @Override public void close() {
        closed = true;
        try { server.close(); } catch (IOException ignored) {}
        Socket active = client;
        if (active != null) try { active.close(); } catch (IOException ignored) {}
    }

    void receive(File spool, Events events) throws Exception {
        long begin = System.nanoTime();
        idleUntil = begin + TimeUnit.MINUTES.toNanos(5);
        deadline = begin + TimeUnit.MINUTES.toNanos(30);
        try {
            try (OutputStream out = new BufferedOutputStream(new FileOutputStream(spool))) {
                while (!closed && (sequence==0 || received<expected)) {
                    if (System.nanoTime() > Math.min(deadline, idleUntil)) throw new SocketTimeoutException();
                    try { client = server.accept(); } catch (SocketTimeoutException retry) { continue; }
                    try (Socket socket = client) {
                        socket.setSoTimeout(4000);
                        try { handle(socket,out,events); }
                        catch (EOFException | SocketTimeoutException | SocketException ignored) {
                            // Includes browser preconnect and abandoned connections.
                        }
                    } finally { client = null; }
                }
            }
            server.close();
            if (closed) throw new InterruptedIOException();
            events.progress(100);
            try (InputStream input = new Unseal(spool)) { events.read(input); }
        } finally {
            close();
            Arrays.fill(key, (byte)0);
            if (!spool.delete()) spool.deleteOnExit();
        }
    }

    private void handle(Socket socket, OutputStream file, Events events) throws Exception {
        BufferedInputStream input = new BufferedInputStream(socket.getInputStream());
        StringBuilder header = new StringBuilder();
        for (int i=0; i<16384; i++) {
            int c=input.read();
            if (c<0) return;
            header.append((char)c);
            if (c==10 && i>2 && header.substring(i-3).equals("\r\n\r\n")) break;
            if (i==16383) return;
        }
        String[] lines=header.toString().split("\r\n");
        String[] request=lines[0].split(" ");
        if (request.length!=3) return;
        Map<String,String> h=new HashMap<>();
        for(int i=1; i<lines.length; ++i) {
            int p=lines[i].indexOf(':');
            if (p<1) return;
            String k=lines[i].substring(0,p).toLowerCase(Locale.ROOT);
            if (h.put(k,lines[i].substring(p+1).trim())!=null) return;
        }
        OutputStream response=socket.getOutputStream();
        if (!host.equals(h.get("host")) || h.containsKey("transfer-encoding")) {
            reply(response,false,null); return;
        }
        if (request[0].equals("GET") && request[1].equals(path) && sequence==0) {
            reply(response,true,page);
            return;
        }
        String size=h.get("x-archive-size");
        if (!request[0].equals("POST") || !request[1].equals(path+"/"+sequence)
                || !("http://"+host).equals(h.get("origin")) || size==null || !size.matches("[1-9][0-9]{0,9}")) {
            reply(response,false,null); return;
        }
        long total=Long.parseLong(size);
        int bytes=(int)Math.min(BLOCK,total-received);
        if (total>HealthArchive.MAX_BYTES || bytes<=0 || (sequence!=0 && total!=expected)
                || !Integer.toString(bytes+28).equals(h.get("content-length"))) {
            reply(response,false,null); return;
        }
        socket.setSoTimeout(20000);
        byte[] frame=new byte[bytes+28];
        new DataInputStream(input).readFully(frame);
        try { decrypt(frame,sequence,total); }
        catch (GeneralSecurityException badKey) { reply(response,false,null); return; }
        if (closed || System.nanoTime()>Math.min(deadline,idleUntil)) throw new InterruptedIOException();
        file.write(frame);
        expected=total;
        received+=bytes;
        sequence++;
        idleUntil=System.nanoTime()+TimeUnit.SECONDS.toNanos(90);
        if (received<total) events.progress((int)(received*100L/total));
        reply(response,true,null);
    }

    private byte[] decrypt(byte[] frame, int index, long total) throws GeneralSecurityException {
        Cipher cipher=Cipher.getInstance("AES/GCM/NoPadding");
        cipher.init(Cipher.DECRYPT_MODE,new SecretKeySpec(key,"AES"),new GCMParameterSpec(128,frame,0,12));
        cipher.updateAAD((path+"/"+index+"/"+total).getBytes(StandardCharsets.UTF_8));
        return cipher.doFinal(frame,12,frame.length-12);
    }

    private static void reply(OutputStream out, boolean ok, byte[] body) throws IOException {
        String head="HTTP/1.1 "+(ok?"200 OK":"404 Not Found")+"\r\nConnection: close\r\n"
            +"Cache-Control: no-store\r\nReferrer-Policy: no-referrer\r\nX-Frame-Options: DENY\r\n"
            +"Content-Security-Policy: default-src 'none'; connect-src 'self'; script-src 'unsafe-inline'; "
            +"style-src 'unsafe-inline'; base-uri 'none'; form-action 'none'; frame-ancestors 'none'\r\n"
            +"X-Content-Type-Options: nosniff\r\nContent-Type: text/html; charset=utf-8\r\nContent-Length: "
            +(body==null?0:body.length)+"\r\n\r\n";
        out.write(head.getBytes(StandardCharsets.US_ASCII));
        if (body!=null) out.write(body);
        out.flush();
    }

    private final class Unseal extends InputStream {
        private final DataInputStream file;
        private ByteArrayInputStream current=new ByteArrayInputStream(new byte[0]);
        private long offset;
        private int index;
        Unseal(File spool) throws IOException { file=new DataInputStream(new FileInputStream(spool)); }
        @Override public int read(byte[] out,int pos,int n) throws IOException {
            if (closed || Thread.currentThread().isInterrupted()) throw new InterruptedIOException();
            if (n==0) return 0;
            if (current.available()==0) {
                if (offset==expected) return -1;
                int bytes=(int)Math.min(BLOCK,expected-offset);
                byte[] frame=new byte[bytes+28];
                file.readFully(frame);
                try { current=new ByteArrayInputStream(decrypt(frame,index++,expected)); }
                catch (GeneralSecurityException e) { throw new IOException(e); }
                offset+=bytes;
            }
            return current.read(out,pos,n);
        }
        @Override public int read() throws IOException {
            byte[] buf=new byte[1];
            return read(buf,0,1)<0 ? -1 : buf[0]&255;
        }
        @Override public void close() throws IOException { file.close(); }
    }
}
