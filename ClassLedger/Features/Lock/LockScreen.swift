import SwiftUI

struct LockScreen: View {
    @Environment(AppSecurity.self) private var security

    var body: some View {
        ZStack {
            Color.canvas.ignoresSafeArea()
            if let error = security.startupError {
                ContentUnavailableView {
                    Label("ClassLedger is locked", systemImage: "lock.trianglebadge.exclamationmark")
                } description: {
                    Text(error)
                } actions: {
                    Button("Try again") { security.start(storeExists: StoreLocation.storeExists) }
                        .buttonStyle(.borderedProminent)
                }
            } else if security.state == .needsSetup {
                SetupView()
            } else if security.state == .locked {
                // Face ID starts once the app is in front, not while it is still opening.
                CredentialEntry(title: "ClassLedger", subtitle: security.usesPassword ? "Enter your password" : "Enter your PIN",
                                startsBiometrics: !security.isCovered) { security.unlock() }
            }
            if security.isCovered {
                Color.canvas.ignoresSafeArea()
                AppMark()
            }
        }
    }
}

struct AppMark: View {
    var body: some View {
        Image(systemName: "book.closed.fill")
            .font(.system(size: 30, weight: .medium))
            .foregroundStyle(.white)
            .frame(width: 72, height: 72)
            .background(Color.brand.gradient, in: RoundedRectangle(cornerRadius: 20, style: .continuous))
            .accessibilityHidden(true)
    }
}

/// First launch: choose a PIN, then optionally Face ID.
struct SetupView: View {
    @Environment(AppSecurity.self) private var security
    @State private var error: String?

    var body: some View {
        NewPINEntry(
            title: "Welcome to ClassLedger",
            subtitle: "Choose a six-digit PIN. It can't be recovered, so keep it somewhere safe."
        ) { pin in
            guard attempt($error, { try security.completeSetup(pin: pin) }) else { return }
            if security.biometricName != nil { Task { _ = await security.setBiometrics(true) } }
        }
        .errorAlert($error)
    }
}

/// Asks for a new PIN twice.
struct NewPINEntry: View {
    let title: String
    let subtitle: String
    let onComplete: (String) -> Void

    @State private var first: String?
    @State private var pin = ""
    @State private var problem: String?

    var body: some View {
        PINPad(title: title, subtitle: first == nil ? subtitle : "Enter the same PIN again to confirm it.",
               problem: problem, pin: $pin) { entered in
            if let chosen = first {
                if chosen == entered {
                    onComplete(entered)
                } else {
                    problem = "The PINs didn't match. Start again."
                }
                first = nil
            } else {
                do {
                    try Credentials.validate(pin: entered)
                    first = entered
                    problem = nil
                } catch {
                    problem = error.localizedDescription
                }
            }
            pin = ""
        }
    }
}

/// Face ID, PIN or password, whichever is set up. Used to unlock and to confirm sensitive actions.
struct CredentialEntry: View {
    @Environment(AppSecurity.self) private var security
    let title: String
    let subtitle: String
    var startsBiometrics = true
    let onSuccess: () -> Void

    @State private var secret = ""
    @State private var problem: String?
    @State private var waitUntil: TimeInterval?
    @State private var isChecking = false
    @State private var triedBiometrics = false
    @FocusState private var passwordFocused: Bool

    var body: some View {
        Group {
            if security.usesPassword { passwordForm } else {
                PINPad(title: title, subtitle: subtitle, problem: problem, pin: $secret,
                       isDisabled: isChecking || waitUntil != nil, biometricIcon: biometricIcon,
                       onBiometrics: { Task { await useBiometrics() } },
                       onComplete: { check($0) })
            }
        }
        .task(id: startsBiometrics) {
            showWaitIfNeeded()
            guard startsBiometrics, !triedBiometrics else { return }
            triedBiometrics = true
            // Not tied to this task: the Face ID prompt itself changes `startsBiometrics`.
            Task { await useBiometrics() }
        }
        .task(id: waitUntil) { await countDown() }
    }

    private var biometricIcon: String? {
        guard security.biometricsEnabled, let name = security.biometricName else { return nil }
        return name == "Touch ID" ? "touchid" : "faceid"
    }

