import SwiftUI
import UIKit
import UniformTypeIdentifiers

extension Color {
    static let brand = Color("Brand")
    static let paid = Color("Paid")
    static let due = Color("Due")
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
struct StatusPill: View {
    enum Status {
        case paid, unpaid, reversed, archived

        var text: String {
            switch self {
            case .paid: return "Paid"
            case .unpaid: return "Unpaid"
            case .reversed: return "Reversed"
            case .archived: return "Archived"
            }
        }

        var icon: String {
            switch self {
            case .paid: return "checkmark.circle.fill"
            case .unpaid: return "clock.fill"
            case .reversed: return "arrow.uturn.backward.circle.fill"
            case .archived: return "archivebox.fill"
            }
        }

        var color: Color {
            switch self {
            case .paid: return .paid
            case .unpaid: return .due
            case .reversed, .archived: return .secondary
            }
        }
    }

    let status: Status

    var body: some View {
        // Not a `Label`: inside a list, labels get list-row spacing that breaks a small badge.
        HStack(spacing: 4) {
            Image(systemName: status.icon)
            Text(status.text).lineLimit(1)
        }
        .font(.caption.weight(.semibold))
        .foregroundStyle(status.color)
        .padding(.horizontal, 9)
        .padding(.vertical, 5)
        .background(status.color.opacity(0.13), in: Capsule())
        .fixedSize()
        .accessibilityElement(children: .combine)
    }
}

struct Card<Content: View>: View {
    @ViewBuilder let content: Content

    var body: some View {
        content
            .padding(18)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(Color.card, in: RoundedRectangle(cornerRadius: 20, style: .continuous))
    }
}

struct PeriodStepper: View {
    @Binding var period: Period
    var latest = Period.current.adding(12)

    var body: some View {
        HStack {
            button("chevron.left", label: "Previous month", step: -1, disabled: period.key <= 200001)
            Spacer()
            Button { period = .current } label: {
                VStack(spacing: 2) {
                    Text(period.title).font(.headline).foregroundStyle(.primary)
                    Text(period == .current ? "This month" : "Tap for this month")
                        .font(.caption).foregroundStyle(.secondary)
                }
            }
            .buttonStyle(.plain)
            Spacer()
            button("chevron.right", label: "Next month", step: 1, disabled: period >= latest)
        }
    }

    private func button(_ icon: String, label: String, step: Int, disabled: Bool) -> some View {
        Button { period = period.adding(step) } label: {
            Image(systemName: icon)
                .font(.body.weight(.semibold))
                .frame(width: 44, height: 44)
                .contentShape(Rectangle())
        }
        .buttonStyle(.borderless)
        .disabled(disabled)
        .accessibilityLabel(label)
    }
}

struct InfoRow: View {
    let title: String
    let value: String

    var body: some View {
        LabeledContent(title) {
            Text(value.isEmpty ? "Not given" : value)
                .foregroundStyle(value.isEmpty ? .tertiary : .secondary)
                .multilineTextAlignment(.trailing)
                .textSelection(.enabled)
        }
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
