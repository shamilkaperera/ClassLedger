import SwiftData
import SwiftUI

struct StudentFormView: View {
    /// Nil registers a new student.
    let student: Student?

    @Environment(\.modelContext) private var context
    @Environment(\.dismiss) private var dismiss
    @State private var draft: StudentDraft
    @State private var original: StudentDraft
    @State private var error: String?
    @State private var duplicate: String?
    @State private var asksToDiscard = false
    @State private var registered: Student?

    init(student: Student?) {
        self.student = student
        let draft = student.map(StudentDraft.init) ?? StudentDraft()
        _draft = State(initialValue: draft)
        _original = State(initialValue: draft)
    }

    var body: some View {
        NavigationStack {
            if let registered { confirmation(registered) } else { form }
        }
        .interactiveDismissDisabled(draft != original && registered == nil)
    }

    private var form: some View {
        Form {
            Section("Student") {
                TextField("Full name", text: $draft.fullName)
                    .textContentType(.name)
                    .textInputAutocapitalization(.words)
                TextField("Phone", text: $draft.phone).keyboardType(.phonePad)
                TextField("School", text: $draft.school).textInputAutocapitalization(.words)
                DatePicker("Joined", selection: $draft.joinedAt, displayedComponents: .date)
            }
            Section("Guardian") {
                TextField("Guardian name", text: $draft.guardianName).textInputAutocapitalization(.words)
                TextField("Guardian phone", text: $draft.guardianPhone).keyboardType(.phonePad)
            }
            if student == nil {
                Section {
                    ClassPicker(batchID: $draft.batchID, placeID: $draft.placeID)
                } header: {
                    Text("Class")
                } footer: {
                    Text("You can leave this unassigned and transfer the student later.")
                }
            }
            Section("Notes") {
                TextField("Notes", text: $draft.notes, axis: .vertical).lineLimit(2...6)
            }
        }
        .navigationTitle(student == nil ? "New student" : "Edit student")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .cancellationAction) {
                Button("Cancel") { if draft == original { dismiss() } else { asksToDiscard = true } }
                    .confirmationDialog("Discard your changes?", isPresented: $asksToDiscard, titleVisibility: .visible) {
                        Button("Discard changes", role: .destructive) { dismiss() }
                        Button("Keep editing", role: .cancel) {}
                    }
            }
            ToolbarItem(placement: .confirmationAction) {
                Button(student == nil ? "Register" : "Save") { save(allowingDuplicate: false) }
                    .disabled(draft.fullName.trimmed.isEmpty)
            }
        }
        .alert("Already registered?", isPresented: Binding(get: { duplicate != nil }, set: { if !$0 { duplicate = nil } })) {
            Button("Register anyway") { save(allowingDuplicate: true) }
            Button("Go back", role: .cancel) {}
        } message: {
            Text("\(duplicate ?? "") has the same name and matching contact details.")
        }
        .errorAlert($error)
    }

    private func confirmation(_ student: Student) -> some View {
        VStack(spacing: 16) {
            Spacer()
            Image(systemName: "checkmark.circle.fill").font(.system(size: 56)).foregroundStyle(Color.paid)
            Text(student.fullName).font(.title2.weight(.semibold)).multilineTextAlignment(.center)
            Text("Student ID").font(.subheadline).foregroundStyle(.secondary)
            Text(student.code).font(.system(.largeTitle, design: .monospaced).weight(.semibold)).textSelection(.enabled)
            Spacer()
            PrimaryButton(title: "Done") { dismiss() }
            Button("Register another") {
                var next = StudentDraft()
                next.batchID = draft.batchID
                next.placeID = draft.placeID
                draft = next
                original = next
                registered = nil
            }
            .padding(.bottom, 8)
        }
        .padding(24)
        .frame(maxWidth: .infinity)
        .background(Color.canvas)
        .navigationTitle("Registered")
        .navigationBarTitleDisplayMode(.inline)
    }

    private func save(allowingDuplicate: Bool) {
        attempt($error) {
            let ledger = Ledger(context)
            if let student {
                try ledger.editStudent(student, draft)
                dismiss()
                return
            }
            if !allowingDuplicate, let similar = try ledger.similarStudent(to: draft) {
                duplicate = "\(similar.fullName) (\(similar.code)\(similar.isArchived ? ", archived" : ""))"
                return
            }
            registered = try ledger.registerStudent(draft)
        }
    }
}

/// Batch, then a place inside that batch. Archived classes are not offered.
struct ClassPicker: View {
    @Binding var batchID: UUID?
    @Binding var placeID: UUID?
    @Query(filter: #Predicate<Batch> { !$0.isArchived }, sort: \Batch.name) private var batches: [Batch]
    @Query(filter: #Predicate<ClassPlace> { !$0.isArchived }, sort: \ClassPlace.name) private var places: [ClassPlace]

    var body: some View {
        Picker("Batch", selection: $batchID) {
            Text("Unassigned").tag(UUID?.none)
            ForEach(batches) { batch in
                Text("\(batch.name), \(batch.academicYear)").tag(UUID?.some(batch.id))
            }
        }
        .onChange(of: batchID) { _, batch in
            let options = places.filter { $0.batchID == batch }
            if !options.contains(where: { $0.id == placeID }) { placeID = options.count == 1 ? options[0].id : nil }
        }
        if let batchID {
            Picker("Place", selection: $placeID) {
                Text("No place").tag(UUID?.none)
                ForEach(places.filter { $0.batchID == batchID }) { place in
                    Text(place.name).tag(UUID?.some(place.id))
                }
            }
        }
    }
}

struct TransferView: View {
    let students: [Student]
    var onDone: () -> Void = {}

    @Environment(\.modelContext) private var context
    @Environment(\.dismiss) private var dismiss
    @State private var batchID: UUID?
    @State private var placeID: UUID?
    @State private var note = ""
    @State private var error: String?
    @State private var asksToConfirm = false

    init(students: [Student], onDone: @escaping () -> Void = {}) {
        self.students = students
        self.onDone = onDone
        _batchID = State(initialValue: students.first?.batchID)
        _placeID = State(initialValue: students.first?.placeID)
    }

    private var who: String { students.count == 1 ? students[0].fullName : "\(students.count) students" }

    var body: some View {
        NavigationStack {
            Form {
                Section("Move \(who) to") { ClassPicker(batchID: $batchID, placeID: $placeID) }
                Section {
                    TextField("Note (optional)", text: $note, axis: .vertical)
                } footer: {
                    Text("Past payments and reports stay with the earlier class. Unpaid fees from this month onward count under the new one.")
                }
            }
            .navigationTitle("Transfer")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Transfer") { asksToConfirm = true }
                        .disabled(students.allSatisfy { $0.batchID == batchID && $0.placeID == placeID })
                }
            }
            .alert("Transfer \(who)?", isPresented: $asksToConfirm) {
                Button("Transfer", action: transfer)
                Button("Cancel", role: .cancel) {}
            } message: {
                Text("New class: \((try? Ledger(context).className(batchID: batchID, placeID: placeID)) ?? "Unassigned")")
            }
            .errorAlert($error)
        }
    }

    private func transfer() {
        let moved = attempt($error) {
            try Ledger(context).transfer(students, toBatch: batchID, place: placeID, note: note)
        }
        if moved {
            dismiss()
            onDone()
        }
    }
}
