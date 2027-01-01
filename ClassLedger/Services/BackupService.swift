import Foundation
import SwiftData

struct BackupFile: Identifiable, Hashable {
    let url: URL
    let createdAt: Date
    let size: Int

    var id: URL { url }
    var name: String { url.deletingPathExtension().lastPathComponent }
}

@MainActor
struct BackupService {
    static let fileExtension = "classledger"
    nonisolated private static let maximumFileSize = 200_000_000

    let context: ModelContext
    var folder: URL = StoreLocation.backups

    init(_ context: ModelContext) {
        self.context = context
    }

    func snapshot(currency: String) throws -> BackupPayload {
        do {
            return BackupPayload(
                createdAt: Date(), currencyCode: currency,
                batches: try context.fetch(FetchDescriptor<Batch>()).map(\.record),
                places: try context.fetch(FetchDescriptor<ClassPlace>()).map(\.record),
                students: try context.fetch(FetchDescriptor<Student>()).map(\.record),
                enrollments: try context.fetch(FetchDescriptor<Enrollment>()).map(\.record),
                payments: try context.fetch(FetchDescriptor<Payment>()).map(\.record),
                audit: try context.fetch(FetchDescriptor<AuditEntry>()).map(\.record)
            )
        } catch {
            throw LedgerError.readFailed
        }
    }

    /// Writes an encrypted file, then reads it back and compares it before reporting success.
    func create(password: String, currency: String) async throws -> BackupFile {
        let payload = try snapshot(currency: currency)
        try payload.validate()
        let url = try newFileURL(for: payload.createdAt)
        try await Task.detached(priority: .userInitiated) {
            let sealed = try BackupCipher.seal(try payload.encoded(), password: password)
            try sealed.write(to: url, options: StoreLocation.protectedWrite)
            do {
                let readBack = try BackupPayload.decoded(BackupCipher.open(try Data(contentsOf: url), password: password))
                guard readBack == payload else { throw BackupError.verificationFailed }
            } catch {
                try? FileManager.default.removeItem(at: url)
                throw BackupError.verificationFailed
            }
        }.value
        try Ledger(context).log(.backupCreated, url.lastPathComponent,
                                detail: "\(payload.students.count) students, \(payload.payments.count) payments")
        return BackupFile(url: url, createdAt: payload.createdAt, size: Self.size(of: url))
    }

    /// Decrypts and fully validates a backup. Nothing is written.
    func open(_ url: URL, password: String) async throws -> BackupPayload {
        try await Task.detached(priority: .userInitiated) {
            let scoped = url.startAccessingSecurityScopedResource()
            defer { if scoped { url.stopAccessingSecurityScopedResource() } }
            guard Self.size(of: url) <= Self.maximumFileSize else { throw BackupError.tooLarge }
            return try BackupPayload.decoded(BackupCipher.open(try Data(contentsOf: url), password: password))
        }.value
    }

    func plan(_ payload: BackupPayload, currency: String, choice: RestorePlan.ConflictChoice) throws -> RestorePlan {
        try RestorePlan(existing: snapshot(currency: currency), incoming: payload, choice: choice)
    }

    /// Applies a plan in one save. If that fails, nothing changes.
    func apply(_ plan: RestorePlan, from payload: BackupPayload) throws {
        do {
            try write(plan.batches, existing: context.fetch(FetchDescriptor<Batch>()), update: { $0.apply($1) }, create: { Batch($0) })
            try write(plan.places, existing: context.fetch(FetchDescriptor<ClassPlace>()), update: { $0.apply($1) }, create: { ClassPlace($0) })
            try write(plan.students, existing: context.fetch(FetchDescriptor<Student>()), update: { $0.apply($1) }, create: { Student($0) })
            try write(plan.enrollments, existing: context.fetch(FetchDescriptor<Enrollment>()), update: { $0.apply($1) }, create: { Enrollment($0) })
            try write(plan.payments, existing: context.fetch(FetchDescriptor<Payment>()), update: { $0.apply($1) }, create: { Payment($0) })
            try write(plan.audit, existing: context.fetch(FetchDescriptor<AuditEntry>()), update: { $0.apply($1) }, create: { AuditEntry($0) })
        } catch {
            context.rollback()
            throw LedgerError.readFailed
        }
        try Ledger(context).log(
            .backupRestored, "Backup from \(payload.createdAt.dayTimeText)",
            detail: "\(plan.students.count) students and \(plan.payments.count) payments written, \(plan.skippedPayments.count) payments skipped"
        )
    }

    private func write<Model: PersistentModel, Record: BackupRecord>(
        _ records: [Record], existing: [Model], update: (Model, Record) -> Void, create: (Record) -> Model
    ) throws where Model: RecordIdentified {
        let current = Dictionary(existing.map { ($0.recordID, $0) }, uniquingKeysWith: { first, _ in first })
        for record in records {
            if let model = current[record.id] {
                update(model, record)
            } else {
                context.insert(create(record))
            }
        }
    }

    // MARK: Files

    func list() -> [BackupFile] {
        let urls = (try? FileManager.default.contentsOfDirectory(
            at: folder, includingPropertiesForKeys: [.contentModificationDateKey, .fileSizeKey]
        )) ?? []
        return urls.filter { $0.pathExtension == Self.fileExtension }
            .map { url in
                let date = (try? url.resourceValues(forKeys: [.contentModificationDateKey]))?.contentModificationDate
                return BackupFile(url: url, createdAt: date ?? .distantPast, size: Self.size(of: url))
            }
            .sorted { $0.createdAt > $1.createdAt }
    }

    func delete(_ file: BackupFile) throws {
        try FileManager.default.removeItem(at: file.url)
    }

    nonisolated private static func size(of url: URL) -> Int {
        (try? url.resourceValues(forKeys: [.fileSizeKey]))?.fileSize ?? 0
    }

    private func newFileURL(for date: Date) throws -> URL {
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let parts = Calendar.ledger.dateComponents([.hour, .minute, .second], from: date)
        let time = String(format: "%02d%02d%02d", parts.hour ?? 0, parts.minute ?? 0, parts.second ?? 0)
        return folder.appendingPathComponent("ClassLedger \(date.isoDay) \(time)").appendingPathExtension(Self.fileExtension)
    }
}

/// The permanent UUID, distinct from SwiftData's internal row identifier.
protocol RecordIdentified {
    var recordID: UUID { get }
}

extension Batch: RecordIdentified { var recordID: UUID { id } }
extension ClassPlace: RecordIdentified { var recordID: UUID { id } }
extension Student: RecordIdentified { var recordID: UUID { id } }
extension Enrollment: RecordIdentified { var recordID: UUID { id } }
extension Payment: RecordIdentified { var recordID: UUID { id } }
extension AuditEntry: RecordIdentified { var recordID: UUID { id } }
