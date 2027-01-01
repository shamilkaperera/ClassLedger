import SwiftData
import SwiftUI
import UniformTypeIdentifiers

extension UTType {
    static var ledgerBackup: UTType { UTType(exportedAs: "com.classledger.backup") }
}

struct BackupView: View {
    @Environment(\.modelContext) private var context
    @State private var files: [BackupFile] = []
    @State private var sheet: Sheet?
    @State private var showsImporter = false
    @State private var fileToDelete: BackupFile?
    @State private var error: String?

    enum Sheet: Identifiable {
        case create
        case restore(URL)

        var id: String {
            switch self {
            case .create: return "create"
            case .restore(let url): return url.absoluteString
            }
        }
    }

    var body: some View {
        List {
            Section {
                Button("Create backup", systemImage: "plus.circle.fill") { sheet = .create }
                Button("Restore from a file", systemImage: "arrow.down.doc") { showsImporter = true }
            } footer: {
                Text("Backups are encrypted with a password you choose. Deleting the app deletes the backups stored on this iPhone, so keep a copy on a computer or USB drive too.")
            }
            Section("On this iPhone") {
                if files.isEmpty { Text("No backups yet.").foregroundStyle(.secondary) }
                ForEach(files) { file in
                    HStack {
                        VStack(alignment: .leading, spacing: 3) {
                            Text(file.createdAt.dayTimeText)
                            Text(ByteCountFormatter.string(fromByteCount: Int64(file.size), countStyle: .file))
                                .font(.footnote).foregroundStyle(.secondary)
                        }
                        Spacer()
                        ShareLink(item: file.url) { Image(systemName: "square.and.arrow.up") }
                            .buttonStyle(.borderless)
                            .accessibilityLabel("Export this backup")
                        Menu {
                            Button("Restore", systemImage: "arrow.counterclockwise") { sheet = .restore(file.url) }
                            Button("Delete", systemImage: "trash", role: .destructive) { fileToDelete = file }
                        } label: {
                            Image(systemName: "ellipsis.circle").frame(width: 36, height: 36)
                        }
                        .accessibilityLabel("More")
                    }
                }
            }
        }
        .navigationTitle("Backup")
        .navigationBarTitleDisplayMode(.inline)
        .onAppear(perform: reload)
        .fileImporter(isPresented: $showsImporter, allowedContentTypes: [.ledgerBackup, .data]) { result in
            switch result {
            case .success(let url): sheet = .restore(url)
            case .failure(let failure): error = failure.localizedDescription
            }
        }
        .sheet(item: $sheet, onDismiss: reload) { sheet in
            switch sheet {
            case .create: CreateBackupView()
            case .restore(let url): RestoreView(url: url)
            }
        }
        .alert("Delete this backup?", isPresented: Binding(get: { fileToDelete != nil }, set: { if !$0 { fileToDelete = nil } }),
               presenting: fileToDelete) { file in
            Button("Delete", role: .destructive) {
                attempt($error) { try BackupService(context).delete(file) }
                reload()
            }
            Button("Cancel", role: .cancel) {}
        } message: { file in
            Text("The backup from \(file.createdAt.dayTimeText) will be deleted for good. Your current records are not affected.")
        }
        .errorAlert($error)
    }

    private func reload() { files = BackupService(context).list() }
}

private struct CreateBackupView: View {
    @Environment(\.modelContext) private var context
    @Environment(\.dismiss) private var dismiss
    @Environment(AppSettings.self) private var settings
    @State private var password = ""
    @State private var repeated = ""
    @State private var isWorking = false
    @State private var file: BackupFile?
    @State private var error: String?

    var body: some View {
        NavigationStack {
            Form {
                if let file {
                    Section {
                        Label("Backup created and verified", systemImage: "checkmark.seal.fill").foregroundStyle(Color.paid)
                        ShareLink(item: file.url) { Label("Save a copy somewhere else", systemImage: "square.and.arrow.up") }
                    } footer: {
                        Text("It is also in the Files app, under On My iPhone, ClassLedger, Backups.")
                    }
                } else {
                    PasswordFields(password: $password, repeated: $repeated,
                                   warning: "You need this password to restore. Without it nobody can open the backup, including you.")
                    Section {
                        PrimaryButton(title: isWorking ? "Encrypting" : "Create backup", isBusy: isWorking, action: create)
                            .disabled(password.count < BackupCipher.minimumPasswordLength || password != repeated)
                            .listRowInsets(EdgeInsets())
                            .listRowBackground(Color.clear)
                    }
                }
            }
            .navigationTitle("Create backup")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button(file == nil ? "Cancel" : "Done") { dismiss() }.disabled(isWorking)
                }
            }
            .interactiveDismissDisabled(isWorking)
            .errorAlert($error)
        }
    }

    private func create() {
        isWorking = true
        Task {
            do {
                let created = try await BackupService(context).create(password: password, currency: settings.currency)
                settings.noteBackup(at: created.createdAt)
                file = created
            } catch {
                self.error = error.localizedDescription
            }
            isWorking = false
        }
    }
}

/// Open and check the file, show what would change, and write only after confirmation.
private struct RestoreView: View {
    let url: URL
    @Environment(\.modelContext) private var context
    @Environment(\.dismiss) private var dismiss
    @Environment(AppSettings.self) private var settings
    @State private var password = ""
    @State private var payload: BackupPayload?
    @State private var choice = RestorePlan.ConflictChoice.keepExisting
    @State private var isWorking = false
    @State private var asksToConfirm = false
    @State private var showsIdentity = false
    @State private var isDone = false
    @State private var error: String?

