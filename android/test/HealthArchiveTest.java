package com.health.personalintel;

import java.io.*;
import java.net.*;
import java.nio.charset.StandardCharsets;
import java.nio.file.*;
import java.time.LocalDate;
import java.util.*;
import java.util.zip.*;

/** Synthetic, entirely local Apple-style export and optional browser-to-Java receiver. */
public final class HealthArchiveTest {
    private static final LocalDate TODAY=LocalDate.now();
    private static final String DATE=TODAY.minusDays(1).toString();
    private static final String XML="<?xml version=\"1.0\" encoding=\"UTF-8\"?>\n"
        +"<!DOCTYPE HealthData [\n<!ELEMENT HealthData (Record*)>\n<!ELEMENT Record EMPTY>\n]>\n"
        +"<HealthData locale=\"zh_CN\"><Record type=\"HKQuantityTypeIdentifierStepCount\" "
        +"startDate=\""+DATE+" 12:34:00 +0800\" value=\"4321\" sourceName=\"Test Watch\" unit=\"count\"/>"
        +"<Record type=\"HKQuantityTypeIdentifierRestingHeartRate\" startDate=\""+DATE+" 09:01:02 +0800\" "
        +"value=\"63\" unit=\"count/min\"/></HealthData>";

    private static byte[] zip(String name, String xml, boolean large) throws IOException {
        ByteArrayOutputStream bytes=new ByteArrayOutputStream();
        try(ZipOutputStream zip=new ZipOutputStream(bytes)) {
            zip.putNextEntry(new ZipEntry("apple_health_export/export_cda.xml"));
            zip.write("<ClinicalDocument/>".getBytes(StandardCharsets.UTF_8));
            zip.putNextEntry(new ZipEntry("apple_health_export/"+name));
            zip.write(xml.getBytes(StandardCharsets.UTF_8));
            zip.putNextEntry(new ZipEntry("apple_health_export/workout-routes/example.gpx"));
            if(large) {
                byte[] noise=new byte[2*1024*1024+78];
                new Random(75).nextBytes(noise);
                zip.write(noise);
            }
        }
        return bytes.toByteArray();
    }

    private static void verify(InputStream stream)throws Exception {
        List<Map<String,Object>> list=HealthArchive.parse(stream,TODAY);
        if(list.size()!=1 || !DATE.equals(list.get(0).get("date"))
                || ((Number)list.get(0).get("steps")).intValue()!=4321
                || ((Number)list.get(0).get("restingHeartRate")).intValue()!=63
                || list.get(0).size()!=3) throw new AssertionError("Wrong daily fields");
    }

    private static void reject(byte[] bytes)throws Exception {
        try { HealthArchive.parse(new ByteArrayInputStream(bytes),TODAY); }
        catch(IOException | org.xml.sax.SAXException expected) { return; }
        throw new AssertionError("Unexpected valid archive");
    }

    public static void main(String[] args)throws Exception {
        byte[] fixture=zip("导出.xml",XML,true);
        verify(new ByteArrayInputStream(fixture));
        verify(new ByteArrayInputStream(zip("export.xml",XML,false)));
        reject(zip("export.xml",XML.replace("<!ELEMENT Record EMPTY>","<!ENTITY x SYSTEM 'urn:external'>"),false));
        reject(zip("export.xml",XML.replace("</HealthData>",""),false));
        reject(zip("export.xml","<HealthData/>",false));
        reject(Arrays.copyOf(fixture,fixture.length-5));
        byte[] broken=fixture.clone();
        broken[broken.length/2]^=1;
        reject(broken);
        if(args.length>0) Files.write(Paths.get(args[0]),fixture);
        if(args.length>1) {
            File spool=File.createTempFile("health-test-", ".enc");
            try(TransferServer receiver=new TransferServer((Inet4Address)InetAddress.getByName("127.0.0.1"),
                    Files.readAllBytes(Paths.get(args[1])))) {
                System.out.println(receiver.url());
                receiver.receive(spool,new TransferServer.Events(){
                    int progress;
                    public void progress(int pct){ if(pct<=progress) throw new AssertionError(); progress=pct; }
                    public void read(InputStream in)throws Exception {
                        if(progress!=100) throw new AssertionError();
                        verify(in);
                    }
                });
            }
            if(spool.exists()) throw new AssertionError("Temporary file was not removed");
        }
        System.out.println("HealthArchiveTest passed");
    }
}
