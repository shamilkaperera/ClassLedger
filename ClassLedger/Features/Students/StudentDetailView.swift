import SwiftData
import SwiftUI

struct StudentDetailView: View {
    private let studentID: UUID
    @Query private var matches: [Student]
    @Query private var payments: [Payment]
    @Query private var enrollments: [Enrollment]

    init(studentID: UUID) {
        self.studentID = studentID
        _matches = Query(filter: #Predicate<Student> { $0.id == studentID })
        _payments = Query(filter: #Predicate<Payment> { $0.studentID == studentID }, sort: \Payment.periodKey, order: .reverse)
        _enrollments = Query(filter: #Predicate<Enrollment> { $0.studentID == studentID }, sort: \Enrollment.startedAt, order: .reverse)
    }

    var body: some View {
        if let student = matches.first {
            StudentDetailContent(student: student, payments: payments, enrollments: enrollments)
        } else {
            ContentUnavailableView("Student not found", systemImage: "person.slash")
        }
    }
}

private struct StudentDetailContent: View {
    let student: Student
    let payments: [Payment]
    let enrollments: [Enrollment]

    @Environment(\.modelContext) private var context
    @Environment(AppSettings.self) private var settings
    @Query private var batches: [Batch]
    @Query private var places: [ClassPlace]
    @State private var sheet: Sheet?
    @State private var asksToArchive = false
    @State private var ticked: Payment?
    @State private var error: String?

    enum Sheet: String, Identifiable {
        case edit, transfer
        var id: String { rawValue }
    }

    private var paidKeys: Set<Int> { Set(payments.filter { !$0.isReversed }.map(\.periodKey)) }

    /// Months the student was enrolled in and has not paid for, newest first.
    private var unpaidPeriods: [Period] {
        guard let start = enrollments.map(\.startedAt).min() else { return [] }
        var result: [Period] = []
        var period = Period.current
        let first = max(Period(containing: start), Period.current.adding(-35))
        while period >= first {
            if !paidKeys.contains(period.key), enrollments.contains(where: { $0.covers(period) }) { result.append(period) }
            period = period.adding(-1)
        }
        return result
    }

    private func tick(_ period: Period) {
        attempt($error) { ticked = try Ledger(context).markPaid(student, period: period, currency: settings.currency) }
    }

    var body: some View {
        let unpaid = unpaidPeriods
        List {
            Section {
                VStack(alignment: .leading, spacing: 10) {
                    Text(student.fullName).font(.title2.weight(.semibold)).textSelection(.enabled)
                    HStack {
                        Text(student.code).font(.subheadline.monospacedDigit()).foregroundStyle(.secondary).textSelection(.enabled)
                        Spacer()
                        if student.isArchived {
                            StatusPill(status: .archived)
                        } else if paidKeys.contains(Period.current.key) {
                            StatusPill(status: .paid)
                        } else if unpaid.first == .current {
                            StatusPill(status: .unpaid)
                        }
                    }
                }
                .padding(.vertical, 4)
            }

            Section(unpaid.isEmpty ? "Payments" : "Tap a month to mark it paid") {
                if unpaid.isEmpty { Text("Nothing is owed.").foregroundStyle(.secondary) }
                ForEach(unpaid) { period in
                    Button { tick(period) } label: { TickRow(title: period.title, detail: nil, isPaid: false) }
                        .buttonStyle(.plain)
                        .accessibilityLabel("Mark \(period.title) as paid")
                }
            }

            Section("Details") {
                InfoRow(title: "Class", value: ClassNames(batches: batches, places: places).text(student))
                InfoRow(title: "Phone", value: student.phone)
                InfoRow(title: "Guardian", value: student.guardianName)
                InfoRow(title: "Guardian phone", value: student.guardianPhone)
                InfoRow(title: "School", value: student.school)
                InfoRow(title: "Joined", value: student.joinedAt.dayText)
                if !student.notes.isEmpty { Text(student.notes).textSelection(.enabled) }
            }

            Section {
                if payments.isEmpty { Text("No payments yet.").foregroundStyle(.secondary) }
                ForEach(payments) { payment in
                    NavigationLink { PaymentDetailView(paymentID: payment.id) } label: {
                        PaymentRow(payment: payment, showsStudent: false)
                    }
                }
            } header: {
                Text("Payment history")
            } footer: {
                let total = payments.filter { !$0.isReversed }.reduce(0) { $0 + $1.amountMinor }
                if total > 0 { Text("Total paid: \(Money.format(total, currency: settings.currency))") }
            }

            Section("Class history") {
                // A zero-length entry only means the class was corrected before the student started.
                ForEach(enrollments.filter { $0.endedAt != $0.startedAt }) { EnrollmentRow(enrollment: $0) }
            }
        }
        .navigationTitle("Student")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                Menu {
                    Button("Edit", systemImage: "pencil") { sheet = .edit }
                    if student.isArchived {
                        Button("Restore", systemImage: "arrow.uturn.backward") {
                            attempt($error) { try Ledger(context).restoreStudent(student) }
                        }
                    } else {
                        Button("Transfer", systemImage: "arrow.left.arrow.right") { sheet = .transfer }
                        Button("Archive", systemImage: "archivebox", role: .destructive) { asksToArchive = true }
                    }
                } label: {
                    Label("More", systemImage: "ellipsis.circle")
                }
            }
        }
        .alert("Archive \(student.fullName)?", isPresented: $asksToArchive) {
            Button("Archive", role: .destructive) { attempt($error) { try Ledger(context).archiveStudent(student) } }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text("The student leaves the active list. Every payment is kept, and you can restore the student at any time.")
        }
        .sheet(item: $sheet) { sheet in
            switch sheet {
            case .edit: StudentFormView(student: student)
            case .transfer: TransferView(students: [student])
            }
        }
        .tickNotice($ticked)
        .errorAlert($error)
    }
}

private struct EnrollmentRow: View {
    let enrollment: Enrollment
    @Query private var batches: [Batch]
    @Query private var places: [ClassPlace]

    var body: some View {
        // An open enrollment shows today's names; a closed one keeps the names from its last day.
        let batch = enrollment.endedAt == nil ? batches.first { $0.id == enrollment.batchID } : nil
        let place = enrollment.endedAt == nil ? places.first { $0.id == enrollment.placeID } : nil
        let names = [batch?.name ?? enrollment.batchName, place?.name ?? enrollment.placeName].filter { !$0.isEmpty }
        VStack(alignment: .leading, spacing: 3) {
            Text(names.isEmpty ? "Unassigned" : names.joined(separator: ", "))
            Text("\(enrollment.startedAt.dayText) to \(enrollment.endedAt?.dayText ?? "now")")
                .font(.footnote).foregroundStyle(.secondary)
            if !enrollment.note.isEmpty { Text(enrollment.note).font(.footnote).foregroundStyle(.secondary) }
        }
    }
}