    var body: some View {
        NavigationStack {
            Form {
                if isDone {
                    Section { Label("Restore complete", systemImage: "checkmark.seal.fill").foregroundStyle(Color.paid) }
                } else if let payload {
                    preview(payload)
                } else {
                    Section {
                        SecureField("Backup password", text: $password).onSubmit(open)
                    } header: {
                        Text(url.lastPathComponent)
                    } footer: {
                        Text("The file is decrypted and checked first. Nothing changes until you confirm.")
                    }
                    Section {
                        PrimaryButton(title: isWorking ? "Checking" : "Check backup", isBusy: isWorking, action: open)
                            .disabled(password.isEmpty)
                            .listRowInsets(EdgeInsets())
                            .listRowBackground(Color.clear)
                    }
                }
            }
            .navigationTitle("Restore")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button(isDone ? "Done" : "Cancel") { dismiss() }.disabled(isWorking)
                }
            }
            .interactiveDismissDisabled(isWorking)
            .errorAlert($error)
        }
    }

    @ViewBuilder private func preview(_ payload: BackupPayload) -> some View {
        switch Result(catching: { try BackupService(context).plan(payload, currency: settings.currency, choice: choice) }) {
        case .failure(let failure):
            Section { Label(failure.localizedDescription, systemImage: "exclamationmark.triangle.fill").foregroundStyle(Color.due) }
        case .success(let plan):
            Section {
                Label("Integrity check passed", systemImage: "checkmark.seal.fill").foregroundStyle(Color.paid)
                InfoRow(title: "Made on", value: payload.createdAt.dayTimeText)
            }
            Section {
                countRow("Students", plan.studentCount)
                countRow("Payments", plan.paymentCount)
                countRow("Batches", plan.batchCount)
                countRow("Places", plan.placeCount)
            } header: {
                Text("Compared with this iPhone")
            }
            if plan.conflictCount > 0 {
                Section {
                    Picker("Different records", selection: $choice) {
                        Text("Keep the version on this iPhone").tag(RestorePlan.ConflictChoice.keepExisting)
                        Text("Replace with the backup version").tag(RestorePlan.ConflictChoice.useBackup)
                    }
                    .pickerStyle(.inline)
                    .labelsHidden()
                } header: {
                    Text("\(plan.conflictCount) \(plan.conflictCount == 1 ? "record differs" : "records differ")")
                } footer: {
                    Text("Payments reversed on this iPhone stay reversed either way.")
                }
            }
            if !plan.renumbered.isEmpty {
                Section("New student IDs") {
                    ForEach(Array(plan.renumbered.enumerated()), id: \.offset) { _, item in
                        LabeledContent(item.name, value: "\(item.old) → \(item.new)")
                    }
                    Text("Their old IDs already belong to other students here.").font(.footnote).foregroundStyle(.secondary)
                }
            }
            if !plan.skippedPayments.isEmpty {
                Section("Payments that will be left out") {
                    ForEach(plan.skippedPayments) { payment in
                        LabeledContent("\(payment.studentName), \(Period(key: payment.periodKey)?.title ?? "")",
                                       value: ReferenceGenerator.display(payment.reference))
                    }
                    Text("This iPhone already has a payment for the same student and month, or has reversed this one.")
                        .font(.footnote).foregroundStyle(.secondary)
                }
            }
            Section {
                PrimaryButton(title: plan.changeCount == 0 ? "Nothing to restore" : "Restore") { asksToConfirm = true }
                    .disabled(plan.changeCount == 0)
                    .listRowInsets(EdgeInsets())
                    .listRowBackground(Color.clear)
            }
            .alert(replaces(plan) ? "Replace existing records?" : "Add these records?", isPresented: $asksToConfirm) {
                Button(replaces(plan) ? "Replace and restore" : "Restore", role: replaces(plan) ? .destructive : nil) { showsIdentity = true }
                Button("Cancel", role: .cancel) {}
            } message: {
                Text(replaces(plan)
                     ? "Up to \(plan.conflictCount) records on this iPhone will be overwritten with the backup version. This can't be undone."
                     : "New records will be added. Nothing already on this iPhone will be replaced.")
            }
            .sheet(isPresented: $showsIdentity) {
                ConfirmIdentitySheet(reason: "to restore this backup") { apply(plan, payload) }
            }
        }
    }

    private func replaces(_ plan: RestorePlan) -> Bool { choice == .useBackup && plan.conflictCount > 0 }

    private func countRow(_ title: String, _ count: RestorePlan.Count) -> some View {
        var parts = ["\(count.added) new", "\(count.unchanged) same"]
        if count.conflicts > 0 { parts.append("\(count.conflicts) different") }
        return LabeledContent(title) { Text(parts.joined(separator: ", ")).monospacedDigit() }
    }

    private func open() {
        guard !password.isEmpty, !isWorking else { return }
        isWorking = true
        Task {
            do {
                payload = try await BackupService(context).open(url, password: password)
            } catch {
                self.error = error.localizedDescription
            }
            password = ""
            isWorking = false
        }
    }

    private func apply(_ plan: RestorePlan, _ payload: BackupPayload) {
        let wasEmpty = (try? Ledger(context).hasPayments()) == false
        if attempt($error, { try BackupService(context).apply(plan, from: payload) }) {
            if wasEmpty { settings.setCurrency(payload.currencyCode) }
            isDone = true
        }
    }
}
