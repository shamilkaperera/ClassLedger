import SwiftData
import SwiftUI

/// The main working screen: one list for the month, one tap per student.
struct PaymentsView: View {
    @Environment(\.modelContext) private var context
    @Environment(AppSettings.self) private var settings
    @Query private var students: [Student]
    @Query private var enrollments: [Enrollment]
    @Query private var payments: [Payment]
    @Query(sort: \Batch.name) private var batches: [Batch]
    @Query private var places: [ClassPlace]
    @State private var period = Period.current
    @State private var batchID: UUID?
    @State private var show = Show.all
    @State private var search = ""
    @State private var ticked: Payment?
    @State private var error: String?

    enum Show: String, CaseIterable, Identifiable {
        case all = "All", unpaid = "Unpaid", paid = "Paid"
        var id: String { rawValue }
    }

    var body: some View {
        let report = PeriodReport(period: period, students: students, enrollments: enrollments,
                                  payments: payments, batches: batches, places: places)
        let inBatch = report.rows.filter { batchID == nil || $0.batchID == batchID }
        let rows = inBatch.filter { row in
            (show == .all || row.isPaid == (show == .paid)) && row.student.matches(search)
        }
        let paidCount = inBatch.filter(\.isPaid).count
        NavigationStack {
            List {
                Section {
                    PeriodStepper(period: $period)
                    if batches.filter({ !$0.isArchived }).count > 1 {
                        Picker("Batch", selection: $batchID) {
                            Text("All batches").tag(UUID?.none)
                            ForEach(batches.filter { !$0.isArchived }) { batch in
                                Text("\(batch.name), \(batch.academicYear)").tag(UUID?.some(batch.id))
                            }
                        }
                    }
                    Picker("Show", selection: $show) { ForEach(Show.allCases) { Text($0.rawValue).tag($0) } }
                        .pickerStyle(.segmented)
                }
                Section {
                    if rows.isEmpty { Text(emptyText(hasStudents: !inBatch.isEmpty)).foregroundStyle(.secondary) }
                    ForEach(rows) { row in studentRow(row) }
                } header: {
                    Text("\(paidCount) of \(inBatch.count) paid")
                }
            }
            .navigationTitle("Payments")
            .navigationDestination(for: UUID.self) { PaymentDetailView(paymentID: $0) }
            .searchable(text: $search, prompt: "Name, phone or student ID")
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    NavigationLink { ReportsView() } label: { Label("Reports", systemImage: "chart.bar") }
                }
                ToolbarItem(placement: .topBarTrailing) {
                    NavigationLink { PaymentHistoryView() } label: { Label("History", systemImage: "clock.arrow.circlepath") }
                }
            }
        }
        .tickNotice($ticked)
        .errorAlert($error)
    }

    @ViewBuilder private func studentRow(_ row: StudentStatus) -> some View {
        if let payment = row.payment {
            NavigationLink(value: payment.id) {
                TickRow(title: row.student.fullName, detail: ReferenceGenerator.display(payment.reference), isPaid: true)
            }
            .accessibilityLabel("\(row.student.fullName), paid, open receipt")
        } else {
            Button { tick(row.student) } label: {
                TickRow(title: row.student.fullName, detail: row.student.code, isPaid: false)
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Mark \(row.student.fullName) as paid")
        }
    }

    private func tick(_ student: Student) {
        attempt($error) { ticked = try Ledger(context).markPaid(student, period: period, currency: settings.currency) }
    }

    private func emptyText(hasStudents: Bool) -> String {
        if !search.trimmed.isEmpty { return "No student matches your search." }
        if !hasStudents { return "No students in \(period.title)." }
        return show == .unpaid ? "Everyone has paid." : "Nobody has paid yet."
    }
}

struct TickRow: View {
    let title: String
    let detail: String?
    let isPaid: Bool

    var body: some View {
        HStack(spacing: 14) {
            Image(systemName: isPaid ? "checkmark.circle.fill" : "circle")
                .font(.title2)
                .foregroundStyle(isPaid ? Color.paid : Color.secondary)
            VStack(alignment: .leading, spacing: 2) {
                Text(title).font(.body.weight(.medium)).foregroundStyle(.primary)
                if let detail { Text(detail).font(.footnote.monospaced()).foregroundStyle(.secondary) }
            }
            Spacer(minLength: 0)
        }
        .frame(minHeight: 40)
        .contentShape(Rectangle())
    }
}

extension View {
    /// Shown for a few seconds after a tick, with the reference code and a way back.
    func tickNotice(_ payment: Binding<Payment?>) -> some View { modifier(TickNotice(payment: payment)) }
}

private struct TickNotice: ViewModifier {
    @Binding var payment: Payment?
    @Environment(\.modelContext) private var context
    @State private var copied = false
    @State private var error: String?

    func body(content: Content) -> some View {
        content
            .overlay(alignment: .bottom) {
                if let payment {
                    HStack(spacing: 14) {
                        VStack(alignment: .leading, spacing: 2) {
                            Text("\(payment.studentName) paid").font(.subheadline.weight(.semibold)).lineLimit(1)
                            Text("\(ReferenceGenerator.display(payment.reference)), \(payment.amountText)")
                                .font(.footnote.monospaced()).foregroundStyle(.secondary).lineLimit(1)
                        }
                        Spacer(minLength: 0)
                        Button(copied ? "Copied" : "Copy") {
                            Clipboard.copy(payment.reference)
                            copied = true
                        }
                        Button("Undo") { undo(payment) }.foregroundStyle(Color.due)
                    }
                    .font(.subheadline.weight(.semibold))
                    .padding(16)
                    .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 18, style: .continuous))
                    .padding(.horizontal, 16)
                    .padding(.bottom, 64)
                }
            }
            .sensoryFeedback(.success, trigger: payment?.id) { _, new in new != nil }
            .task(id: payment?.id) {
                copied = false
                guard payment != nil else { return }
                try? await Task.sleep(nanoseconds: 8_000_000_000)
                if !Task.isCancelled { payment = nil }
            }
            .errorAlert($error)
    }

    private func undo(_ payment: Payment) {
        attempt($error) { try Ledger(context).undoTick(payment) }
        self.payment = nil
    }
}
