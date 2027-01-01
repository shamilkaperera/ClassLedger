import SwiftData
import SwiftUI

/// Fill in, review, confirm. The reference is created only when the payment is confirmed.
struct RecordPaymentView: View {
    @Environment(\.modelContext) private var context
    @Environment(\.dismiss) private var dismiss
    @Environment(AppSettings.self) private var settings
    @State private var student: Student?
    @State private var period = Period.current
    @State private var amount = ""
    @State private var paidAt = Date()
    @State private var note = ""
    @State private var step = Step.form
    @State private var error: String?
    @State private var showsPicker = false

    private enum Step {
        case form
        case review(amountMinor: Int)
        case saved(Payment)
    }

    init(student: Student? = nil) {
        _student = State(initialValue: student)
    }

    private var amountMinor: Int? { Money.parse(amount, currency: settings.currency) }

    private var existing: Payment? {
        guard let student else { return nil }
        return try? Ledger(context).activePayment(studentID: student.id, period: period)
    }

    private var hasProgress: Bool {
        if case .saved = step { return false }
        return !amount.isEmpty
    }

    var body: some View {
        NavigationStack {
            switch step {
            case .form: form
            case .review(let amountMinor): review(amountMinor)
            case .saved(let payment): saved(payment)
            }
        }
        .interactiveDismissDisabled(hasProgress)
        .errorAlert($error)
    }

    private var form: some View {
        let existing = existing
        return Form {
            Section("Student") {
                Button { showsPicker = true } label: {
                    HStack {
                        if let student {
                            VStack(alignment: .leading, spacing: 2) {
                                Text(student.fullName).foregroundStyle(.primary)
                                Text(student.code).font(.footnote.monospacedDigit()).foregroundStyle(.secondary)
                            }
                        } else {
                            Text("Choose a student")
                        }
                        Spacer()
                        Image(systemName: "chevron.right").font(.footnote.weight(.semibold)).foregroundStyle(.tertiary)
                    }
                    .contentShape(Rectangle())
                }
            }
            Section {
                PeriodStepper(period: $period)
            } header: {
                Text("Payment period")
            } footer: {
                if let existing {
                    Label("Already paid: \(existing.amountText), reference \(ReferenceGenerator.display(existing.reference))",
                          systemImage: "exclamationmark.triangle.fill")
                        .foregroundStyle(Color.due)
                }
            }
            Section {
                HStack {
                    Text(settings.currency).foregroundStyle(.secondary)
                    TextField("Amount", text: $amount)
                        .keyboardType(.decimalPad)
                        .font(.title3.weight(.semibold).monospacedDigit())
                        .multilineTextAlignment(.trailing)
                }
                DatePicker("Payment date", selection: $paidAt, in: ...Date(), displayedComponents: .date)
                TextField("Note (optional)", text: $note, axis: .vertical)
            } header: {
                Text("Payment")
            } footer: {
                if !amount.isEmpty, amountMinor == nil { Text("Enter a valid amount.").foregroundStyle(.red) }
            }
            Section {
                PrimaryButton(title: "Review payment") {
                    if let amountMinor { step = .review(amountMinor: amountMinor) }
                }
                .disabled(student == nil || amountMinor == nil || existing != nil)
                .listRowInsets(EdgeInsets())
                .listRowBackground(Color.clear)
            }
        }
        .navigationTitle("Record payment")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar { ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } } }
        .sheet(isPresented: $showsPicker) { StudentPicker(period: period) { student = $0 } }
    }

    private func review(_ amountMinor: Int) -> some View {
        ScrollView {
            VStack(spacing: 20) {
                Card {
                    VStack(alignment: .leading, spacing: 14) {
                        Text(Money.format(amountMinor, currency: settings.currency))
                            .font(.system(.largeTitle, design: .rounded).weight(.semibold))
                            .monospacedDigit().minimumScaleFactor(0.5).lineLimit(1)
                        Divider()
                        InfoRow(title: "Student", value: student?.fullName ?? "")
                        InfoRow(title: "Student ID", value: student?.code ?? "")
                        InfoRow(title: "Period", value: period.title)
                        InfoRow(title: "Payment date", value: paidAt.dayText)
                        if !note.trimmed.isEmpty { InfoRow(title: "Note", value: note.trimmed) }
                    }
                }
                Text("Confirm only after you have received the money. A confirmed payment can't be edited, only reversed.")
                    .font(.footnote).foregroundStyle(.secondary).multilineTextAlignment(.center)
                PrimaryButton(title: "Confirm payment", icon: "checkmark") { confirm(amountMinor) }
                Button("Go back and edit") { step = .form }
            }
            .padding(16)
        }
        .background(Color.canvas)
        .navigationTitle("Check the details")
        .navigationBarTitleDisplayMode(.inline)
    }

    private func saved(_ payment: Payment) -> some View {
        ScrollView {
            VStack(spacing: 20) {
                Label("Payment saved", systemImage: "checkmark.circle.fill")
                    .font(.title3.weight(.semibold)).foregroundStyle(Color.paid).padding(.top, 8)
                ReceiptCard(payment: payment)
                PrimaryButton(title: "Done") { dismiss() }
                Button("Record another payment") {
                    student = nil
                    amount = ""
                    note = ""
                    paidAt = Date()
                    step = .form
                }
            }
            .padding(16)
        }
        .background(Color.canvas)
        .navigationTitle("Receipt")
        .navigationBarTitleDisplayMode(.inline)
        .sensoryFeedback(.success, trigger: payment.id, condition: { _, _ in true })
    }

    private func confirm(_ amountMinor: Int) {
        // A second tap finds the step already changed, and `Ledger` rejects a duplicate in any case.
        guard case .review = step, let student else { return }
        attempt($error) {
            step = .saved(try Ledger(context).recordPayment(
                student: student, period: period, amountMinor: amountMinor, currency: settings.currency,
                paidAt: min(paidAt, Date()), note: note
            ))
        }
    }
}

private struct StudentPicker: View {
    let period: Period
    let onPick: (Student) -> Void

    @Environment(\.dismiss) private var dismiss
    @Query(filter: #Predicate<Student> { !$0.isArchived }, sort: \Student.fullName) private var students: [Student]
    @Query private var batches: [Batch]
    @Query private var places: [ClassPlace]
    @Query private var payments: [Payment]
    @State private var search = ""

    init(period: Period, onPick: @escaping (Student) -> Void) {
        self.period = period
        self.onPick = onPick
        let key = period.key
        _payments = Query(filter: #Predicate<Payment> { $0.periodKey == key && !$0.isReversed })
    }

    var body: some View {
        let paidIDs = Set(payments.map(\.studentID))
        let shown = students.filter { $0.matches(search) }
        let names = ClassNames(batches: batches, places: places)
        NavigationStack {
            List(shown) { student in
                Button {
                    onPick(student)
                    dismiss()
                } label: {
                    StudentRow(student: student, className: names.text(student), status: paidIDs.contains(student.id) ? .paid : nil)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
            }
            .overlay {
                if students.isEmpty {
                    ContentUnavailableView("No students yet", systemImage: "person.2", description: Text("Register a student first."))
                } else if shown.isEmpty {
                    ContentUnavailableView.search(text: search)
                }
            }
            .searchable(text: $search, placement: .navigationBarDrawer(displayMode: .always), prompt: "Name, phone or student ID")
            .navigationTitle("Choose a student")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } } }
        }
    }
}
