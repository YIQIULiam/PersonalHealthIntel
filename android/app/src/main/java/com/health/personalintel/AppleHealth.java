package com.health.personalintel;

import java.io.InputStream;
import java.time.DateTimeException;
import java.time.LocalDate;
import java.util.ArrayList;
import java.util.Arrays;
import java.util.LinkedHashMap;
import java.util.List;
import java.util.Map;
import java.util.Objects;
import java.util.TreeMap;
import javax.xml.parsers.SAXParserFactory;
import org.xml.sax.Attributes;
import org.xml.sax.InputSource;
import org.xml.sax.SAXException;
import org.xml.sax.SAXNotRecognizedException;
import org.xml.sax.SAXNotSupportedException;
import org.xml.sax.XMLReader;
import org.xml.sax.ext.DefaultHandler2;

/** Streaming reader for DTD-free, UTF-8 Apple Health exports. */
public final class AppleHealth {
    private AppleHealth() {}

    private static final String Q = "HKQuantityTypeIdentifier";
    private static final String SLEEP_VALUE = "HKCategoryValueSleepAnalysis";
    private static final int STEPS = 0, EXERCISE = 1, ENERGY = 2;
    private static final int REST = 3, HRV = 4, OXYGEN = 5, SLEEP = 6;
    private static final String[] KEYS = {
        "steps", "exerciseMins", "activeCalories", "restingHeartRate", "hrvMs", "spo2Avg"
    };
    private static final int[] MAX = {200000, 1440, 20000, 300, 1000, 100};
    private static final String[] STAGES = {
        "sleepTotalMins", "lightSleepMins", "remSleepMins", "deepSleepMins"
    };

    // Bound retained state independently of the number of quantity records.
    private static final int MAX_DAYS = 36600, MAX_SOURCES_PER_DAY = 64;
    private static final int MAX_BUCKETS = 65536, MAX_NAME_CHARS = 2_000_000;
    private static final int MAX_SLEEP_INTERVALS = 500_000, MAX_DEPTH = 64;

    public static List<Map<String, Object>> parse(InputStream input, LocalDate today)
            throws Exception {
        Handler handler = new Handler(Objects.requireNonNull(today));
        SAXParserFactory factory = SAXParserFactory.newInstance();
        factory.setNamespaceAware(true);
        factory.setValidating(false);
        XMLReader reader = factory.newSAXParser().getXMLReader();
        reader.setContentHandler(handler);
        reader.setErrorHandler(handler);
        reader.setEntityResolver(handler);
        // Android Expat may lack Xerces features. Require a working DTD veto.
        if (!feature(reader, "http://apache.org/xml/features/disallow-doctype-decl", true)) {
            reader.setProperty("http://xml.org/sax/properties/lexical-handler", handler);
        }
        feature(reader, "http://xml.org/sax/features/external-general-entities", false);
        feature(reader, "http://xml.org/sax/features/external-parameter-entities", false);
        feature(reader, "http://apache.org/xml/features/nonvalidating/load-external-dtd", false);
        InputSource source = new InputSource(Objects.requireNonNull(input));
        source.setEncoding("UTF-8");
        reader.parse(source);
        if (!handler.complete) throw new SAXException("Incomplete HealthData");
        return handler.rows();
    }

    private static boolean feature(XMLReader reader, String name, boolean enabled)
            throws SAXException {
        try {
            reader.setFeature(name, enabled);
            return reader.getFeature(name) == enabled;
        } catch (SAXNotRecognizedException | SAXNotSupportedException ex) {
            return false;
        }
    }

    private static final class Handler extends DefaultHandler2 {
        final LocalDate today;
        final TreeMap<LocalDate, Day> days = new TreeMap<>();
        int depth, buckets, nameChars, intervals;
        boolean complete;

        Handler(LocalDate today) { this.today = today; }

        @Override public void startDTD(String name, String publicId, String systemId)
                throws SAXException {
            throw new SAXException("DOCTYPE is forbidden");
        }

