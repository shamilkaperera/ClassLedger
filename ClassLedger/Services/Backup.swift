import Foundation
import SwiftData

struct BackupPayload: Codable, Equatable, Sendable {
    static let currentSchema = 1

    var schema = BackupPayload.currentSchema
    var createdAt: Date
    var batches: [BatchRecord]
    var places: [ClassPlaceRecord]
    var students: [StudentRecord]
    var periods: [PayPeriodRecord]
    var payments: [PaymentRecord]

    static func decoded(_ data: Data) throws -> BackupPayload {
        struct Version: Decodable { let schema: Int }
        guard let version = try? JSONDecoder().decode(Version.self, from: data) else {
            throw BackupError.invalidContents("The contents could not be read.")
        }
        guard version.schema <= currentSchema else { throw BackupError.newerVersion }
        guard let payload = try? JSONDecoder().decode(BackupPayload.self, from: data) else {
            throw BackupError.invalidContents("The contents could not be read.")
        }
        try payload.validate()
        return payload
    }

    /// Checks that every record is well formed and every link points at something in the same file.
    func validate() throws {
        func check(_ condition: Bool, _ problem: String) throws {
            if !condition { throw BackupError.invalidContents(problem) }
        }
        let batchIDs = Set(batches.map(\.id)), periodIDs = Set(periods.map(\.id))
        let placeBatch = Dictionary(places.map { ($0.id, $0.batchID) }, uniquingKeysWith: { first, _ in first })
        try check(batchIDs.count == batches.count && placeBatch.count == places.count && periodIDs.count == periods.count
                  && Set(students.map(\.id)).count == students.count && Set(payments.map(\.id)).count == payments.count,
                  "It contains repeated records.")
        try check(!periods.isEmpty, "It has no payment period.")
        try check(places.allSatisfy { batchIDs.contains($0.batchID) }, "A class place has no batch.")
        try check(students.allSatisfy { placeBatch[$0.placeID] == $0.batchID && !$0.fullName.trimmed.isEmpty },
                  "A student record is incomplete.")
        try check(Set(students.map(\.number)).count == students.count, "Two students share an ID.")
        try check(payments.allSatisfy { periodIDs.contains($0.periodID) && ReceiptCode.isValid($0.code) },
                  "A payment record is invalid.")
        try check(Set(payments.map(\.code)).count == payments.count, "Two payments share a receipt code.")
        let active = payments.filter { $0.undoneAt == nil }.map { [$0.studentID, $0.periodID] }
        try check(Set(active).count == active.count, "A student is marked paid twice for one period.")
    }
}

@MainActor
struct BackupService {
    private nonisolated static let maximumFileSize = 200_000_000

    let context: ModelContext
    var folder: URL = StoreLocation.backups

    init(_ context: ModelContext) { self.context = context }

    func snapshot() throws -> BackupPayload {
        let ledger = Ledger(context)
        return BackupPayload(
            createdAt: Date(),
            batches: try ledger.all(Batch.self).map(\.record),
            places: try ledger.all(ClassPlace.self).map(\.record),
            students: try ledger.all(Student.self).map(\.record),
            periods: try ledger.all(PayPeriod.self).map(\.record),
            payments: try ledger.all(Payment.self).map(\.record)
        )
    }

    /// Writes an encrypted file, then reads it back and compares it before reporting success.
    func create(password: String) async throws -> URL {
        let payload = try snapshot()
        try payload.validate()
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let url = folder.appendingPathComponent("ClassLedger \(payload.createdAt.fileStamp).classledger")
        try await Task.detached(priority: .userInitiated) {
            let sealed = try BackupCipher.seal(try JSONEncoder().encode(payload), password: password)
            try sealed.write(to: url, options: StoreLocation.protectedWrite)
            let readBack = try? BackupPayload.decoded(BackupCipher.open(try Data(contentsOf: url), password: password))
            guard readBack == payload else {
                try? FileManager.default.removeItem(at: url)
                throw BackupError.verificationFailed
            }
        }.value
        return url
    }

    /// Decrypts and fully checks a backup. Nothing is written.
    func open(_ url: URL, password: String) async throws -> BackupPayload {
        try await Task.detached(priority: .userInitiated) {
            let scoped = url.startAccessingSecurityScopedResource()
            defer { if scoped { url.stopAccessingSecurityScopedResource() } }
            let size = (try? url.resourceValues(forKeys: [.fileSizeKey]))?.fileSize ?? 0
            guard size <= Self.maximumFileSize else { throw BackupError.tooLarge }
            return try BackupPayload.decoded(BackupCipher.open(try Data(contentsOf: url), password: password))
        }.value
    }

    /// Replaces every record with the backup's, in one save. If that fails, nothing changes.
    func restore(_ payload: BackupPayload) throws {
        try payload.validate()
        let ledger = Ledger(context)
        try replace(ledger.all(Batch.self), with: payload.batches, update: { $0.apply($1) }, create: { Batch($0) })
        try replace(ledger.all(ClassPlace.self), with: payload.places, update: { $0.apply($1) }, create: { ClassPlace($0) })
        try replace(ledger.all(Student.self), with: payload.students, update: { $0.apply($1) }, create: { Student($0) })
        try replace(ledger.all(PayPeriod.self), with: payload.periods, update: { $0.apply($1) }, create: { PayPeriod($0) })
        try replace(ledger.all(Payment.self), with: payload.payments, update: { $0.apply($1) }, create: { Payment($0) })
        try ledger.save()
    }

    /// Records in both are updated in place, so open screens don't hold on to deleted ones.
    private func replace<Model: PersistentModel & HasRecord>(
        _ existing: [Model], with records: [Model.Record], update: (Model, Model.Record) -> Void, create: (Model.Record) -> Model
    ) {
        var current = Dictionary(existing.map { ($0.record.id, $0) }, uniquingKeysWith: { first, _ in first })
        for record in records {
            if let model = current.removeValue(forKey: record.id) {
                update(model, record)
            } else {
                context.insert(create(record))
            }
        }
        current.values.forEach(context.delete)
    }
}

protocol HasRecord {
    associatedtype Record: BackupRecord
    var record: Record { get }
}

extension Batch: HasRecord {}
extension ClassPlace: HasRecord {}
extension Student: HasRecord {}
extension PayPeriod: HasRecord {}
extension Payment: HasRecord {}
