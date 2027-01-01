import SwiftUI
import UniformTypeIdentifiers

extension UTType {
    static var ledgerBackup: UTType { UTType(exportedAs: "com.classledger.backup") }
}

struct SettingsView: View {
    @Environment(AppSecurity.self) private var security
    @State private var checksPIN = false
    @State private var showsNewPIN = false
    @State private var showsBackup = false
    @State private var showsImporter = false
    @State private var restoreFile: RestoreFile?
    @State private var error: String?

    private struct RestoreFile: Identifiable {
        let url: URL
        var id: URL { url }
    }

    var body: some View {
        NavigationStack {
            List {
                Section {
                    if let name = security.biometricName {
                        Toggle("Unlock with \(name)", isOn: Binding(
                            get: { security.biometricsEnabled }, set: { enabled in Task { await setBiometrics(enabled, name) } }
                        ))
                    }
                    Button("Change PIN") { checksPIN = true }
                } header: {
                    Text("Security")
                } footer: {
                    Text("The app locks whenever you leave it.")
                }
                Section {
                    Button("Create backup") { showsBackup = true }
                    Button("Restore backup") { showsImporter = true }
                } header: {
                    Text("Backup")
                } footer: {
                    Text("Your records are only on this iPhone. Make a backup often and keep a copy somewhere else. Deleting the app deletes everything in it.")
                }
            }
            .navigationTitle("Settings")
        }
        .sheet(isPresented: $checksPIN) {
            ConfirmIdentitySheet(reason: "Enter your current PIN") { showsNewPIN = true }
        }
        .sheet(isPresented: $showsNewPIN) { NewPINSheet() }
        .sheet(isPresented: $showsBackup) { CreateBackupView() }
        .sheet(item: $restoreFile) { RestoreView(url: $0.url) }
        .fileImporter(isPresented: $showsImporter, allowedContentTypes: [.ledgerBackup, .data]) { result in
            switch result {
            case .success(let url): restoreFile = RestoreFile(url: url)
            case .failure(let failure): error = failure.localizedDescription
            }
        }
        .errorAlert($error)
    }

    private func setBiometrics(_ enabled: Bool, _ name: String) async {
        if await !security.setBiometrics(enabled) { error = "\(name) was not turned on." }
    }
}

private struct NewPINSheet: View {
    @Environment(AppSecurity.self) private var security
    @Environment(\.dismiss) private var dismiss
    @State private var error: String?

    var body: some View {
        NavigationStack {
            NewPINEntry(title: "New PIN", subtitle: "Choose six digits. The PIN can't be recovered, so keep it somewhere safe.") { pin in
                if attempt($error, { try security.changePIN(pin) }) { dismiss() }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .background(Color.canvas)
            .toolbar { ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } } }
            .errorAlert($error)
        }
    }
}

private struct CreateBackupView: View {
    @Environment(\.modelContext) private var context
    @Environment(\.dismiss) private var dismiss
    @State private var password = ""
    @State private var repeated = ""
    @State private var isWorking = false
    @State private var file: URL?
    @State private var error: String?

    var body: some View {
        NavigationStack {
            Form {
                if let file {
                    Section {
                        HStack(spacing: 10) {
                            Image(systemName: "checkmark.circle.fill")
                            Text("Backup created and checked")
                        }
                        .foregroundStyle(Color.paid)
                        ShareLink(item: file) { Text("Save a copy somewhere else") }
                    } footer: {
                        Text("It is also in the Files app, under On My iPhone, ClassLedger, Backups.")
                    }
                } else {
                    Section {
                        SecureField("Password, 8 characters or more", text: $password)
                        SecureField("Repeat the password", text: $repeated)
                    } footer: {
                        if !repeated.isEmpty, password != repeated {
                            Text("The passwords don't match.").foregroundStyle(Color.unpaid)
                        } else {
                            Text("You need this password to restore. Without it nobody can open the backup, including you.")
                        }
                    }
                    Section {
                        PrimaryButton(title: "Create", isBusy: isWorking, action: create)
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
            do { file = try await BackupService(context).create(password: password) } catch { self.error = error.localizedDescription }
            isWorking = false
        }
    }
}

/// Opens and checks the file first. Records change only after a clear confirmation.
private struct RestoreView: View {
    let url: URL
    @Environment(\.modelContext) private var context
    @Environment(\.dismiss) private var dismiss
    @State private var password = ""
    @State private var payload: BackupPayload?
    @State private var isWorking = false
    @State private var asksToConfirm = false
    @State private var checksPIN = false
    @State private var isDone = false
    @State private var error: String?

    var body: some View {
        NavigationStack {
            Form {
                if isDone {
                    Section {
                        HStack(spacing: 10) {
                            Image(systemName: "checkmark.circle.fill")
                            Text("Backup restored")
                        }
                        .foregroundStyle(Color.paid)
                    }
                } else if let payload {
                    Section {
                        LabeledContent("Made on", value: payload.createdAt.dayText)
                        LabeledContent("Students", value: String(payload.students.count))
                        LabeledContent("Batches", value: String(payload.batches.count))
                        LabeledContent("Payments", value: String(payload.payments.filter { $0.undoneAt == nil }.count))
                    } header: {
                        Text("In this backup")
                    } footer: {
                        Text("The file passed its check. Restoring replaces everything now in the app.")
                    }
                    Section {
                        PrimaryButton(title: "Restore") { asksToConfirm = true }
                            .listRowInsets(EdgeInsets())
                            .listRowBackground(Color.clear)
                    }
                } else {
                    Section {
                        SecureField("Backup password", text: $password).onSubmit(open)
                    } footer: {
                        Text("Nothing changes until you confirm on the next screen.")
                    }
                    Section {
                        PrimaryButton(title: "Open backup", isBusy: isWorking, action: open)
                            .disabled(password.isEmpty)
                            .listRowInsets(EdgeInsets())
                            .listRowBackground(Color.clear)
                    }
                }
            }
            .navigationTitle("Restore backup")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button(isDone ? "Done" : "Cancel") { dismiss() }.disabled(isWorking)
                }
            }
            .alert("Replace everything?", isPresented: $asksToConfirm) {
                Button("Replace", role: .destructive) { checksPIN = true }
                Button("Cancel", role: .cancel) {}
            } message: {
                Text("\(currentCount) now in the app will be replaced by the backup. This can't be undone.")
            }
            .sheet(isPresented: $checksPIN) {
                ConfirmIdentitySheet(reason: "Enter your PIN to restore") {
                    guard let payload else { return }
                    isDone = attempt($error) { try BackupService(context).restore(payload) }
                }
            }
            .interactiveDismissDisabled(isWorking)
            .errorAlert($error)
        }
    }

    private var currentCount: String {
        let ledger = Ledger(context)
        let students = (try? ledger.all(Student.self).count) ?? 0
        let payments = (try? ledger.all(Payment.self).filter { $0.undoneAt == nil }.count) ?? 0
        return "\(students) \(students == 1 ? "student" : "students") and \(payments) \(payments == 1 ? "payment" : "payments")"
    }

    private func open() {
        guard !password.isEmpty, !isWorking else { return }
        isWorking = true
        Task {
            do { payload = try await BackupService(context).open(url, password: password) } catch { self.error = error.localizedDescription }
            password = ""
            isWorking = false
        }
    }
}