        @Override public InputSource resolveEntity(String publicId, String systemId)
                throws SAXException {
            throw new SAXException("External entity is forbidden");
        }

        @Override public InputSource resolveEntity(String name, String publicId,
                String baseURI, String systemId) throws SAXException {
            throw new SAXException("External entity is forbidden");
        }

        @Override public void startElement(String uri, String local, String qName, Attributes a)
                throws SAXException {
            if (++depth > MAX_DEPTH) throw new SAXException("XML nesting limit exceeded");
            if (depth == 1) {
                if (!uri.isEmpty() || !"HealthData".equals(local)) {
                    throw new SAXException("Expected HealthData root");
                }
            } else if (depth == 2 && uri.isEmpty() && "Record".equals(local)) {
                record(a);
            }
        }

        @Override public void endElement(String uri, String local, String qName) {
            if (--depth == 0) complete = true;
        }

        private void record(Attributes a) throws SAXException {
            int kind = metric(a.getValue("type"));
            if (kind < 0) return;
            String raw = a.getValue("value");
            if (raw == null) return;
            int stage = -1;
            double value = 0;
            if (kind == SLEEP) {
                stage = stage(raw);
                if (stage < 0) return;
            } else {
                value = quantity(kind, raw, a.getValue("unit"));
                if (!Double.isFinite(value) || value < (kind == REST ? 1 : 0)
                        || value > MAX[kind]) return;
            }
            Stamp start = stamp(a.getValue("startDate"));
            if (start == null) return;
            String endText = a.getValue("endDate");
            Stamp end = endText == null && kind != SLEEP ? start : stamp(endText);
            if (end == null || end.time < start.time) return;
            LocalDate date = start.date;
            if (kind == SLEEP) {
                if (end.time == start.time || end.time - start.time > 86400) return;
                // Keep evening fragments together with the following morning.
                date = end.date;
                if (start.date.equals(end.date) && start.hour >= 12) date = date.plusDays(1);
            }
            if (date.isAfter(today) || date.getYear() > 9999) return;
            Source src = source(date, a.getValue("sourceName"), a.getValue("device"));
            if (kind == SLEEP) {
                if (++intervals > MAX_SLEEP_INTERVALS) {
                    throw new SAXException("Sleep interval limit exceeded");
                }
                if (src.sleep == null) src.sleep = new Sleep();
                src.sleep.add(start.time, end.time, stage);
            } else {
                src.sum[kind] += value;
                src.count[kind]++;
            }
        }

        private Source source(LocalDate date, String name, String device) throws SAXException {
            Day day = days.get(date);
            if (day == null) {
                if (days.size() >= MAX_DAYS) throw new SAXException("Day limit exceeded");
                days.put(date, day = new Day());
            }
            // Device descriptions can include a changing HKDevice object address.
            // Use a stable fallback when the exporter omitted sourceName.
            if (name == null || name.isEmpty()) name = deviceName(device);
            boolean watch = hasWatch(name) || hasWatch(device);
            for (Source s : day.sources) {
                if (s.watch == watch && s.name.equals(name)) return s;
            }
            if (day.sources.size() >= MAX_SOURCES_PER_DAY || ++buckets > MAX_BUCKETS
                    || name.length() > MAX_NAME_CHARS - nameChars) {
                throw new SAXException("Source limit exceeded");
            }
            nameChars += name.length();
            Source result = new Source(name, watch);
            day.sources.add(result);
            return result;
        }

        List<Map<String, Object>> rows() {
            List<Map<String, Object>> result = new ArrayList<>(days.size());
            for (Map.Entry<LocalDate, Day> entry : days.entrySet()) {
                Map<String, Object> row = new LinkedHashMap<>();
                row.put("date", entry.getKey().toString());
                entry.getValue().write(row);
                if (row.size() > 1) result.add(row);
            }
            return result;
        }
    }

