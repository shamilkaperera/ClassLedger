import SwiftData
import SwiftUI

struct SettingsView: View {
    @Environment(AppSecurity.self) private var security
    @Environment(AppSettings.self) private var settings
    @Environment(\.modelContext) private var context
    @Query private var payments: [Payment]
    @State private var error: String?

    private static let currencies: [String] = Locale.commonISOCurrencyCodes

    var body: some View {
        NavigationStack {
            List {
                Section {
                    NavigationLink { SecurityView() } label: { Label("Security", systemImage: "lock") }
                    NavigationLink { BackupView() } label: {
                        LabeledContent {
                            Text(settings.lastBackup?.dayText ?? "Never")
                        } label: {
                            Label("Backup", systemImage: "externaldrive")
                        }
                    }
                    NavigationLink { AuditLogView() } label: { Label("Activity log", systemImage: "list.bullet.rectangle") }
                }
                Section {
                    Picker(selection: Binding(get: { settings.currency }, set: setCurrency)) {
                        ForEach(Self.currencies, id: \.self) { code in
                            Text("\(code), \(Locale.current.localizedString(forCurrencyCode: code) ?? code)").tag(code)
                        }
                    } label: {
                        Label("Currency", systemImage: "banknote")
                    }
                    .pickerStyle(.navigationLink)
                    .disabled(!payments.isEmpty)
                } footer: {
                    if !payments.isEmpty { Text("The currency is fixed once the first payment is recorded.") }
                }
                Section {
                    Button { security.lock() } label: { Label("Lock now", systemImage: "lock.fill") }
                } footer: {
                    Text("ClassLedger \(Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "1.0"). Everything stays on this iPhone. The app never connects to the internet.")
                }
            }
            .navigationTitle("Settings")
            .errorAlert($error)
        }
    }

    private func setCurrency(_ code: String) {
        attempt($error) {
            guard try !Ledger(context).hasPayments() else { throw LedgerError.currencyLocked }
            settings.setCurrency(code)
        }
    }
}

struct SecurityView: View {
    @Environment(AppSecurity.self) private var security
    @Environment(\.modelContext) private var context
    @State private var pending: Change?
    @State private var sheet: Change?
    @State private var asksToRemove = false
    @State private var error: String?

    enum Change: String, Identifiable {
        case pin, password, removePassword
        var id: String { rawValue }
    }

    var body: some View {
        List {
            Section {
                if let name = security.biometricName {
                    Toggle("Unlock with \(name)", isOn: Binding(
                        get: { security.biometricsEnabled },
                        set: { enabled in Task { await setBiometrics(enabled, name: name) } }
                    ))
                } else {
                    Text("Face ID is not set up on this iPhone.").foregroundStyle(.secondary)
                }
                Button("Change PIN") { pending = .pin }
            } footer: {
                Text("If a new face or fingerprint is added to this iPhone, quick unlocking turns off until you turn it on again here.")
            }
            Section {
                Button(security.usesPassword ? "Change password" : "Use a password instead of the PIN") { pending = .password }
                if security.usesPassword {
                    Button("Remove password", role: .destructive) { asksToRemove = true }
                }
            } footer: {
                Text("A password is stronger than a six-digit PIN. While one is set, it is asked for instead of the PIN.")
            }
            Section {
                Picker("After leaving the app", selection: Binding(get: { security.backgroundDelay }, set: security.setBackgroundDelay)) {
                    ForEach(AppSecurity.backgroundChoices, id: \.self) { Text(Self.duration($0, zero: "Immediately")).tag($0) }
                }
                Picker("When not in use", selection: Binding(get: { security.idleDelay }, set: security.setIdleDelay)) {
                    ForEach(AppSecurity.idleChoices, id: \.self) { Text(Self.duration($0, zero: "Never")).tag($0) }
                }
            } header: {
                Text("Lock automatically")
            }
        }
        .navigationTitle("Security")
        .navigationBarTitleDisplayMode(.inline)
        .alert("Remove the password?", isPresented: $asksToRemove) {
            Button("Remove", role: .destructive) { pending = .removePassword }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text("ClassLedger will go back to asking for your six-digit PIN.")
        }
        // The current PIN or password is always checked first.
        .sheet(item: $pending) { change in
            ConfirmIdentitySheet(reason: "to change your security settings") {
                if change == .removePassword {
                    attempt($error) {
                        try security.removePassword()
                        try Ledger(context).log(.securityChanged, "Password removed")
                    }
                } else {
                    sheet = change
                }
            }
        }
        .sheet(item: $sheet) { change in
            switch change {
            case .pin: NewPINSheet()
            default: NewPasswordSheet()
            }
        }
        .errorAlert($error)
    }

