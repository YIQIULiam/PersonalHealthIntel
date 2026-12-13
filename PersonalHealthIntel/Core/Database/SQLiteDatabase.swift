import Foundation
import SQLite3

private let SQLITE_TRANSIENT_DESTRUCTOR = unsafeBitCast(-1, to: sqlite3_destructor_type.self)

enum DatabaseError: LocalizedError {
    case openFailed(String)
    case prepareFailed(String)
    case stepFailed(String)

    var errorDescription: String? {
        switch self {
        case .openFailed(let msg): return "本地数据库打开失败: \(msg)"
        case .prepareFailed(let msg): return "SQL 预处理失败: \(msg)"
        case .stepFailed(let msg): return "SQL 执行失败: \(msg)"
        }
    }
}

/// 原生 SQLite3 异步并发安全数据库引擎（100% 存储在 iPhone 本地沙盒并禁止云端自动备份）
actor SQLiteDatabase {
    private let db: OpaquePointer
    let storageDirectory: URL
    let databaseURL: URL

    init() throws {
        let fileManager = FileManager.default
        let appSupport = try fileManager.url(
            for: .applicationSupportDirectory,
            in: .userDomainMask,
            appropriateFor: nil,
            create: true
        )
        var dir = appSupport.appendingPathComponent("PersonalHealthIntel", isDirectory: true)
        if !fileManager.fileExists(atPath: dir.path) {
            try fileManager.createDirectory(at: dir, withIntermediateDirectories: true)
        }
        // 标记禁止自动同步到 iCloud 备份，确保纯本地隐私
        var resourceValues = URLResourceValues()
        resourceValues.isExcludedFromBackup = true
        try? dir.setResourceValues(resourceValues)

        let recordsDir = dir.appendingPathComponent("Records", isDirectory: true)
        if !fileManager.fileExists(atPath: recordsDir.path) {
            try fileManager.createDirectory(at: recordsDir, withIntermediateDirectories: true)
        }

        self.storageDirectory = dir
        self.databaseURL = dir.appendingPathComponent("health_intel.sqlite")

        var pointer: OpaquePointer?
        let flags = SQLITE_OPEN_CREATE | SQLITE_OPEN_READWRITE | SQLITE_OPEN_FULLMUTEX
        if sqlite3_open_v2(databaseURL.path, &pointer, flags, nil) != SQLITE_OK || pointer == nil {
            let msg = pointer.flatMap { String(cString: sqlite3_errmsg($0)) } ?? "未知错误"
            sqlite3_close(pointer)
            throw DatabaseError.openFailed(msg)
        }
        let validPointer = pointer!
        self.db = validPointer

        try Self.executeRaw(on: validPointer, sql: "PRAGMA foreign_keys = ON;")
        try Self.executeRaw(on: validPointer, sql: "PRAGMA journal_mode = WAL;")
        try Self.createTablesIfNeeded(on: validPointer)
    }

    deinit {
        sqlite3_close(db)
    }

    // MARK: - Schema 初始化

    private static func createTablesIfNeeded(on db: OpaquePointer?) throws {
        let ddl = """
        CREATE TABLE IF NOT EXISTS user_profile (
            id INTEGER PRIMARY KEY,
            nickname TEXT NOT NULL,
            real_name TEXT NOT NULL,
            birth_year INTEGER NOT NULL,
            gender TEXT NOT NULL,
            blood_type TEXT NOT NULL,
            height_cm REAL NOT NULL,
            weight_kg REAL NOT NULL,
            allergies_json TEXT NOT NULL,
            chronic_json TEXT NOT NULL,
            family_json TEXT NOT NULL,
            sleep_habit TEXT NOT NULL,
            diet_habit TEXT NOT NULL,
            exercise_habit TEXT NOT NULL,
            smoking_alcohol TEXT NOT NULL,
            occupation_stress TEXT NOT NULL,
            health_goals TEXT NOT NULL,
            updated_at REAL NOT NULL
        );

        CREATE TABLE IF NOT EXISTS medical_records (
            id INTEGER PRIMARY KEY AUTOINCREMENT,
            record_type TEXT NOT NULL,
            visit_date TEXT NOT NULL,
            hospital_name TEXT NOT NULL,
            department TEXT NOT NULL,
            doctor_name TEXT NOT NULL,
            chief_complaint TEXT NOT NULL,
            diagnosis TEXT NOT NULL,
            summary TEXT NOT NULL,
            local_file_path TEXT NOT NULL,
            preview_paths_json TEXT NOT NULL,
            mime_type TEXT NOT NULL,
            status TEXT NOT NULL,
            created_at REAL NOT NULL
        );
        CREATE INDEX IF NOT EXISTS idx_records_visit_date ON medical_records(visit_date);

        CREATE TABLE IF NOT EXISTS lab_results (
            id INTEGER PRIMARY KEY AUTOINCREMENT,
            medical_record_id INTEGER NOT NULL,
            category TEXT NOT NULL,
            item_name TEXT NOT NULL,
            normalized_name TEXT NOT NULL,
            value_numeric REAL,
            value_text TEXT NOT NULL,
            unit TEXT NOT NULL,
            ref_low REAL,
            ref_high REAL,
            ref_range_text TEXT NOT NULL,
            abnormal_flag TEXT NOT NULL,
            test_date TEXT NOT NULL,
            notes TEXT NOT NULL,
            FOREIGN KEY(medical_record_id) REFERENCES medical_records(id) ON DELETE CASCADE
        );
        CREATE INDEX IF NOT EXISTS idx_labs_record_id ON lab_results(medical_record_id);
        CREATE INDEX IF NOT EXISTS idx_labs_norm_name ON lab_results(normalized_name);

        CREATE TABLE IF NOT EXISTS wearable_metrics (
            date TEXT PRIMARY KEY,
            source TEXT NOT NULL,
            resting_hr REAL,
            avg_hr REAL,
            max_hr REAL,
            min_hr REAL,
            hrv_ms REAL,
            sleep_total_mins INTEGER,
            deep_sleep_mins INTEGER,
            rem_sleep_mins INTEGER,
            light_sleep_mins INTEGER,
            awake_mins INTEGER,
            spo2_avg REAL,
            spo2_min REAL,
            steps INTEGER,
            active_calories REAL,
            exercise_mins INTEGER,
            updated_at REAL NOT NULL
        );

        CREATE TABLE IF NOT EXISTS symptom_logs (
            id INTEGER PRIMARY KEY AUTOINCREMENT,
            logged_date TEXT NOT NULL,
            symptom_name TEXT NOT NULL,
            body_part TEXT NOT NULL,
            severity INTEGER NOT NULL,
            duration TEXT NOT NULL,
            notes TEXT NOT NULL,
            created_at REAL NOT NULL
        );

        CREATE TABLE IF NOT EXISTS medication_records (
            id INTEGER PRIMARY KEY AUTOINCREMENT,
            name TEXT NOT NULL,
            category TEXT NOT NULL,
            dosage TEXT NOT NULL,
            frequency TEXT NOT NULL,
            start_date TEXT NOT NULL,
            end_date TEXT NOT NULL,
            is_active INTEGER NOT NULL,
            purpose TEXT NOT NULL,
            created_at REAL NOT NULL
        );

        CREATE TABLE IF NOT EXISTS health_reports (
            id INTEGER PRIMARY KEY AUTOINCREMENT,
            created_at REAL NOT NULL,
            window_days INTEGER NOT NULL,
            risk_level TEXT NOT NULL,
            has_red_flags INTEGER NOT NULL,
            red_flags_json TEXT NOT NULL,
            overview_text TEXT NOT NULL,
            abnormal_items_json TEXT NOT NULL,
            action_plan_json TEXT NOT NULL,
            doctor_questions_json TEXT NOT NULL,
            context_meta_summary TEXT NOT NULL,
            model_used TEXT NOT NULL,
            privacy_redacted INTEGER NOT NULL
        );

        CREATE TABLE IF NOT EXISTS chat_sessions (
            id INTEGER PRIMARY KEY AUTOINCREMENT,
            title TEXT NOT NULL,
            updated_at REAL NOT NULL
        );

        CREATE TABLE IF NOT EXISTS chat_messages (
            id INTEGER PRIMARY KEY AUTOINCREMENT,
            session_id INTEGER NOT NULL,
            role TEXT NOT NULL,
            content TEXT NOT NULL,
            created_at REAL NOT NULL,
            FOREIGN KEY(session_id) REFERENCES chat_sessions(id) ON DELETE CASCADE
        );
        """
        try executeRaw(on: db, sql: ddl)
    }

    private static func executeRaw(on db: OpaquePointer?, sql: String) throws {
        var errMsg: UnsafeMutablePointer<CChar>?
        if sqlite3_exec(db, sql, nil, nil, &errMsg) != SQLITE_OK {
            let msg = errMsg.map { String(cString: $0) } ?? "SQLite 执行异常"
            sqlite3_free(errMsg)
            throw DatabaseError.stepFailed(msg)
        }
    }

    private func prepare(_ sql: String) throws -> OpaquePointer {
        var stmt: OpaquePointer?
        if sqlite3_prepare_v2(db, sql, -1, &stmt, nil) != SQLITE_OK || stmt == nil {
            let msg = String(cString: sqlite3_errmsg(db))
            throw DatabaseError.prepareFailed(msg)
        }
        return stmt!
    }

    private func step(_ stmt: OpaquePointer) throws -> Int32 {
        let status = sqlite3_step(stmt)
        guard status == SQLITE_DONE || status == SQLITE_ROW else {
            throw DatabaseError.stepFailed(String(cString: sqlite3_errmsg(db)))
        }
        return status
    }

    private func bindText(_ stmt: OpaquePointer, _ index: Int32, _ value: String) {
        sqlite3_bind_text(stmt, index, value, -1, SQLITE_TRANSIENT_DESTRUCTOR)
    }

    private func bindOptionalDouble(_ stmt: OpaquePointer, _ index: Int32, _ value: Double?) {
        if let value {
            sqlite3_bind_double(stmt, index, value)
        } else {
            sqlite3_bind_null(stmt, index)
        }
    }

    private func bindOptionalInt(_ stmt: OpaquePointer, _ index: Int32, _ value: Int?) {
        if let value {
            sqlite3_bind_int64(stmt, index, sqlite3_int64(value))
        } else {
            sqlite3_bind_null(stmt, index)
        }
    }

    private func colString(_ stmt: OpaquePointer, _ index: Int32) -> String {
        guard let ptr = sqlite3_column_text(stmt, index) else { return "" }
        return String(cString: ptr)
    }

    private func colOptionalDouble(_ stmt: OpaquePointer, _ index: Int32) -> Double? {
        if sqlite3_column_type(stmt, index) == SQLITE_NULL { return nil }
        return sqlite3_column_double(stmt, index)
    }

    private func colOptionalInt(_ stmt: OpaquePointer, _ index: Int32) -> Int? {
        if sqlite3_column_type(stmt, index) == SQLITE_NULL { return nil }
        return Int(sqlite3_column_int64(stmt, index))
    }

    private func encodeJSON<T: Encodable>(_ value: T, fallback: String = "[]") -> String {
        guard let data = try? JSONEncoder().encode(value),
              let str = String(data: data, encoding: .utf8) else {
            return fallback
        }
        return str
    }

    private func decodeJSON<T: Decodable>(_ type: T.Type, from raw: String, fallback: T) -> T {
        guard let data = raw.data(using: .utf8),
              let decoded = try? JSONDecoder().decode(T.self, from: data) else {
            return fallback
        }
        return decoded
    }

    // MARK: - 1. UserProfile CRUD

    func fetchOrCreateProfile() throws -> UserProfile {
        let sql = "SELECT * FROM user_profile WHERE id = 1 LIMIT 1;"
        let stmt = try prepare(sql)
        defer { sqlite3_finalize(stmt) }

        if try step(stmt) == SQLITE_ROW {
            return UserProfile(
                id: 1,
                nickname: colString(stmt, 1),
                realName: colString(stmt, 2),
                birthYear: Int(sqlite3_column_int(stmt, 3)),
                gender: colString(stmt, 4),
                bloodType: colString(stmt, 5),
                heightCm: sqlite3_column_double(stmt, 6),
                weightKg: sqlite3_column_double(stmt, 7),
                allergies: decodeJSON([String].self, from: colString(stmt, 8), fallback: []),
                chronicConditions: decodeJSON([String].self, from: colString(stmt, 9), fallback: []),
                familyHistory: decodeJSON([String].self, from: colString(stmt, 10), fallback: []),
                sleepHabit: colString(stmt, 11),
                dietHabit: colString(stmt, 12),
                exerciseHabit: colString(stmt, 13),
                smokingAlcohol: colString(stmt, 14),
                occupationStress: colString(stmt, 15),
                healthGoals: colString(stmt, 16),
                updatedAt: sqlite3_column_double(stmt, 17)
            )
        }

        let initial = UserProfile()
        try saveProfile(initial)
        return initial
    }

    func saveProfile(_ profile: UserProfile) throws {
        let sql = """
        INSERT OR REPLACE INTO user_profile (
            id, nickname, real_name, birth_year, gender, blood_type,
            height_cm, weight_kg, allergies_json, chronic_json, family_json,
            sleep_habit, diet_habit, exercise_habit, smoking_alcohol,
            occupation_stress, health_goals, updated_at
        ) VALUES (1, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?);
        """
        let stmt = try prepare(sql)
        defer { sqlite3_finalize(stmt) }

        bindText(stmt, 1, profile.nickname)
        bindText(stmt, 2, profile.realName)
        sqlite3_bind_int(stmt, 3, Int32(profile.birthYear))
        bindText(stmt, 4, profile.gender)
        bindText(stmt, 5, profile.bloodType)
        sqlite3_bind_double(stmt, 6, profile.heightCm)
        sqlite3_bind_double(stmt, 7, profile.weightKg)
        bindText(stmt, 8, encodeJSON(profile.allergies))
        bindText(stmt, 9, encodeJSON(profile.chronicConditions))
        bindText(stmt, 10, encodeJSON(profile.familyHistory))
        bindText(stmt, 11, profile.sleepHabit)
        bindText(stmt, 12, profile.dietHabit)
        bindText(stmt, 13, profile.exerciseHabit)
        bindText(stmt, 14, profile.smokingAlcohol)
        bindText(stmt, 15, profile.occupationStress)
        bindText(stmt, 16, profile.healthGoals)
        sqlite3_bind_double(stmt, 17, Date().timeIntervalSince1970)

        if sqlite3_step(stmt) != SQLITE_DONE {
            let msg = String(cString: sqlite3_errmsg(db))
            throw DatabaseError.stepFailed(msg)
        }
    }

    // MARK: - 2. 症状与用药 CRUD

    func fetchSymptoms() throws -> [SymptomLog] {
        let stmt = try prepare("SELECT * FROM symptom_logs ORDER BY logged_date DESC, created_at DESC;")
        defer { sqlite3_finalize(stmt) }
        var list: [SymptomLog] = []
        while try step(stmt) == SQLITE_ROW {
            list.append(
                SymptomLog(
                    id: sqlite3_column_int64(stmt, 0),
                    loggedDate: colString(stmt, 1),
                    symptomName: colString(stmt, 2),
                    bodyPart: colString(stmt, 3),
                    severity: Int(sqlite3_column_int(stmt, 4)),
                    duration: colString(stmt, 5),
                    notes: colString(stmt, 6),
                    createdAt: sqlite3_column_double(stmt, 7)
                )
            )
        }
        return list
    }

    func insertSymptom(_ item: SymptomLog) throws {
        let sql = """
        INSERT INTO symptom_logs (logged_date, symptom_name, body_part, severity, duration, notes, created_at)
        VALUES (?, ?, ?, ?, ?, ?, ?);
        """
        let stmt = try prepare(sql)
        defer { sqlite3_finalize(stmt) }
        bindText(stmt, 1, item.loggedDate)
        bindText(stmt, 2, item.symptomName)
        bindText(stmt, 3, item.bodyPart)
        sqlite3_bind_int(stmt, 4, Int32(item.severity))
        bindText(stmt, 5, item.duration)
        bindText(stmt, 6, item.notes)
        sqlite3_bind_double(stmt, 7, Date().timeIntervalSince1970)
        if sqlite3_step(stmt) != SQLITE_DONE {
            throw DatabaseError.stepFailed("插入症状失败")
        }
    }

    func deleteSymptom(id: Int64) throws {
        let stmt = try prepare("DELETE FROM symptom_logs WHERE id = ?;")
        defer { sqlite3_finalize(stmt) }
        sqlite3_bind_int64(stmt, 1, id)
        _ = try step(stmt)
    }

    func fetchMedications() throws -> [MedicationRecord] {
        let stmt = try prepare("SELECT * FROM medication_records ORDER BY is_active DESC, created_at DESC;")
        defer { sqlite3_finalize(stmt) }
        var list: [MedicationRecord] = []
        while try step(stmt) == SQLITE_ROW {
            let catRaw = colString(stmt, 2)
            list.append(
                MedicationRecord(
                    id: sqlite3_column_int64(stmt, 0),
                    name: colString(stmt, 1),
                    category: MedicationCategory(rawValue: catRaw) ?? .supplement,
                    dosage: colString(stmt, 3),
                    frequency: colString(stmt, 4),
                    startDate: colString(stmt, 5),
                    endDate: colString(stmt, 6),
                    isActive: sqlite3_column_int(stmt, 7) == 1,
                    purpose: colString(stmt, 8),
                    createdAt: sqlite3_column_double(stmt, 9)
                )
            )
        }
        return list
    }

    func upsertMedication(_ item: MedicationRecord) throws {
        if item.id == 0 {
            let sql = """
            INSERT INTO medication_records (name, category, dosage, frequency, start_date, end_date, is_active, purpose, created_at)
            VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?);
            """
            let stmt = try prepare(sql)
            defer { sqlite3_finalize(stmt) }
            bindText(stmt, 1, item.name)
            bindText(stmt, 2, item.category.rawValue)
            bindText(stmt, 3, item.dosage)
            bindText(stmt, 4, item.frequency)
            bindText(stmt, 5, item.startDate)
            bindText(stmt, 6, item.endDate)
            sqlite3_bind_int(stmt, 7, item.isActive ? 1 : 0)
            bindText(stmt, 8, item.purpose)
            sqlite3_bind_double(stmt, 9, Date().timeIntervalSince1970)
            if sqlite3_step(stmt) != SQLITE_DONE {
                throw DatabaseError.stepFailed("保存药物/补剂失败")
            }
        } else {
            let sql = """
            UPDATE medication_records
            SET name = ?, category = ?, dosage = ?, frequency = ?, start_date = ?, end_date = ?, is_active = ?, purpose = ?
            WHERE id = ?;
            """
            let stmt = try prepare(sql)
            defer { sqlite3_finalize(stmt) }
            bindText(stmt, 1, item.name)
            bindText(stmt, 2, item.category.rawValue)
            bindText(stmt, 3, item.dosage)
            bindText(stmt, 4, item.frequency)
            bindText(stmt, 5, item.startDate)
            bindText(stmt, 6, item.endDate)
            sqlite3_bind_int(stmt, 7, item.isActive ? 1 : 0)
            bindText(stmt, 8, item.purpose)
            sqlite3_bind_int64(stmt, 9, item.id)
            if sqlite3_step(stmt) != SQLITE_DONE {
                throw DatabaseError.stepFailed("更新药物/补剂失败")
            }
        }
    }

    func deleteMedication(id: Int64) throws {
        let stmt = try prepare("DELETE FROM medication_records WHERE id = ?;")
        defer { sqlite3_finalize(stmt) }
        sqlite3_bind_int64(stmt, 1, id)
        _ = try step(stmt)
    }

    // MARK: - 3. 病历与指标 CRUD（支撑 Phase 2~4）

    func fetchRecordsWithLabs() throws -> [MedicalRecordWithLabs] {
        let stmt = try prepare("SELECT * FROM medical_records ORDER BY visit_date DESC, created_at DESC;")
        defer { sqlite3_finalize(stmt) }
        var records: [MedicalRecord] = []
        while try step(stmt) == SQLITE_ROW {
            records.append(
                MedicalRecord(
                    id: sqlite3_column_int64(stmt, 0),
                    recordType: MedicalRecordType(rawValue: colString(stmt, 1)) ?? .lab,
                    visitDate: colString(stmt, 2),
                    hospitalName: colString(stmt, 3),
                    department: colString(stmt, 4),
                    doctorName: colString(stmt, 5),
                    chiefComplaint: colString(stmt, 6),
                    diagnosis: colString(stmt, 7),
                    summary: colString(stmt, 8),
                    localFileRelativePath: colString(stmt, 9),
                    previewImageRelativePaths: decodeJSON([String].self, from: colString(stmt, 10), fallback: []),
                    mimeType: colString(stmt, 11),
                    status: colString(stmt, 12),
                    createdAt: sqlite3_column_double(stmt, 13)
                )
            )
        }
        return try records.map { rec in
            let labs = try fetchLabs(forRecordId: rec.id)
            return MedicalRecordWithLabs(record: rec, labResults: labs)
        }
    }

    func fetchLabs(forRecordId recordId: Int64) throws -> [LabResult] {
        let stmt = try prepare("SELECT * FROM lab_results WHERE medical_record_id = ? ORDER BY id ASC;")
        defer { sqlite3_finalize(stmt) }
        sqlite3_bind_int64(stmt, 1, recordId)
        var labs: [LabResult] = []
        while try step(stmt) == SQLITE_ROW {
            labs.append(
                LabResult(
                    id: sqlite3_column_int64(stmt, 0),
                    medicalRecordId: sqlite3_column_int64(stmt, 1),
                    category: colString(stmt, 2),
                    itemName: colString(stmt, 3),
                    normalizedName: colString(stmt, 4),
                    valueNumeric: colOptionalDouble(stmt, 5),
                    valueText: colString(stmt, 6),
                    unit: colString(stmt, 7),
                    refLow: colOptionalDouble(stmt, 8),
                    refHigh: colOptionalDouble(stmt, 9),
                    refRangeText: colString(stmt, 10),
                    abnormalFlag: AbnormalFlag(rawValue: colString(stmt, 11)) ?? .normal,
                    testDate: colString(stmt, 12),
                    notes: colString(stmt, 13)
                )
            )
        }
        return labs
    }

    func saveRecordWithLabs(record: MedicalRecord, labs: [LabResult]) throws -> Int64 {
        try Self.executeRaw(on: db, sql: "BEGIN TRANSACTION;")
        do {
            let recordId: Int64
            if record.id == 0 {
                let sql = """
                INSERT INTO medical_records (
                    record_type, visit_date, hospital_name, department, doctor_name,
                    chief_complaint, diagnosis, summary, local_file_path, preview_paths_json,
                    mime_type, status, created_at
                ) VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?);
                """
                let stmt = try prepare(sql)
                defer { sqlite3_finalize(stmt) }
                bindText(stmt, 1, record.recordType.rawValue)
                bindText(stmt, 2, record.visitDate)
                bindText(stmt, 3, record.hospitalName)
                bindText(stmt, 4, record.department)
                bindText(stmt, 5, record.doctorName)
                bindText(stmt, 6, record.chiefComplaint)
                bindText(stmt, 7, record.diagnosis)
                bindText(stmt, 8, record.summary)
                bindText(stmt, 9, record.localFileRelativePath)
                bindText(stmt, 10, encodeJSON(record.previewImageRelativePaths))
                bindText(stmt, 11, record.mimeType)
                bindText(stmt, 12, record.status)
                sqlite3_bind_double(stmt, 13, Date().timeIntervalSince1970)
                if sqlite3_step(stmt) != SQLITE_DONE {
                    throw DatabaseError.stepFailed("写入病历失败")
                }
                recordId = sqlite3_last_insert_rowid(db)
            } else {
                let sql = """
                UPDATE medical_records SET
                    record_type = ?, visit_date = ?, hospital_name = ?, department = ?, doctor_name = ?,
                    chief_complaint = ?, diagnosis = ?, summary = ?, local_file_path = ?, preview_paths_json = ?,
                    mime_type = ?, status = ?
                WHERE id = ?;
                """
                let stmt = try prepare(sql)
                defer { sqlite3_finalize(stmt) }
                bindText(stmt, 1, record.recordType.rawValue)
                bindText(stmt, 2, record.visitDate)
                bindText(stmt, 3, record.hospitalName)
                bindText(stmt, 4, record.department)
                bindText(stmt, 5, record.doctorName)
                bindText(stmt, 6, record.chiefComplaint)
                bindText(stmt, 7, record.diagnosis)
                bindText(stmt, 8, record.summary)
                bindText(stmt, 9, record.localFileRelativePath)
                bindText(stmt, 10, encodeJSON(record.previewImageRelativePaths))
                bindText(stmt, 11, record.mimeType)
                bindText(stmt, 12, record.status)
                sqlite3_bind_int64(stmt, 13, record.id)
                if sqlite3_step(stmt) != SQLITE_DONE {
                    throw DatabaseError.stepFailed("更新病历失败")
                }
                let delStmt = try prepare("DELETE FROM lab_results WHERE medical_record_id = ?;")
                defer { sqlite3_finalize(delStmt) }
                sqlite3_bind_int64(delStmt, 1, record.id)
                _ = try step(delStmt)
                recordId = record.id
            }

            let labSql = """
            INSERT INTO lab_results (
                medical_record_id, category, item_name, normalized_name, value_numeric,
                value_text, unit, ref_low, ref_high, ref_range_text, abnormal_flag, test_date, notes
            ) VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?);
            """
            for lab in labs {
                let lStmt = try prepare(labSql)
                defer { sqlite3_finalize(lStmt) }
                sqlite3_bind_int64(lStmt, 1, recordId)
                bindText(lStmt, 2, lab.category)
                bindText(lStmt, 3, lab.itemName)
                bindText(lStmt, 4, lab.normalizedName)
                bindOptionalDouble(lStmt, 5, lab.valueNumeric)
                bindText(lStmt, 6, lab.valueText)
                bindText(lStmt, 7, lab.unit)
                bindOptionalDouble(lStmt, 8, lab.refLow)
                bindOptionalDouble(lStmt, 9, lab.refHigh)
                bindText(lStmt, 10, lab.refRangeText)
                bindText(lStmt, 11, lab.abnormalFlag.rawValue)
                bindText(lStmt, 12, record.visitDate)
                bindText(lStmt, 13, lab.notes)
                if sqlite3_step(lStmt) != SQLITE_DONE {
                    throw DatabaseError.stepFailed("写入化验指标失败")
                }
            }

            try Self.executeRaw(on: db, sql: "COMMIT;")
            return recordId
        } catch {
            try? Self.executeRaw(on: db, sql: "ROLLBACK;")
            throw error
        }
    }

    func deleteRecord(id: Int64) throws {
        let stmt = try prepare("DELETE FROM medical_records WHERE id = ?;")
        defer { sqlite3_finalize(stmt) }
        sqlite3_bind_int64(stmt, 1, id)
        _ = try step(stmt)
    }

    // MARK: - 4. 穿戴指标与健康报告基础查询

    func fetchWearableMetrics(limit: Int = 90) throws -> [WearableMetric] {
        let stmt = try prepare("SELECT * FROM wearable_metrics ORDER BY date DESC LIMIT ?;")
        defer { sqlite3_finalize(stmt) }
        sqlite3_bind_int(stmt, 1, Int32(limit))
        var list: [WearableMetric] = []
        while try step(stmt) == SQLITE_ROW {
            list.append(
                WearableMetric(
                    date: colString(stmt, 0),
                    source: colString(stmt, 1),
                    restingHeartRate: colOptionalDouble(stmt, 2),
                    avgHeartRate: colOptionalDouble(stmt, 3),
                    maxHeartRate: colOptionalDouble(stmt, 4),
                    minHeartRate: colOptionalDouble(stmt, 5),
                    hrvMs: colOptionalDouble(stmt, 6),
                    sleepTotalMins: colOptionalInt(stmt, 7),
                    deepSleepMins: colOptionalInt(stmt, 8),
                    remSleepMins: colOptionalInt(stmt, 9),
                    lightSleepMins: colOptionalInt(stmt, 10),
                    awakeMins: colOptionalInt(stmt, 11),
                    spo2Avg: colOptionalDouble(stmt, 12),
                    spo2Min: colOptionalDouble(stmt, 13),
                    steps: colOptionalInt(stmt, 14),
                    activeCalories: colOptionalDouble(stmt, 15),
                    exerciseMins: colOptionalInt(stmt, 16),
                    updatedAt: sqlite3_column_double(stmt, 17)
                )
            )
        }
        return list
    }

    func upsertWearableMetrics(_ metrics: [WearableMetric]) throws {
        try Self.executeRaw(on: db, sql: "BEGIN TRANSACTION;")
        do {
            let sql = """
            INSERT INTO wearable_metrics (
                date, source, resting_hr, avg_hr, max_hr, min_hr, hrv_ms,
                sleep_total_mins, deep_sleep_mins, rem_sleep_mins, light_sleep_mins, awake_mins,
                spo2_avg, spo2_min, steps, active_calories, exercise_mins, updated_at
            ) VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?)
            ON CONFLICT(date) DO UPDATE SET
                source = excluded.source,
                resting_hr = COALESCE(excluded.resting_hr, wearable_metrics.resting_hr),
                avg_hr = COALESCE(excluded.avg_hr, wearable_metrics.avg_hr),
                max_hr = COALESCE(excluded.max_hr, wearable_metrics.max_hr),
                min_hr = COALESCE(excluded.min_hr, wearable_metrics.min_hr),
                hrv_ms = COALESCE(excluded.hrv_ms, wearable_metrics.hrv_ms),
                sleep_total_mins = COALESCE(excluded.sleep_total_mins, wearable_metrics.sleep_total_mins),
                deep_sleep_mins = COALESCE(excluded.deep_sleep_mins, wearable_metrics.deep_sleep_mins),
                rem_sleep_mins = COALESCE(excluded.rem_sleep_mins, wearable_metrics.rem_sleep_mins),
                light_sleep_mins = COALESCE(excluded.light_sleep_mins, wearable_metrics.light_sleep_mins),
                awake_mins = COALESCE(excluded.awake_mins, wearable_metrics.awake_mins),
                spo2_avg = COALESCE(excluded.spo2_avg, wearable_metrics.spo2_avg),
                spo2_min = COALESCE(excluded.spo2_min, wearable_metrics.spo2_min),
                steps = COALESCE(excluded.steps, wearable_metrics.steps),
                active_calories = COALESCE(excluded.active_calories, wearable_metrics.active_calories),
                exercise_mins = COALESCE(excluded.exercise_mins, wearable_metrics.exercise_mins),
                updated_at = excluded.updated_at;
            """
            let stmt = try prepare(sql)
            defer { sqlite3_finalize(stmt) }
            for m in metrics {
                sqlite3_reset(stmt)
                sqlite3_clear_bindings(stmt)
                bindText(stmt, 1, m.date)
                bindText(stmt, 2, m.source)
                bindOptionalDouble(stmt, 3, m.restingHeartRate)
                bindOptionalDouble(stmt, 4, m.avgHeartRate)
                bindOptionalDouble(stmt, 5, m.maxHeartRate)
                bindOptionalDouble(stmt, 6, m.minHeartRate)
                bindOptionalDouble(stmt, 7, m.hrvMs)
                bindOptionalInt(stmt, 8, m.sleepTotalMins)
                bindOptionalInt(stmt, 9, m.deepSleepMins)
                bindOptionalInt(stmt, 10, m.remSleepMins)
                bindOptionalInt(stmt, 11, m.lightSleepMins)
                bindOptionalInt(stmt, 12, m.awakeMins)
                bindOptionalDouble(stmt, 13, m.spo2Avg)
                bindOptionalDouble(stmt, 14, m.spo2Min)
                bindOptionalInt(stmt, 15, m.steps)
                bindOptionalDouble(stmt, 16, m.activeCalories)
                bindOptionalInt(stmt, 17, m.exerciseMins)
                sqlite3_bind_double(stmt, 18, Date().timeIntervalSince1970)
                if sqlite3_step(stmt) != SQLITE_DONE {
                    throw DatabaseError.stepFailed("穿戴指标写入失败")
                }
            }
            try Self.executeRaw(on: db, sql: "COMMIT;")
        } catch {
            try? Self.executeRaw(on: db, sql: "ROLLBACK;")
            throw error
        }
    }

    func deleteWearableMetric(date: String) throws {
        let stmt = try prepare("DELETE FROM wearable_metrics WHERE date = ?;")
        defer { sqlite3_finalize(stmt) }
        bindText(stmt, 1, date)
        _ = try step(stmt)
    }

    func fetchReports() throws -> [HealthReport] {
        let stmt = try prepare("SELECT * FROM health_reports ORDER BY created_at DESC;")
        defer { sqlite3_finalize(stmt) }
        var list: [HealthReport] = []
        while try step(stmt) == SQLITE_ROW {
            list.append(
                HealthReport(
                    id: sqlite3_column_int64(stmt, 0),
                    createdAt: sqlite3_column_double(stmt, 1),
                    windowDays: Int(sqlite3_column_int(stmt, 2)),
                    riskLevel: colString(stmt, 3),
                    hasRedFlags: sqlite3_column_int(stmt, 4) == 1,
                    redFlags: decodeJSON([String].self, from: colString(stmt, 5), fallback: []),
                    overviewText: colString(stmt, 6),
                    abnormalItems: decodeJSON([AbnormalCorrelationItem].self, from: colString(stmt, 7), fallback: []),
                    actionPlan: decodeJSON(ActionPlanPayload.self, from: colString(stmt, 8), fallback: ActionPlanPayload()),
                    doctorQuestions: decodeJSON([String].self, from: colString(stmt, 9), fallback: []),
                    contextMetaSummary: colString(stmt, 10),
                    modelUsed: colString(stmt, 11),
                    privacyRedacted: sqlite3_column_int(stmt, 12) == 1
                )
            )
        }
        return list
    }

    func insertReport(_ report: HealthReport) throws -> Int64 {
        let sql = """
        INSERT INTO health_reports (
            created_at, window_days, risk_level, has_red_flags, red_flags_json,
            overview_text, abnormal_items_json, action_plan_json, doctor_questions_json,
            context_meta_summary, model_used, privacy_redacted
        ) VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?);
        """
        let stmt = try prepare(sql)
        defer { sqlite3_finalize(stmt) }
        sqlite3_bind_double(stmt, 1, Date().timeIntervalSince1970)
        sqlite3_bind_int(stmt, 2, Int32(report.windowDays))
        bindText(stmt, 3, report.riskLevel)
        sqlite3_bind_int(stmt, 4, report.hasRedFlags ? 1 : 0)
        bindText(stmt, 5, encodeJSON(report.redFlags))
        bindText(stmt, 6, report.overviewText)
        bindText(stmt, 7, encodeJSON(report.abnormalItems))
        bindText(stmt, 8, encodeJSON(report.actionPlan, fallback: "{}"))
        bindText(stmt, 9, encodeJSON(report.doctorQuestions))
        bindText(stmt, 10, report.contextMetaSummary)
        bindText(stmt, 11, report.modelUsed)
        sqlite3_bind_int(stmt, 12, report.privacyRedacted ? 1 : 0)
        if sqlite3_step(stmt) != SQLITE_DONE {
            throw DatabaseError.stepFailed("保存评估报告失败")
        }
        return sqlite3_last_insert_rowid(db)
    }

    func deleteReport(id: Int64) throws {
        let stmt = try prepare("DELETE FROM health_reports WHERE id = ?;")
        defer { sqlite3_finalize(stmt) }
        sqlite3_bind_int64(stmt, 1, id)
        _ = try step(stmt)
    }

    // MARK: - 5. 健康问答会话与消息持久化 CRUD (Phase 4)

    func fetchChatSessions() throws -> [ChatSession] {
        let stmt = try prepare("SELECT id, title, updated_at FROM chat_sessions ORDER BY updated_at DESC;")
        defer { sqlite3_finalize(stmt) }
        var list: [ChatSession] = []
        while try step(stmt) == SQLITE_ROW {
            list.append(
                ChatSession(
                    id: sqlite3_column_int64(stmt, 0),
                    title: colString(stmt, 1),
                    updatedAt: sqlite3_column_double(stmt, 2)
                )
            )
        }
        return list
    }

    func createChatSession(title: String) throws -> ChatSession {
        let now = Date().timeIntervalSince1970
        let stmt = try prepare("INSERT INTO chat_sessions (title, updated_at) VALUES (?, ?);")
        defer { sqlite3_finalize(stmt) }
        bindText(stmt, 1, title)
        sqlite3_bind_double(stmt, 2, now)
        if sqlite3_step(stmt) != SQLITE_DONE {
            throw DatabaseError.stepFailed("创建对话失败")
        }
        return ChatSession(id: sqlite3_last_insert_rowid(db), title: title, updatedAt: now)
    }

    func updateChatSession(id: Int64, title: String) throws {
        let stmt = try prepare("UPDATE chat_sessions SET title = ?, updated_at = ? WHERE id = ?;")
        defer { sqlite3_finalize(stmt) }
        bindText(stmt, 1, title)
        sqlite3_bind_double(stmt, 2, Date().timeIntervalSince1970)
        sqlite3_bind_int64(stmt, 3, id)
        _ = try step(stmt)
    }

    func deleteChatSession(id: Int64) throws {
        let stmt = try prepare("DELETE FROM chat_sessions WHERE id = ?;")
        defer { sqlite3_finalize(stmt) }
        sqlite3_bind_int64(stmt, 1, id)
        _ = try step(stmt)
    }

    func fetchChatMessages(sessionId: Int64) throws -> [ChatMessage] {
        let stmt = try prepare("SELECT id, session_id, role, content, created_at FROM chat_messages WHERE session_id = ? ORDER BY created_at ASC, id ASC;")
        defer { sqlite3_finalize(stmt) }
        sqlite3_bind_int64(stmt, 1, sessionId)
        var list: [ChatMessage] = []
        while try step(stmt) == SQLITE_ROW {
            list.append(
                ChatMessage(
                    id: sqlite3_column_int64(stmt, 0),
                    sessionId: sqlite3_column_int64(stmt, 1),
                    role: colString(stmt, 2),
                    content: colString(stmt, 3),
                    createdAt: sqlite3_column_double(stmt, 4)
                )
            )
        }
        return list
    }

    func insertChatMessage(_ msg: ChatMessage) throws -> ChatMessage {
        let now = Date().timeIntervalSince1970
        let stmt = try prepare("INSERT INTO chat_messages (session_id, role, content, created_at) VALUES (?, ?, ?, ?);")
        defer { sqlite3_finalize(stmt) }
        sqlite3_bind_int64(stmt, 1, msg.sessionId)
        bindText(stmt, 2, msg.role)
        bindText(stmt, 3, msg.content)
        sqlite3_bind_double(stmt, 4, now)
        if sqlite3_step(stmt) != SQLITE_DONE {
            throw DatabaseError.stepFailed("保存消息失败")
        }
        let msgId = sqlite3_last_insert_rowid(db)

        let touchStmt = try prepare("UPDATE chat_sessions SET updated_at = ? WHERE id = ?;")
        defer { sqlite3_finalize(touchStmt) }
        sqlite3_bind_double(touchStmt, 1, now)
        sqlite3_bind_int64(touchStmt, 2, msg.sessionId)
        _ = try step(touchStmt)

        return ChatMessage(id: msgId, sessionId: msg.sessionId, role: msg.role, content: msg.content, createdAt: now)
    }
}
