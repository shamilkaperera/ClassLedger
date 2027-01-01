import SwiftData
import SwiftUI

/// Receipts for any period, and the button that begins a new one.
struct PaymentsView: View {
    @Environment(\.modelContext) private var context
    @Query(sort: \PayPeriod.startedAt, order: .reverse) private var periods: [PayPeriod]
    @Query(sort: \Payment.paidAt, order: .reverse) private var payments: [Payment]
    @Query(sort: \Student.fullName) private var students: [Student]
    @Query private var batches: [Batch]
    @Query private var places: [ClassPlace]
    @State private var chosenID: UUID?
    @State private var showsUnpaid = false
    @State private var receipt: Payment?
    @State private var asksToStart = false
    @State private var asksToRemove = false
    @State private var newName = ""
    @State private var error: String?

    private var period: PayPeriod? { periods.first { $0.id == chosenID } ?? periods.first }

    var body: some View {
        NavigationStack {
            List {
                if let period { content(period) }
            }
            .navigationTitle("Payments")
        }
        .sheet(item: $receipt) { ReceiptView(payment: $0) }
        .alert("Start a new payment period", isPresented: $asksToStart) {
            TextField("Period name", text: $newName)
            Button("Start", action: start)
            Button("Cancel", role: .cancel) {}
        } message: {
            Text("Every student becomes unpaid for the new period. All earlier receipts are kept.")
        }
        .alert("Remove \(period?.name ?? "")?", isPresented: $asksToRemove) {
            Button("Remove", role: .destructive, action: remove)
            Button("Cancel", role: .cancel) {}
        } message: {
            Text("No payments were recorded in it. The app goes back to the period before.")
        }
        .errorAlert($error)
    }

    @ViewBuilder private func content(_ period: PayPeriod) -> some View {
        let inPeriod = payments.filter { $0.periodID == period.id }
        let receipts = inPeriod.filter { $0.undoneAt == nil }
        let paid = PaidStudents(period: period, payments: payments)
        let unpaid = studentsIn(period).filter { paid[$0.id] == nil }
        let names = ClassNames(batches: batches, places: places)

        Section {
            if periods.count > 1 {
                Picker("Period", selection: Binding(get: { period.id }, set: { chosenID = $0 })) {
                    ForEach(periods) { Text($0.name).tag($0.id) }
                }
            } else {
                LabeledContent("Period", value: period.name)
            }
            HStack {
                figure("Paid", receipts.count, .paid)
                Spacer()
                figure("Unpaid", unpaid.count, .unpaid)
                Spacer()
            }
            .padding(.vertical, 4)
        }
        Section {
            Button("Start new period", systemImage: "arrow.clockwise") {
                newName = (try? Ledger(context).suggestedPeriodName()) ?? ""
                asksToStart = true
            }
            if periods.count > 1, period.id == periods.first?.id, inPeriod.isEmpty {
                Button("Remove \(period.name)", systemImage: "trash", role: .destructive) { asksToRemove = true }
            }
        }
        Section {
            Picker("Show", selection: $showsUnpaid) {
                Text("Paid").tag(false)
                Text("Unpaid").tag(true)
            }
            .pickerStyle(.segmented)
            .listRowInsets(EdgeInsets())
            .listRowBackground(Color.clear)
        }
        Section {
            if showsUnpaid {
                if unpaid.isEmpty { Text("Nobody is unpaid.").foregroundStyle(.secondary) }
                ForEach(unpaid) { student in
                    Button { attempt($error) { receipt = try Ledger(context).markPaid(student, in: period) } } label: {
                        HStack(spacing: 14) {
                            Image(systemName: "circle").font(.system(size: 28, weight: .light)).foregroundStyle(Color.unpaid)
                            VStack(alignment: .leading, spacing: 3) {
                                Text(student.fullName).font(.body.weight(.medium))
                                Text(names.text(student)).font(.footnote).foregroundStyle(.secondary)
                            }
                            Spacer(minLength: 0)
                        }
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("Mark \(student.fullName) as paid")
                }
            } else {
                if receipts.isEmpty { Text("No payments yet.").foregroundStyle(.secondary) }
                ForEach(receipts) { payment in ReceiptRow(title: payment.studentName, payment: payment) { receipt = payment } }
            }
        }
    }

    /// Students added after a period had ended did not owe anything in it.
    private func studentsIn(_ period: PayPeriod) -> [Student] {
        guard let end = periods.last(where: { $0.startedAt > period.startedAt })?.startedAt else { return students }
        return students.filter { $0.createdAt < end }
    }

    private func figure(_ title: String, _ value: Int, _ color: Color) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(title).font(.subheadline).foregroundStyle(.secondary)
            Text(String(value)).font(.system(.title, design: .rounded).weight(.semibold)).monospacedDigit().foregroundStyle(color)
        }
        .accessibilityElement(children: .combine)
    }

    private func start() {
        if attempt($error, { try Ledger(context).startPeriod(named: newName) }) { chosenID = nil }
    }

    private func remove() {
        guard let period else { return }
        if attempt($error, { try Ledger(context).removePeriod(period) }) { chosenID = nil }
    }
}