    private func setBiometrics(_ enabled: Bool, name: String) async {
        if await security.setBiometrics(enabled) {
            attempt($error) { try Ledger(context).log(.securityChanged, "\(name) turned \(enabled ? "on" : "off")") }
        } else {
            error = "\(name) was not turned on."
        }
    }

    private static func duration(_ seconds: Int, zero: String) -> String {
        switch seconds {
        case 0: return zero
        case ..<60: return "After \(seconds) seconds"
        case 60: return "After 1 minute"
        default: return "After \(seconds / 60) minutes"
        }
    }
}

private struct NewPINSheet: View {
    @Environment(AppSecurity.self) private var security
    @Environment(\.modelContext) private var context
    @Environment(\.dismiss) private var dismiss
    @State private var error: String?

    var body: some View {
        NavigationStack {
            NewPINEntry(title: "New PIN", subtitle: "Choose six digits. The PIN can't be recovered, so keep it somewhere safe.") { pin in
                let saved = attempt($error) {
                    try security.changePIN(pin)
                    try Ledger(context).log(.securityChanged, "PIN changed")
                }
                if saved { dismiss() }
            }
            .errorAlert($error)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .background(Color.canvas)
            .toolbar { ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } } }
        }
    }
}

private struct NewPasswordSheet: View {
    @Environment(AppSecurity.self) private var security
    @Environment(\.modelContext) private var context
    @Environment(\.dismiss) private var dismiss
    @State private var error: String?
    @State private var password = ""
    @State private var repeated = ""

    var body: some View {
        NavigationStack {
            Form {
                PasswordFields(password: $password, repeated: $repeated)
            }
            .navigationTitle("App password")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Save") {
                        let saved = attempt($error) {
                            try security.setPassword(password)
                            try Ledger(context).log(.securityChanged, "Password set")
                        }
                        if saved { dismiss() }
                    }
                    .disabled(password.count < 8 || password != repeated)
                }
            }
            .errorAlert($error)
        }
    }
}

struct PasswordFields: View {
    @Binding var password: String
    @Binding var repeated: String
    var warning = "The password can't be recovered, so keep it somewhere safe."

    var body: some View {
        Section {
            SecureField("Password, 8 characters or more", text: $password).textContentType(.newPassword)
            SecureField("Repeat the password", text: $repeated).textContentType(.newPassword)
        } footer: {
            if !repeated.isEmpty, password != repeated {
                Text("The passwords don't match.").foregroundStyle(.red)
            } else {
                Text(warning)
            }
        }
    }
}

struct AuditLogView: View {
    @Query(sort: \AuditEntry.timestamp, order: .reverse) private var entries: [AuditEntry]
    @State private var search = ""
    @State private var action: String?

    var body: some View {
        let text = search.folded
        let shown = entries.filter {
            (action == nil || $0.action == action) && (text.isEmpty || "\($0.summary) \($0.detail)".folded.contains(text))
        }
        List(shown) { entry in
            VStack(alignment: .leading, spacing: 4) {
                Text(entry.action).font(.body.weight(.medium))
                Text(entry.summary).font(.subheadline)
                if !entry.detail.isEmpty { Text(entry.detail).font(.footnote).foregroundStyle(.secondary) }
                Text(entry.timestamp.dayTimeText).font(.caption).foregroundStyle(.secondary)
            }
            .padding(.vertical, 2)
        }
        .overlay { if shown.isEmpty { ContentUnavailableView("Nothing to show", systemImage: "list.bullet.rectangle") } }
        .navigationTitle("Activity log")
        .navigationBarTitleDisplayMode(.inline)
        .searchable(text: $search, prompt: "Search the log")
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                Menu {
                    Picker("Type", selection: $action) {
                        Text("Everything").tag(String?.none)
                        ForEach(AuditAction.allCases, id: \.rawValue) { Text($0.rawValue).tag(String?.some($0.rawValue)) }
                    }
                } label: {
                    Label("Filter", systemImage: action == nil ? "line.3.horizontal.decrease.circle" : "line.3.horizontal.decrease.circle.fill")
                }
            }
        }
    }
}
