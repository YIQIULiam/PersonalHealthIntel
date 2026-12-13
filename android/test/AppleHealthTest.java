package com.health.personalintel;

import java.io.ByteArrayInputStream;
import java.io.InputStream;
import java.nio.charset.StandardCharsets;
import java.time.LocalDate;
import java.util.List;
import java.util.Map;
import org.xml.sax.SAXException;

/** Run main directly. Checks stay enabled even without -ea. */
public final class AppleHealthTest {
    private static final LocalDate TODAY = LocalDate.of(2024, 3, 10);
    private static final String MORNING = "2024-03-10 07:00:00 +0800";
    private static final String Q = "HKQuantityTypeIdentifier";

    private static void check(boolean ok, String message) {
        if (!ok) throw new AssertionError(message);
    }

    private static void number(Map<String, Object> row, String key, double expected) {
        Object actual = row.get(key);
        check(actual instanceof Number
                && Math.abs(((Number) actual).doubleValue() - expected) < 1e-8,
                key + " expected " + expected + ", got " + actual);
    }

    private static String quantity(String kind, String unit, String value,
                                   String name, String time) {
        return "<Record type='" + Q + kind + "' unit='" + unit + "' value='" + value
                + "' sourceName='" + name + "' startDate='" + time + "'/>";
    }

    private static String sleep(String stage, String start, String end, String source) {
        return "<Record type='HKCategoryTypeIdentifierSleepAnalysis' value='"
                + "HKCategoryValueSleepAnalysis" + stage + "' startDate='" + start
                + "' endDate='" + end + "' sourceName='" + source + "'/>";
    }

    private static List<Map<String, Object>> parse(String xml) throws Exception {
        InputStream input = new ByteArrayInputStream(xml.getBytes(StandardCharsets.UTF_8));
        return AppleHealth.parse(input, TODAY);
    }

    private static List<Map<String, Object>> rows(String body) throws Exception {
        return parse("<?xml version='1.0' encoding='UTF-8'?><HealthData locale='zh_CN'>"
                + body + "</HealthData>");
    }

    private static void reject(String xml) throws Exception {
        try {
            parse(xml);
        } catch (SAXException expected) {
            return;
        }
        throw new AssertionError("Invalid XML accepted");
    }

    private static void quantities() throws Exception {
        String watch = "甲的 Apple Watch";
        String old = "2010-01-01 00:10:00 +1400";
        List<Map<String, Object>> data = rows(
                quantity("StepCount", "count", "750", "phone", MORNING)
                + quantity("StepCount", "count", "90", watch, MORNING)
                + quantity("StepCount", "count", "22", watch, "2024-03-10 08:00:00 +0800")
                + quantity("StepCount", "count", "0", "phone", old)
                + quantity("StepCount", "count", "20", "phone", "2024-03-11 00:01:00 +1400")
                + quantity("RestingHeartRate", "count/min", "60", "phone", MORNING)
                + quantity("RestingHeartRate", "count/min", "65", "phone", MORNING)
                + quantity("RestingHeartRate", "count/min", "100", "app", MORNING)
                + quantity("HeartRateVariabilitySDNN", "s", "0.043", watch, MORNING)
                + quantity("HeartRateVariabilitySDNN", "ms", "55", watch, MORNING)
                + quantity("OxygenSaturation", "%", "0.97", watch, MORNING)
                + quantity("OxygenSaturation", "%", "99", watch, MORNING)
                + quantity("AppleExerciseTime", "min", "40", "app", MORNING)
                + quantity("AppleExerciseTime", "min", "55", "phone", MORNING)
                + quantity("ActiveEnergyBurned", "kJ", "418.4", watch, MORNING)
                + quantity("ActiveEnergyBurned", "kcal", "3.25", watch, MORNING));
        check(data.size() == 2, "days");
        Map<String, Object> first = data.get(0), last = data.get(1);
        check("2010-01-01".equals(first.get("date")) && first.size() == 2, "old local day");
        check(Integer.valueOf(0).equals(first.get("steps")), "zero steps");
        check("2024-03-10".equals(last.get("date")) && last.size() == 7, "today");
        check(Integer.valueOf(112).equals(last.get("steps")), "watch steps");
        check(Integer.valueOf(55).equals(last.get("exerciseMins")), "exercise source");
        number(last, "activeCalories", 103.25);
        number(last, "restingHeartRate", 62.5);
        number(last, "hrvMs", 49);
        number(last, "spo2Avg", 98);
    }