    private static String deviceName(String device) {
        if (device == null) return "";
        int start = device.indexOf("name:");
        if (start < 0) return device;
        int end = device.indexOf(", software:", start);
        return end < 0 ? device.substring(start) : device.substring(start, end);
    }

    private static boolean hasWatch(String text) {
        if (text == null) return false;
        for (int i = 0; i <= text.length() - 5; i++) {
            char c = text.charAt(i);
            if ((c == 'W' || c == 'w') && text.regionMatches(true, i, "watch", 0, 5)) {
                return true;
            }
        }
        return false;
    }

    private static int metric(String type) {
        if (type == null) return -1;
        switch (type) {
            case Q + "StepCount": return STEPS;
            case Q + "AppleExerciseTime": return EXERCISE;
            case Q + "ActiveEnergyBurned": return ENERGY;
            case Q + "RestingHeartRate": return REST;
            case Q + "HeartRateVariabilitySDNN": return HRV;
            case Q + "OxygenSaturation": return OXYGEN;
            case "HKCategoryTypeIdentifierSleepAnalysis": return SLEEP;
            default: return -1;
        }
    }

    private static int stage(String value) {
        if (value.startsWith(SLEEP_VALUE)) value = value.substring(SLEEP_VALUE.length());
        switch (value) {
            case "Asleep": case "AsleepUnspecified": return 0;
            case "AsleepCore": return 1;
            case "AsleepREM": return 2;
            case "AsleepDeep": return 3;
            default: return -1;
        }
    }

    private static double quantity(int kind, String raw, String unit) {
        if (raw.isEmpty() || raw.length() > 64) return Double.NaN;
        double v;
        try {
            v = Double.parseDouble(raw);
        } catch (NumberFormatException ex) {
            return Double.NaN;
        }
        boolean omitted = unit == null || unit.isEmpty();
        switch (kind) {
            case STEPS:
                if (omitted || "count".equals(unit)) return v;
                break;
            case EXERCISE:
                if (omitted || "min".equals(unit)) return v;
                break;
            case ENERGY:
                if (omitted || "kcal".equalsIgnoreCase(unit)) return v;
                if ("kJ".equalsIgnoreCase(unit)) return v / 4.184;
                break;
            case REST:
                if (omitted || "count/min".equals(unit) || "bpm".equalsIgnoreCase(unit)) return v;
                break;
            case HRV:
                if (omitted || "ms".equals(unit)) return v;
                if ("s".equals(unit)) return v * 1000;
                break;
            case OXYGEN:
                if (omitted || "%".equals(unit) || "count".equals(unit)) {
                    return v <= 1 ? v * 100 : v;
                }
                break;
            default: break;
        }
        return Double.NaN;
    }

    private static final class Stamp {
        final LocalDate date;
        final int hour;
        final long time;
        Stamp(LocalDate date, int hour, long time) {
            this.date = date;
            this.hour = hour;
            this.time = time;
        }
    }

    // Fixed-width Apple timestamps. Keep the local date and compare UTC seconds.
    private static Stamp stamp(String s) {
        if (s == null || (s.length() != 25 && s.length() != 26)
                || s.charAt(4) != '-' || s.charAt(7) != '-' || s.charAt(10) != ' '
                || s.charAt(13) != ':' || s.charAt(16) != ':' || s.charAt(19) != ' '
                || (s.charAt(20) != '+' && s.charAt(20) != '-')
                || (s.length() == 26 && s.charAt(23) != ':')) return null;
        int year = digits(s, 0, 4), month = digits(s, 5, 2), day = digits(s, 8, 2);
        int h = digits(s, 11, 2), m = digits(s, 14, 2), sec = digits(s, 17, 2);
        int oh = digits(s, 21, 2), om = digits(s, s.length() - 2, 2);
        if (year < 1 || h < 0 || h > 23 || m < 0 || m > 59 || sec < 0 || sec > 59
                || oh < 0 || oh > 18 || om < 0 || om > 59 || (oh == 18 && om != 0)) return null;
        try {
            LocalDate date = LocalDate.of(year, month, day);
            int offset = (oh * 60 + om) * (s.charAt(20) == '-' ? -1 : 1);
            return new Stamp(date, h, date.toEpochDay() * 86400 + h * 3600
                    + (m - offset) * 60 + sec);
        } catch (DateTimeException ex) {
            return null;
        }
    }

