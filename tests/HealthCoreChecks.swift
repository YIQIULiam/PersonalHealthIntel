import Foundation

@main
enum HealthCoreChecks {
    static func main() throws {
        let profile = UserProfile()
        precondition(profile.birthYear == 0 && profile.bmi == 0 && profile.healthGoals.isEmpty)
        precondition(profile.summary == "基础信息待补充")
        // Synthetic identifiers only. The area code is deliberately invalid.
        let syntheticID = "000000" + "20000101" + "000X"
        let syntheticPhone = "13" + String(repeating: "0", count: 9)
        let masked = PrivacySanitizer.sanitize(text: "证件\(syntheticID)，电话\(syntheticPhone)", profile: profile)
        precondition(masked == "证件[身份证号已脱敏]，电话[手机号已脱敏]")
        let day = HealthDay.key()
        let table = "date,steps,deep_sleep_mins\n2024-02-30,50,12\n\(day),0,12"
        let (rows, summary) = try WearableCSVJSONParser.parseCSV(data: Data(table.utf8))
        precondition(summary.importedDays == 1 && rows[0].steps == 0 && rows[0].deepSleepMins == 12)
        precondition(rows[0].sleepTotalMins == nil && rows[0].avgHeartRate == nil)
        let record = LabResult(itemName: "空腹血糖", normalizedName: "", valueText: "90",
                               unit: "mg/dL", testDate: day)
        precondition(LabItemNormalizer.enrich(record).abnormalFlag != .criticalHigh)
        let url = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString + ".xml")
        defer { try? FileManager.default.removeItem(at: url) }
        let xml = """
        <HealthData>
        <Record type="HKCategoryTypeIdentifierSleepAnalysis" startDate="\(day) 01:30:00 -0700" endDate="\(day) 02:30:00 -0800" value="AsleepDeep"/>
        """
        try Data((xml + "</HealthData>").utf8).write(to: url)
        let (metrics, _) = try AppleHealthXMLParser.parseFile(at: url)
        precondition(metrics.first?.deepSleepMins == 120)
        try Data(xml.utf8).write(to: url)
        do {
            _ = try AppleHealthXMLParser.parseFile(at: url)
            fatalError("A truncated export must not be partially imported")
        } catch WearableParseError.invalidFormat(_) { }
        print("Health core checks passed")
    }
}