    private static void sleeping() throws Exception {
        String start = "2024-03-09 22:00:00 -0500", late = "2024-03-09 23:00:00 -0500";
        String midnight = "2024-03-10 00:00:00 -0500", one = "2024-03-10 01:00:00 -0500";
        String four = "2024-03-10 04:00:00 -0400", end = "2024-03-10 06:00:00 -0400";
        String watch = "Watch";
        List<Map<String, Object>> data = rows(
                sleep("AsleepREM", one, four, watch)
                + sleep("AsleepDeep", late, one, watch)
                + sleep("AsleepDeep", late, one, watch)
                + sleep("AsleepCore", start, late, watch)
                + sleep("AsleepCore", late, midnight, watch)
                + sleep("AsleepUnspecified", midnight, end, watch)
                + sleep("Asleep", start, end, watch)
                + sleep("Asleep", start, "2024-03-10 07:00:00 -0400", "phone")
                + sleep("InBed", end, "2024-03-10 09:00:00 -0400", watch)
                + sleep("Awake", end, "2024-03-10 09:00:00 -0400", watch));
        check(data.size() == 1, "night split");
        Map<String, Object> night = data.get(0);
        check("2024-03-10".equals(night.get("date")), "wake date");
        check(Integer.valueOf(420).equals(night.get("sleepTotalMins")), "DST and union");
        check(Integer.valueOf(60).equals(night.get("lightSleepMins")), "core");
        check(Integer.valueOf(120).equals(night.get("deepSleepMins")), "deep");
        check(Integer.valueOf(120).equals(night.get("remSleepMins")), "REM");
        String half = "2024-03-10 00:00:30 -0500", minute = "2024-03-10 00:01:00 -0500";
        Map<String, Object> shortSleep = rows(sleep("AsleepDeep", midnight, half, watch)
                + sleep("AsleepCore", half, minute, watch)).get(0);
        int sum = (int) shortSleep.get("deepSleepMins") + (int) shortSleep.get("lightSleepMins");
        check(sum == 1 && (int) shortSleep.get("sleepTotalMins") == 1, "stage rounding");
        check(!shortSleep.containsKey("remSleepMins"), "sparse sleep");
    }

    private static void filtering() throws Exception {
        String valid = quantity("StepCount", "count", "15", "A", MORNING);
        check(rows("<Workout>" + valid + "</Workout><Record type='ignored'/>"
                + quantity("StepCount", "count", "200001", "A", MORNING)
                + quantity("StepCount", "count", "-1", "A", MORNING)
                + quantity("StepCount", "count", "1", "A", "2024-02-30 00:00:00 +0800")
                + quantity("RestingHeartRate", "count/min", "0", "A", MORNING)
                + quantity("HeartRateVariabilitySDNN", "s", "1.2", "A", MORNING)
                + quantity("OxygenSaturation", "%", "NaN", "A", MORNING)
                + quantity("OxygenSaturation", "%", "101", "A", MORNING)
                + quantity("AppleExerciseTime", "min", "1441", "A", MORNING)
                + quantity("ActiveEnergyBurned", "kcal", "Infinity", "A", MORNING)
                + quantity("ActiveEnergyBurned", "J", "10", "A", MORNING)
                + sleep("Asleep", MORNING, MORNING, "A")
                + sleep("Asleep", MORNING, "2024-03-10 06:00:00 +0800", "A")
                + sleep("Asleep", "2024-03-08 04:00:00 +0800", MORNING, "A")).isEmpty(),
                "invalid records");
        Map<String, Object> fallback = rows(valid
                + quantity("StepCount", "count", "180000", "Watch", MORNING)
                + quantity("StepCount", "count", "30000", "Watch", MORNING)).get(0);
        number(fallback, "steps", 15);
        String devices = quantity("StepCount", "count", "50", "a", MORNING)
                .replace("sourceName", "device")
                + quantity("StepCount", "count", "30", "b", MORNING)
                .replace("sourceName", "device");
        number(rows(devices).get(0), "steps", 50);
        number(rows(devices + quantity("StepCount", "count", "10", "Health", MORNING)
                .replace("<Record ", "<Record device='Apple Watch' ")).get(0), "steps", 10);
        check(parse("<HealthData/>").isEmpty(), "empty export");
        reject("<Other>" + valid + "</Other>");
        reject("<HealthData>" + valid);
        reject("<HealthData/><HealthData/>");
        reject("<!DOCTYPE HealthData [<!ENTITY e SYSTEM 'urn:test:external'>]>"
                + "<HealthData>&e;</HealthData>");
        reject("<!DOCTYPE HealthData SYSTEM 'urn:test:dtd'><HealthData/>");
        reject("<!DOCTYPE HealthData [<!ENTITY e 'x'>]><HealthData>&e;</HealthData>");
        StringBuilder many = new StringBuilder("<HealthData>");
        for (int i = 0; i < 65; i++) {
            many.append(quantity("StepCount", "count", "1", "source" + i, MORNING));
        }
        reject(many.append("</HealthData>").toString());
    }

    public static void main(String[] args) throws Exception {
        quantities();
        sleeping();
        filtering();
        System.out.println("AppleHealthTest passed");
    }
}
