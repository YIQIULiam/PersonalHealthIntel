import Foundation

extension HealthStore {
    // MARK: - 档案、症状与用药操作

    func saveProfile(_ updated: UserProfile) async {
        guard let database else { return }
        do {
            try await database.saveProfile(updated)
            self.profile = try await database.fetchOrCreateProfile()
            self.bannerNotice = "个人健康档案已安全保存至本机"
        } catch {
            self.bannerNotice = error.localizedDescription
        }
    }

    @discardableResult
    func addSymptom(_ item: SymptomLog) async -> Bool {
        guard let database else { return false }
        do {
            try await database.insertSymptom(item)
            self.symptoms = try await database.fetchSymptoms()
            self.bannerNotice = "已记录症状：\(item.symptomName)"
            return true
        } catch {
            self.bannerNotice = error.localizedDescription
            return false
        }
    }

    func removeSymptom(id: Int64) async {
        guard let database else { return }
        do {
            try await database.deleteSymptom(id: id)
            self.symptoms = try await database.fetchSymptoms()
        } catch {
            self.bannerNotice = error.localizedDescription
        }
    }

    @discardableResult
    func saveMedication(_ item: MedicationRecord) async -> Bool {
        guard let database else { return false }
        do {
            try await database.upsertMedication(item)
            self.medications = try await database.fetchMedications()
            self.bannerNotice = "已保存药物/补剂：\(item.name)"
            return true
        } catch {
            self.bannerNotice = error.localizedDescription
            return false
        }
    }

    func toggleMedicationActive(_ item: MedicationRecord) async {
        var toggled = item
        toggled.isActive.toggle()
        await saveMedication(toggled)
    }

    func removeMedication(id: Int64) async {
        guard let database else { return }
        do {
            try await database.deleteMedication(id: id)
            self.medications = try await database.fetchMedications()
        } catch {
            self.bannerNotice = error.localizedDescription
        }
    }

    // MARK: - 病历与检验检查单操作 (Phase 2)

    func saveConfirmedRecord(record: MedicalRecord, labs: [LabResult]) async -> Bool {
        guard let database else { return false }
        do {
            var confirmed = record
            confirmed.status = "CONFIRMED"
            let normalizedLabs = labs.map { item -> LabResult in
                var copy = item
                copy.testDate = confirmed.visitDate
                return copy
            }
            _ = try await database.saveRecordWithLabs(record: confirmed, labs: normalizedLabs)
            do {
                self.records = try await database.fetchRecordsWithLabs()
            } catch {
                self.bannerNotice = "病历已保存，请重新打开应用刷新列表"
                return true
            }
            self.bannerNotice = "病历与 \(normalizedLabs.count) 项指标已核对入库"
            return true
        } catch {
            self.bannerNotice = "保存病历失败：\(error.localizedDescription)"
            return false
        }
    }

    func deleteMedicalRecord(_ item: MedicalRecordWithLabs) async {
        guard let database else { return }
        do {
            try await database.deleteRecord(id: item.record.id)
            RecordFileManager.deleteRecordFiles(record: item.record)
            self.records = try await database.fetchRecordsWithLabs()
            self.bannerNotice = "已删除病历及本机原件"
        } catch {
            self.bannerNotice = "删除失败：\(error.localizedDescription)"
        }
    }

    // MARK: - 穿戴健康数据操作 (Phase 3)

    func importWearableFile(from url: URL) async {
        guard let database else { return }
        isImportingWearables = true
        defer { isImportingWearables = false }

        do {
            let (metrics, summary) = try await Task.detached(priority: .userInitiated) {
                try WearableCSVJSONParser.importWearableFile(from: url)
            }.value

            try await database.upsertWearableMetrics(metrics)
            self.wearableMetrics = try await database.fetchWearableMetrics(limit: 120)
            self.lastWearableImportSummary = summary
            self.bannerNotice = "成功聚合导入 \(summary.importedDays) 天穿戴数据"
        } catch {
            self.bannerNotice = error.localizedDescription
        }
    }

    func saveManualWearableMetric(_ metric: WearableMetric) async -> Bool {
        guard let database else { return false }
        do {
            try await database.upsertWearableMetrics([metric])
            self.wearableMetrics = try await database.fetchWearableMetrics(limit: 120)
            self.bannerNotice = "已保存 \(metric.date) 穿戴数据"
            return true
        } catch {
            self.bannerNotice = error.localizedDescription
            return false
        }
    }

    func deleteWearableDay(date: String) async {
        guard let database else { return }
        do {
            try await database.deleteWearableMetric(date: date)
            self.wearableMetrics = try await database.fetchWearableMetrics(limit: 120)
        } catch {
            self.bannerNotice = error.localizedDescription
        }
    }
}
