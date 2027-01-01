import SwiftData
import SwiftUI

struct StudentDetailView: View {
    @Query private var matches: [Student]
    @Query private var payments: [Payment]
    @Query private var batches: [Batch]
    @Query private var places: [ClassPlace]
    @State private var showsForm = false
    @State private var receipt: Payment?

    init(studentID: UUID) {
        _matches = Query(filter: #Predicate<Student> { $0.id == studentID })
        _payments = Query(filter: #Predicate<Payment> { $0.studentID == studentID && $0.undoneAt == nil },
                          sort: \Payment.paidAt, order: .reverse)
    }

    var body: some View {
        if let student = matches.first {
            List {
                Section {
                    InfoRow(title: "Name", value: student.fullName)
                    InfoRow(title: "Student ID", value: student.code)
                    if !student.phone.isEmpty { InfoRow(title: "Phone", value: student.phone) }
                    InfoRow(title: "Batch", value: batches.first { $0.id == student.batchID }?.name ?? "")
                    InfoRow(title: "Class place", value: places.first { $0.id == student.placeID }?.name ?? "")
                }
                Section("Receipts") {
                    if payments.isEmpty { Text("No payments yet.").foregroundStyle(.secondary) }
                    ForEach(payments) { payment in ReceiptRow(title: payment.periodName, payment: payment) { receipt = payment } }
                }
            }
            .navigationTitle(student.fullName)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .topBarTrailing) { Button("Edit") { showsForm = true } } }
            .sheet(isPresented: $showsForm) { StudentFormView(student: student) }
            .sheet(item: $receipt) { ReceiptView(payment: $0) }
        } else {
            ContentUnavailableView("Student deleted", systemImage: "person.slash")
        }
    }
}

struct InfoRow: View {
    let title: String
    let value: String

    var body: some View {
        LabeledContent(title) { Text(value).multilineTextAlignment(.trailing).textSelection(.enabled) }
    }
}

struct StudentFormView: View {
    /// Nil adds a new student.
    let student: Student?

    @Environment(\.modelContext) private var context
    @Environment(\.dismiss) private var dismiss
    @Query(sort: \Batch.name) private var batches: [Batch]
    @Query(sort: \ClassPlace.name) private var places: [ClassPlace]
    @State private var draft: StudentDraft
    @State private var asksToDelete = false
    @State private var error: String?

    init(student: Student?, filter: ClassFilter = ClassFilter()) {
        self.student = student
        var draft = StudentDraft(batchID: filter.batchID, placeID: filter.placeID)
        if let student {
            draft = StudentDraft(fullName: student.fullName, phone: student.phone,
                                 batchID: student.batchID, placeID: student.placeID)
        }
        _draft = State(initialValue: draft)
    }

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    TextField("Full name", text: $draft.fullName).textInputAutocapitalization(.words)
                    TextField("Phone number (optional)", text: $draft.phone).keyboardType(.phonePad)
                }
                Section {
                    Picker("Batch", selection: $draft.batchID) {
                        Text("Choose").tag(UUID?.none)
                        ForEach(batches) { Text($0.name).tag(UUID?.some($0.id)) }
                    }
                    if let batchID = draft.batchID {
                        Picker("Class place", selection: $draft.placeID) {
                            Text("Choose").tag(UUID?.none)
                            ForEach(places.filter { $0.batchID == batchID }) { Text($0.name).tag(UUID?.some($0.id)) }
                        }
                    }
                } footer: {
                    if student != nil { Text("To move the student, choose another batch or class place.") }
                }
                if student != nil {
                    Section { Button("Delete student", role: .destructive) { asksToDelete = true } }
                }
            }
            .navigationTitle(student == nil ? "New student" : "Edit student")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Save", action: save)
                        .disabled(draft.fullName.trimmed.isEmpty || draft.batchID == nil || draft.placeID == nil)
                }
            }
            .onAppear { if draft.batchID == nil, batches.count == 1 { draft.batchID = batches[0].id } }
            .onChange(of: draft.batchID) { _, _ in chooseOnlyPlace() }
            .alert("Delete \(student?.fullName ?? "")?", isPresented: $asksToDelete) {
                Button("Delete", role: .destructive, action: delete)
                Button("Cancel", role: .cancel) {}
            } message: {
                Text("This can't be undone. Past receipts are kept under Payments.")
            }
            .errorAlert($error)
        }
    }

    private func chooseOnlyPlace() {
        let options = places.filter { $0.batchID == draft.batchID }
        if !options.contains(where: { $0.id == draft.placeID }) { draft.placeID = options.count == 1 ? options[0].id : nil }
    }

    private func save() {
        if attempt($error, { try Ledger(context).saveStudent(student, draft) }) { dismiss() }
    }

    private func delete() {
        guard let student else { return }
        if attempt($error, { try Ledger(context).deleteStudent(student) }) { dismiss() }
    }
}