    private var passwordForm: some View {
        VStack(spacing: 20) {
            Spacer()
            AppMark()
            Text(title).font(.title2.weight(.semibold))
            Text(problem ?? subtitle)
                .font(.subheadline)
                .foregroundStyle(problem == nil ? Color.secondary : Color.red)
                .multilineTextAlignment(.center)
            SecureField("Password", text: $secret)
                .textContentType(.password)
                .focused($passwordFocused)
                .submitLabel(.go)
                .onSubmit { check(secret) }
                .padding(14)
                .background(Color.card, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
            PrimaryButton(title: "Unlock", isBusy: isChecking) { check(secret) }
                .disabled(secret.isEmpty || waitUntil != nil)
            if let biometricIcon {
                Button { Task { await useBiometrics() } } label: {
                    Image(systemName: biometricIcon).font(.title)
                }
                .accessibilityLabel("Unlock with \(security.biometricName ?? "Face ID")")
            }
            Spacer()
            Spacer()
        }
        .padding(.horizontal, 32)
    }

    private func useBiometrics() async {
        if await security.authenticateWithBiometrics(reason: "Unlock your student and payment records") { onSuccess() }
    }

    private func check(_ entered: String) {
        guard !entered.isEmpty, !isChecking, waitUntil == nil else { return }
        isChecking = true
        Task {
            do {
                switch try await security.verify(entered) {
                case .accepted:
                    problem = nil
                    onSuccess()
                case .rejected(let left):
                    let name = security.usesPassword ? "password" : "PIN"
                    problem = left <= 2 ? "Wrong \(name). \(left) \(left == 1 ? "try" : "tries") left before a wait." : "Wrong \(name). Try again."
                case .lockedOut(let seconds):
                    beginWait(seconds)
                }
            } catch {
                problem = error.localizedDescription
            }
            secret = ""
            isChecking = false
        }
    }

    private func showWaitIfNeeded() {
        if let wait = try? security.credentials.lockoutRemaining(), wait > 0 { beginWait(wait) }
    }

    private func beginWait(_ seconds: TimeInterval) {
        waitUntil = security.credentials.uptime() + seconds
    }

    private func countDown() async {
        guard let waitUntil else { return }
        while !Task.isCancelled {
            let left = Int((waitUntil - security.credentials.uptime()).rounded(.up))
            if left <= 0 {
                problem = nil
                self.waitUntil = nil
                return
            }
            let time = left >= 60 ? "\(left / 60) min \(left % 60) s" : "\(left) s"
            problem = "Too many wrong tries. Wait \(time)."
            try? await Task.sleep(nanoseconds: 500_000_000)
        }
    }
}

struct PINPad: View {
    let title: String
    let subtitle: String
    let problem: String?
    @Binding var pin: String
    var isDisabled = false
    var biometricIcon: String?
    var onBiometrics: () -> Void = {}
    let onComplete: (String) -> Void

    private let length = 6

    var body: some View {
        VStack(spacing: 0) {
            Spacer(minLength: 20)
            AppMark()
            Text(title)
                .font(.title2.weight(.semibold))
                .multilineTextAlignment(.center)
                .padding(.top, 20)
            Text(problem ?? subtitle)
                .font(.subheadline)
                .foregroundStyle(problem == nil ? Color.secondary : Color.red)
                .multilineTextAlignment(.center)
                .frame(minHeight: 44, alignment: .top)
                .padding(.top, 6)
            dots.padding(.vertical, 20)
            keypad
            Spacer(minLength: 20)
        }
        .padding(.horizontal, 40)
        .frame(maxWidth: 400)
        .sensoryFeedback(.error, trigger: problem) { _, new in new != nil }
        .sensoryFeedback(.impact(weight: .light), trigger: pin.count)
    }

    private var dots: some View {
        HStack(spacing: 18) {
            ForEach(0..<length, id: \.self) { index in
                Circle()
                    .fill(index < pin.count ? Color.brand : Color.clear)
                    .overlay(Circle().stroke(index < pin.count ? Color.brand : Color.secondary, lineWidth: 1.5))
                    .frame(width: 14, height: 14)
            }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(pin.count) of \(length) digits entered")
    }

    private var keypad: some View {
        LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 20), count: 3), spacing: 14) {
            ForEach(1...9, id: \.self) { digitKey($0) }
            if let biometricIcon {
                symbolKey(biometricIcon, label: "Use Face ID or Touch ID", action: onBiometrics)
            } else {
                Color.clear.frame(height: 72)
            }
            digitKey(0)
            symbolKey("delete.left", label: "Delete") { if !pin.isEmpty { pin.removeLast() } }
                .disabled(pin.isEmpty)
        }
        .disabled(isDisabled)
        .opacity(isDisabled ? 0.4 : 1)
    }

    private func digitKey(_ digit: Int) -> some View {
        Button {
            guard pin.count < length else { return }
            pin += String(digit)
            if pin.count == length { onComplete(pin) }
        } label: {
            Text(String(digit))
                .font(.system(size: 30, weight: .regular, design: .rounded))
                .frame(width: 72, height: 72)
                .background(Color.card, in: Circle())
                .contentShape(Circle())
        }
        .buttonStyle(.plain)
    }

    private func symbolKey(_ icon: String, label: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: icon).font(.title2).frame(width: 72, height: 72).contentShape(Circle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(label)
    }
}

/// A sheet that confirms it is really you before a sensitive action.
struct ConfirmIdentitySheet: View {
    @Environment(\.dismiss) private var dismiss
    let reason: String
    let onSuccess: () -> Void

    var body: some View {
        NavigationStack {
            CredentialEntry(title: "Confirm it's you", subtitle: reason) {
                dismiss()
                Task {
                    // Lets this sheet finish closing, so the next sheet or alert can appear.
                    try? await Task.sleep(nanoseconds: 600_000_000)
                    onSuccess()
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .background(Color.canvas)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
            }
        }
    }
}