    private static int digits(String s, int pos, int n) {
        int result = 0;
        for (int i = pos; i < pos + n; i++) {
            int v = s.charAt(i) - '0';
            if (v < 0 || v > 9) return -1;
            result = 10 * result + v;
        }
        return result;
    }

    private static final class Source {
        final String name;
        final boolean watch;
        final double[] sum = new double[SLEEP];
        final long[] count = new long[SLEEP];
        Sleep sleep;

        Source(String name, boolean watch) {
            this.name = name;
            this.watch = watch;
        }

        boolean preferred(Source best, double score, double bestScore) {
            if (best == null) return true;
            if (watch != best.watch) return watch;
            if (score != bestScore) return score > bestScore;
            return name.compareTo(best.name) < 0;
        }
    }

    private static final class Day {
        final List<Source> sources = new ArrayList<>(2);

        void write(Map<String, Object> row) {
            for (int k = 0; k < SLEEP; k++) {
                Source best = null;
                double bestScore = 0;
                for (Source s : sources) {
                    if (s.count[k] == 0 || (k < REST && s.sum[k] > MAX[k])) continue;
                    double score = k < REST ? s.sum[k] : s.count[k];
                    if (s.preferred(best, score, bestScore)) {
                        best = s;
                        bestScore = score;
                    }
                }
                if (best == null) continue;
                if (k == STEPS || k == EXERCISE) row.put(KEYS[k], (int) Math.round(best.sum[k]));
                else if (k == ENERGY) row.put(KEYS[k], best.sum[k]);
                else row.put(KEYS[k], best.sum[k] / best.count[k]);
            }
            Source best = null;
            int[] seconds = null;
            for (Source s : sources) {
                if (s.sleep == null) continue;
                int[] candidate = s.sleep.seconds();
                if (candidate[0] > 86400) continue;
                if (s.preferred(best, candidate[0], seconds == null ? 0 : seconds[0])) {
                    best = s;
                    seconds = candidate;
                }
            }
            if (seconds == null) return;
            int total = (seconds[0] + 30) / 60;
            row.put(STAGES[0], total);
            // Round cumulative boundaries so rounded stages cannot exceed total.
            int elapsed = 0, written = 0;
            for (int i = 1; i < STAGES.length; i++) {
                if (seconds[i] == 0) continue;
                elapsed += seconds[i];
                int minutes = (elapsed + 30) / 60;
                row.put(STAGES[i], minutes - written);
                written = minutes;
            }
        }
    }

    private static final class Sleep {
        // Low bits contain the stage and end flag. Sorting handles arbitrary XML order.
        long[] events = new long[8];
        int size;

        void add(long start, long end, int stage) {
            if (size == events.length) events = Arrays.copyOf(events, size * 2);
            events[size++] = (start << 3) | (stage << 1);
            events[size++] = (end << 3) | (stage << 1) | 1;
        }

        int[] seconds() {
            Arrays.sort(events, 0, size);
            int[] active = new int[4], result = new int[4];
            long last = events[0] >> 3;
            for (int i = 0; i < size; i++) {
                long event = events[i], now = event >> 3;
                // A specific stage wins over generic sleep. Resolve conflicts
                // consistently as Deep, REM, Core, then unspecified.
                for (int stage = 3; stage >= 0; stage--) {
                    if (active[stage] == 0) continue;
                    int delta = (int) (now - last);
                    result[0] += delta;
                    if (stage != 0) result[stage] += delta;
                    break;
                }
                active[(int) (event >> 1) & 3] += (event & 1) == 0 ? 1 : -1;
                last = now;
            }
            return result;
        }
    }
}
