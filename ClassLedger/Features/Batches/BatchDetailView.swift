import SwiftData
import SwiftUI

struct BatchDetailView: View {
    @Query private var matches: [Batch]
    @Query private var places: [ClassPlace]
    @Query private var students: [Student]

    init(batchID: UUID) {
        let optionalID: UUID? = batchID
        _matches = Query(filter: #Predicate<Batch> { $0.id == batchID })
        _places = Query(filter: #Predicate<ClassPlace> { $0.batchID == batchID }, sort: \ClassPlace.name)
        _students = Query(filter: #Predicate<Student> { $0.batchID == optionalID && !$0.isArchived }, sort: \Student.fullName)
    }

    var body: some View {
        if let batch = matches.first {
            BatchDetailContent(batch: batch, places: places, students: students)
        } else {
            ContentUnavailableView("Batch not found", systemImage: "rectangle.stack.badge.minus")
        }
    }
}

private struct BatchDetailContent: View {
    let batch: Batch
    let places: [ClassPlace]
    let students: [Student]

    @Environment(\.modelContext) private var context
    @Environment(AppSettings.self) private var settings
    @State private var showsEdit = false
    @State private var showsNewPlace = false
    @State private var editedPlace: ClassPlace?
    @State private var placeToArchive: ClassPlace?
    @State private var asksToArchive = false
    @State private var error: String?

    var body: some View {
        List {
            Section {
                InfoRow(title: "Academic year", value: batch.academicYear)
                InfoRow(title: "Monthly fee", value: batch.feeMinor > 0 ? Money.format(batch.feeMinor, currency: settings.currency) : "")
                InfoRow(title: "Students", value: String(students.count))
                if !batch.notes.isEmpty { Text(batch.notes) }
                if batch.isArchived { StatusPill(status: .archived) }
            }
            Section("Class places") {
                ForEach(places.filter { !$0.isArchived }) { place in
                    NavigationLink { RosterView(title: place.name, batchID: batch.id, placeID: place.id) } label: { placeRow(place) }
                        .swipeActions {
                            Button("Archive") { placeToArchive = place }.tint(.orange)
                            Button("Edit") { editedPlace = place }.tint(.blue)
                        }
                        .contextMenu {
                            Button("Edit", systemImage: "pencil") { editedPlace = place }
                            Button("Archive", systemImage: "archivebox") { placeToArchive = place }
                        }
                }
                let unplaced = students.filter { $0.placeID == nil }.count
                if unplaced > 0 {
                    NavigationLink { RosterView(title: "No place", batchID: batch.id, placeID: nil) } label: {
                        LabeledContent("No place", value: String(unplaced))
                    }
                }
                if !batch.isArchived { Button("Add place", systemImage: "plus") { showsNewPlace = true } }
            }
            let archived = places.filter(\.isArchived)
            if !archived.isEmpty {
                Section("Archived places") {
                    ForEach(archived) { place in
                        HStack {
                            Text(place.name).foregroundStyle(.secondary)
                            Spacer()
                            Button("Restore") { attempt($error) { try Ledger(context).restorePlace(place) } }
                                .buttonStyle(.borderless)
                        }
                    }
                }
            }
        }
        .navigationTitle(batch.name)
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                Menu {
                    Button("Edit batch", systemImage: "pencil") { showsEdit = true }
                    if batch.isArchived {
                        Button("Restore batch", systemImage: "arrow.uturn.backward") {
                            attempt($error) { try Ledger(context).restoreBatch(batch) }
                        }
                    } else {
                        Button("Archive batch", systemImage: "archivebox", role: .destructive) { asksToArchive = true }
                    }
                } label: {
                    Label("More", systemImage: "ellipsis.circle")
                }
            }
        }
        .alert("Archive \(batch.name)?", isPresented: $asksToArchive) {
            if !students.isEmpty {
                Button("Archive batch and \(students.count) \(students.count == 1 ? "student" : "students")", role: .destructive) { archive(true) }
            }
            Button(students.isEmpty ? "Archive" : "Archive batch only", role: .destructive) { archive(false) }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text(students.isEmpty ? "All history is kept, and you can restore it at any time."
                 : "All history is kept. If you archive only the batch, its students stay active and keep appearing as unpaid each month.")
        }
        .alert("Archive this place?", isPresented: Binding(get: { placeToArchive != nil }, set: { if !$0 { placeToArchive = nil } }),
               presenting: placeToArchive) { place in
            Button("Archive", role: .destructive) { attempt($error) { try Ledger(context).archivePlace(place) } }
            Button("Cancel", role: .cancel) {}
        } message: { place in
            Text("\(place.name) will no longer be offered for new students. Its history is kept.")
        }
        .sheet(isPresented: $showsEdit) { BatchFormView(batch: batch) }
        .sheet(isPresented: $showsNewPlace) { PlaceFormView(batch: batch, place: nil) }
        .sheet(item: $editedPlace) { PlaceFormView(batch: batch, place: $0) }
        .errorAlert($error)
    }

    private func placeRow(_ place: ClassPlace) -> some View {
        let count = students.filter { $0.placeID == place.id }.count
        return HStack {
            VStack(alignment: .leading, spacing: 3) {
                Text(place.name)
                if !place.schedule.isEmpty { Text(place.schedule).font(.footnote).foregroundStyle(.secondary) }
            }
            Spacer()
            Text("\(count) \(count == 1 ? "student" : "students")").font(.subheadline).foregroundStyle(.secondary)
        }
    }

    private func archive(_ includingStudents: Bool) {
        attempt($error) { try Ledger(context).archiveBatch(batch, includingStudents: includingStudents) }
    }
}

private struct PlaceFormView: View {
    let batch: Batch
    let place: ClassPlace?

