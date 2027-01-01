import SwiftUI
import UIKit
import UniformTypeIdentifiers

extension Color {
    static let brand = Color("Brand")
    static let paid = Color("Paid")
    static let unpaid = Color("Unpaid")
    static let canvas = Color(uiColor: .systemGroupedBackground)
    static let card = Color(uiColor: .secondarySystemGroupedBackground)
}

enum Clipboard {
    /// Stays on this phone: it is not shared with other devices through Universal Clipboard.
    static func copy(_ text: String) {
        UIPasteboard.general.setItems([[UTType.utf8PlainText.identifier: text]], options: [.localOnly: true])
    }
}

/// Status is always shown with an icon and a word as well as a colour.
struct StatusBadge: View {
    let isPaid: Bool

    var body: some View {
        // Not a `Label`: inside a list, labels get list-row spacing that breaks a small badge.
        HStack(spacing: 4) {
            Image(systemName: isPaid ? "checkmark" : "xmark").font(.caption2.weight(.bold))
            Text(isPaid ? "Paid" : "Unpaid").lineLimit(1)
        }
        .font(.caption.weight(.semibold))
        .foregroundStyle(isPaid ? Color.paid : Color.unpaid)
        .padding(.horizontal, 10)
        .padding(.vertical, 6)
        .background((isPaid ? Color.paid : Color.unpaid).opacity(0.12), in: Capsule())
        .fixedSize()
    }
}

struct PrimaryButton: View {
    let title: String
    var icon: String?
    var isBusy = false
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            HStack(spacing: 8) {
                if isBusy { ProgressView() } else if let icon { Image(systemName: icon) }
                Text(title)
            }
            .font(.headline)
            .frame(maxWidth: .infinity, minHeight: 34)
        }
        .buttonStyle(.borderedProminent)
        .buttonBorderShape(.roundedRectangle(radius: 14))
        .disabled(isBusy)
    }
}

extension View {
    func errorAlert(_ message: Binding<String?>) -> some View {
        alert("That didn't work", isPresented: Binding(
            get: { message.wrappedValue != nil },
            set: { if !$0 { message.wrappedValue = nil } }
        )) {
            Button("OK", role: .cancel) {}
        } message: {
            Text(message.wrappedValue ?? "")
        }
    }
}

/// Runs a change and puts any failure where the screen can show it. Returns true on success.
@MainActor
@discardableResult
func attempt(_ message: Binding<String?>, _ work: () throws -> Void) -> Bool {
    do {
        try work()
        return true
    } catch {
        message.wrappedValue = error.localizedDescription
        return false
    }
}
