import SwiftUI

/// Opens as soon as a student is marked paid, and again whenever a receipt is tapped.
struct ReceiptView: View {
    let payment: Payment

    @Environment(\.modelContext) private var context
    @Environment(\.dismiss) private var dismiss
    @State private var copied = false
    @State private var asksToUndo = false
    @State private var error: String?

    var body: some View {
        NavigationStack {
            VStack(spacing: 0) {
                Spacer(minLength: 8)
                Image(systemName: "checkmark.circle.fill")
                    .font(.system(size: 52))
                    .foregroundStyle(Color.paid)
                    .accessibilityHidden(true)
                Text(payment.studentName)
                    .font(.title2.weight(.semibold))
                    .multilineTextAlignment(.center)
                    .padding(.top, 14)
                Text("Paid for \(payment.periodName)").foregroundStyle(.secondary).padding(.top, 2)
                VStack(spacing: 8) {
                    Text("Receipt code").font(.footnote).foregroundStyle(.secondary)
                    Text(payment.displayCode)
                        .font(.system(size: 36, weight: .semibold, design: .monospaced))
                        .lineLimit(1)
                        .minimumScaleFactor(0.6)
                        .textSelection(.enabled)
                    Text(payment.paidAt.dayText).font(.footnote).foregroundStyle(.secondary)
                }
                .padding(.vertical, 22)
                .frame(maxWidth: .infinity)
                .background(Color.card, in: RoundedRectangle(cornerRadius: 22, style: .continuous))
                .padding(.top, 24)
                HStack(spacing: 12) {
                    Button(action: copy) { buttonLabel(copied ? "Copied" : "Copy", copied ? "checkmark" : "doc.on.doc") }
                        .buttonStyle(.bordered)
                    ShareLink(item: payment.shareText) { buttonLabel("Share", "square.and.arrow.up") }
                        .buttonStyle(.borderedProminent)
                }
                .buttonBorderShape(.roundedRectangle(radius: 14))
                .padding(.top, 16)
                Spacer(minLength: 8)
                Button("Marked by mistake? Undo", role: .destructive) { asksToUndo = true }.font(.subheadline)
            }
            .padding(.horizontal, 24)
            .padding(.bottom, 12)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .background(Color.canvas)
            .toolbar { ToolbarItem(placement: .confirmationAction) { Button("Done") { dismiss() } } }
            .alert("Mark \(payment.studentName) as unpaid?", isPresented: $asksToUndo) {
                Button("Mark as unpaid", role: .destructive) {
                    if attempt($error, { try Ledger(context).undo(payment) }) { dismiss() }
                }
                Button("Cancel", role: .cancel) {}
            } message: {
                Text("Receipt code \(payment.displayCode) will no longer be valid.")
            }
            .errorAlert($error)
        }
        .presentationDetents([.fraction(0.72), .large])
        .sensoryFeedback(.success, trigger: copied) { _, new in new }
        .task(id: copied) {
            guard copied else { return }
            try? await Task.sleep(nanoseconds: 2_000_000_000)
            copied = false
        }
    }

    private func buttonLabel(_ title: String, _ icon: String) -> some View {
        HStack(spacing: 8) {
            Image(systemName: icon)
            Text(title)
        }
        .font(.headline)
        .frame(maxWidth: .infinity, minHeight: 36)
    }

    private func copy() {
        Clipboard.copy(payment.displayCode)
        copied = true
    }
}

struct ReceiptRow: View {
    let title: String
    let payment: Payment
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            HStack {
                VStack(alignment: .leading, spacing: 3) {
                    Text(title).font(.body.weight(.medium))
                    Text(payment.paidAt.dayText).font(.footnote).foregroundStyle(.secondary)
                }
                Spacer(minLength: 8)
                Text(payment.displayCode).font(.subheadline.monospaced()).foregroundStyle(.secondary)
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }
}
