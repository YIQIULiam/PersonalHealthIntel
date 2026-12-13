package com.health.personalintel;

import java.io.*;
import java.nio.charset.StandardCharsets;
import java.time.LocalDate;
import java.util.*;
import java.util.regex.*;
import java.util.zip.*;

/** No extraction to disk. Apple's XML name depends on the language of the exporting iPhone. */
final class HealthArchive {
    static final long MAX_BYTES = 1024L * 1024 * 1024;
    private static final long UNPACKED = 4L * MAX_BYTES;
    private static final Pattern ROOT = Pattern.compile("<HealthData(?=[\\s>])");
    private static final int PREFIX = 128 * 1024;

    static List<Map<String,Object>> parse(InputStream source, LocalDate today) throws Exception {
        Tail stream = new Tail(source);
        List<Map<String,Object>> days = null;
        try (ZipInputStream zip = new ZipInputStream(new BufferedInputStream(stream, 65536))) {
            FilterInputStream guarded = new FilterInputStream(zip) {
                long total;
                @Override public int read(byte[] buf, int pos, int size) throws IOException {
                    if (Thread.currentThread().isInterrupted()) throw new InterruptedIOException();
                    int n = super.read(buf, pos, size);
                    if (n > 0 && (total += n) > UNPACKED) throw new Limit();
                    return n;
                }
                @Override public int read() throws IOException {
                    int n = super.read();
                    if (n >= 0 && ++total > UNPACKED) throw new Limit();
                    return n;
                }
                @Override public void close() {} // The ZIP owns the stream.
            };
            int count = 0;
            byte[] block = new byte[65536];
            for (ZipEntry f; (f = zip.getNextEntry()) != null;) {
                if (++count > 50000 || f.getSize() > UNPACKED) throw new Limit();
                String name = f.getName().toLowerCase(Locale.ROOT);
                if (!f.isDirectory() && name.endsWith(".xml") && !name.endsWith("export_cda.xml")
                        && !name.startsWith("__macosx/")) {
                    BufferedInputStream xml = new BufferedInputStream(guarded, 65536);
                    if (positionAtRoot(xml)) {
                        if (days != null) throw new IOException("More than one health export");
                        days = AppleHealth.parse(xml, today);
                    }
                }
                // Read through the CRC and count even the entries we ignore.
                while (guarded.read(block) >= 0) { }
                zip.closeEntry();
            }
            while (stream.read(block) >= 0) { }
            stream.checkEnd(count);
        }
        if (days == null || days.isEmpty()) throw new IOException("No supported health data");
        return days;
    }

    // Skip only the preamble, including the inline DTD in Apple exports. No entity declarations.
    private static boolean positionAtRoot(BufferedInputStream xml) throws IOException {
        xml.mark(PREFIX + 1);
        byte[] head = new byte[PREFIX];
        int n = 0;
        while (n < head.length) {
            int r = xml.read(head,n,head.length-n);
            if (r <= 0) break;
            n += r;
        }
        String prefix = new String(head,0,n,StandardCharsets.ISO_8859_1);
        Matcher root = ROOT.matcher(prefix);
        if (!root.find()) return false;
        String prolog = prefix.substring(0,root.start());
        if (prolog.contains("<!ENTITY") || prolog.contains(" SYSTEM ") || prolog.contains(" PUBLIC ")
                || Pattern.compile("<[a-zA-Z_:]").matcher(prolog).find()) {
            throw new IOException("Unexpected XML prolog");
        }
        xml.reset();
        for (long left = root.start(); left > 0;) {
            long skipped = xml.skip(left);
            if (skipped <= 0) throw new EOFException();
            left -= skipped;
        }
        return true;
    }

    static final class Limit extends IOException { }

    /** ZipInputStream alone accepts an archive truncated after its last data entry. */
    private static final class Tail extends FilterInputStream {
        private final byte[] tail = new byte[65557];
        private long size;
        Tail(InputStream in) { super(in); }
        @Override public int read() throws IOException {
            byte[] b = new byte[1];
            return read(b,0,1) < 0 ? -1 : b[0] & 255;
        }
        @Override public int read(byte[] b, int off, int len) throws IOException {
            if (Thread.currentThread().isInterrupted()) throw new InterruptedIOException();
            int n = super.read(b,off,len);
            if (n <= 0) return n;
            if (size+n > MAX_BYTES) throw new Limit();
            int pos = (int)(size%tail.length);
            for (int i=0; i<n;) {
                int span = Math.min(n-i,tail.length-pos);
                System.arraycopy(b,off+i,tail,pos,span);
                i+=span;
                pos=0;
            }
            size+=n;
            return n;
        }
        private int word(long offset) {
            return (tail[(int)(offset%tail.length)]&255) | ((tail[(int)((offset+1)%tail.length)]&255)<<8);
        }
        void checkEnd(int count) throws IOException {
            for (long i=size-22; i>=Math.max(0,size-tail.length); --i) {
                if (word(i)==0x4b50 && word(i+2)==0x0605 && word(i+20)==size-i-22
                        && count>0 && word(i+10)==count) return;
            }
            throw new EOFException("Missing end of ZIP");
        }
    }
}