    @Environment(\.modelContext) private var context
    @Environment(\.dismiss) private var dismiss
    @State private var name: String
    @State private var schedule: String
    @State private var error: String?

    init(batch: Batch, place: ClassPlace?) {
        self.batch = batch
        self.place = place
        _name = State(initialValue: place?.name ?? "")
        _schedule = State(initialValue: place?.schedule ?? "")
    }

    var body: some View {
        NavigationStack {
            Form {
                TextField("Place name", text: $name).textInputAutocapitalization(.words)
                TextField("Day and time (optional)", text: $schedule)
            }
            .navigationTitle(place == nil ? "New place" : "Edit place")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Save", action: save).disabled(name.trimmed.isEmpty)
                }
            }
            .errorAlert($error)
        }
        .presentationDetents([.medium])
    }

    private func save() {
        let saved = attempt($error) {
            if let place {
                try Ledger(context).editPlace(place, name: name, schedule: schedule)
            } else {
                try Ledger(context).addPlace(to: batch, name: name, schedule: schedule)
            }
        }
        if saved { dismiss() }
    }
}

/// Students in one place, with multiple selection for transfers.
private struct RosterView: View {
    let title: String
    let placeID: UUID?
    @Query private var students: [Student]
    @State private var selection = Set<UUID>()
    @State private var editMode = EditMode.inactive
    @State private var showsTransfer = false

    init(title: String, batchID: UUID, placeID: UUID?) {
        self.title = title
        self.placeID = placeID
        let optionalID: UUID? = batchID
        _students = Query(filter: #Predicate<Student> { $0.batchID == optionalID && !$0.isArchived }, sort: \Student.fullName)
    }

    private var shown: [Student] { students.filter { $0.placeID == placeID } }

    var body: some View {
        List(selection: $selection) {
            ForEach(shown) { student in
                NavigationLink { StudentDetailView(studentID: student.id) } label: {
                    VStack(alignment: .leading, spacing: 3) {
                        Text(student.fullName)
                        Text(student.code).font(.footnote.monospacedDigit()).foregroundStyle(.secondary)
                    }
                }
                .tag(student.id)
            }
        }
        .overlay { if shown.isEmpty { ContentUnavailableView("No students here", systemImage: "person.2") } }
        .environment(\.editMode, $editMode)
        .navigationTitle(title)
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                Button(editMode == .active ? "Done" : "Select") {
                    editMode = editMode == .active ? .inactive : .active
                    selection = []
                }
                .disabled(shown.isEmpty)
            }
            if editMode == .active {
                ToolbarItemGroup(placement: .bottomBar) {
                    Button(selection.count == shown.count ? "Deselect all" : "Select all") {
                        selection = selection.count == shown.count ? [] : Set(shown.map(\.id))
                    }
                    Spacer()
                    Button("Transfer \(selection.count)") { showsTransfer = true }.disabled(selection.isEmpty)
                }
            }
        }
        .toolbar(editMode == .active ? .hidden : .automatic, for: .tabBar)
        .sheet(isPresented: $showsTransfer) {
            TransferView(students: shown.filter { selection.contains($0.id) }) {
                selection = []
                editMode = .inactive
            }
        }
    }
}
