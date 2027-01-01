import SwiftData
import SwiftUI

struct BatchesView: View {
    @Query(sort: \Batch.name) private var batches: [Batch]
    @Query(filter: #Predicate<ClassPlace> { !$0.isArchived }) private var places: [ClassPlace]
    @Query(filter: #Predicate<Student> { !$0.isArchived }) private var students: [Student]
    @State private var showsArchived = false
    @State private var showsForm = false
    @State private var search = ""

    var body: some View {
        let shown = batches.filter {
            $0.isArchived == showsArchived && (search.trimmed.isEmpty || "\($0.name) \($0.academicYear)".folded.contains(search.folded))
        }
        let years = Dictionary(grouping: shown, by: \.academicYear).sorted { $0.key > $1.key }
        NavigationStack {
            List {
                ForEach(years, id: \.key) { year, batches in
                    Section(year) {
                        ForEach(batches) { batch in NavigationLink(value: batch.id) { row(batch) } }
                    }
                }
            }
            .overlay { if shown.isEmpty { emptyState } }
            .navigationTitle(showsArchived ? "Archived batches" : "Batches")
            .navigationDestination(for: UUID.self) { BatchDetailView(batchID: $0) }
            .searchable(text: $search, prompt: "Batch or academic year")
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    Button(showsArchived ? "Show active" : "Show archived",
                           systemImage: showsArchived ? "archivebox.fill" : "archivebox") { showsArchived.toggle() }
                }
                ToolbarItem(placement: .topBarTrailing) {
                    Button("New batch", systemImage: "plus") { showsForm = true }
                }
            }
        }
        .sheet(isPresented: $showsForm) { BatchFormView(batch: nil) }
    }

    private func row(_ batch: Batch) -> some View {
        let placeCount = places.filter { $0.batchID == batch.id }.count
        let studentCount = students.filter { $0.batchID == batch.id }.count
        return VStack(alignment: .leading, spacing: 3) {
            Text(batch.name).font(.body.weight(.medium))
            Text("\(studentCount) \(studentCount == 1 ? "student" : "students"), \(placeCount) \(placeCount == 1 ? "place" : "places")")
                .font(.footnote).foregroundStyle(.secondary)
        }
        .padding(.vertical, 2)
    }

    @ViewBuilder private var emptyState: some View {
        if !search.trimmed.isEmpty {
            ContentUnavailableView.search(text: search)
        } else if showsArchived {
            ContentUnavailableView("No archived batches", systemImage: "archivebox")
        } else {
            ContentUnavailableView {
                Label("No batches yet", systemImage: "rectangle.stack")
            } description: {
                Text("A batch groups students by class and academic year, and can meet in several places.")
            } actions: {
                Button("New batch") { showsForm = true }.buttonStyle(.borderedProminent)
            }
        }
    }
}

struct BatchFormView: View {
    /// Nil creates a new batch.
    let batch: Batch?

    @Environment(\.modelContext) private var context
    @Environment(\.dismiss) private var dismiss
    @Environment(AppSettings.self) private var settings
    @State private var name: String
    @State private var fee: String
    @State private var year: String
    @State private var notes: String
    @State private var places = [PlaceField()]
    @State private var error: String?

    private struct PlaceField: Identifiable {
        let id = UUID()
        var name = ""
    }

    init(batch: Batch?) {
        self.batch = batch
        _name = State(initialValue: batch?.name ?? "")
        // Filled with plain digits and the local decimal mark, so it reads back correctly.
        let currency = AppSettings.storedCurrency
        let plain = Money.plain(batch?.feeMinor ?? 0, currency: currency)
            .replacingOccurrences(of: ".", with: Locale.current.decimalSeparator ?? ".")
        _fee = State(initialValue: (batch?.feeMinor ?? 0) > 0 ? plain : "")
        _year = State(initialValue: batch?.academicYear ?? String(Period.current.year))
        _notes = State(initialValue: batch?.notes ?? "")
    }

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    TextField("Batch name", text: $name).textInputAutocapitalization(.words)
                    TextField("Academic year", text: $year)
                } footer: {
                    Text("The academic year can be written your way, such as 2027 or 2026/2027.")
                }
                Section {
                    HStack {
                        Text("Monthly fee")
                        Spacer()
                        Text(settings.currency).foregroundStyle(.secondary)
                        TextField("0", text: $fee)
                            .keyboardType(.decimalPad)
                            .multilineTextAlignment(.trailing)
                            .frame(maxWidth: 120)
                            .accessibilityLabel("Monthly fee")
                    }
                } footer: {
                    Text("Ticking a student as paid records this amount. Changing it later does not alter past payments.")
                }
                if batch == nil {
                    Section("Class places") {
                        ForEach($places) { $place in
                            TextField("Place name", text: $place.name).textInputAutocapitalization(.words)
                        }
                        .onDelete { places.remove(atOffsets: $0) }
                        Button("Add another place", systemImage: "plus") { places.append(PlaceField()) }
                    }
                }
                Section("Notes") { TextField("Notes", text: $notes, axis: .vertical).lineLimit(2...6) }
            }
            .navigationTitle(batch == nil ? "New batch" : "Edit batch")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button(batch == nil ? "Create" : "Save", action: save)
                        .disabled(name.trimmed.isEmpty || year.trimmed.isEmpty || feeMinor == nil)
                }
            }
            .errorAlert($error)
        }
    }

    private var feeMinor: Int? { Money.parse(fee, currency: settings.currency) }

    private func save() {
        guard let feeMinor else { return }
        let saved = attempt($error) {
            let ledger = Ledger(context)
            if let batch {
                try ledger.editBatch(batch, name: name, academicYear: year, notes: notes, feeMinor: feeMinor)
            } else {
                try ledger.createBatch(name: name, academicYear: year, notes: notes, feeMinor: feeMinor,
                                       places: places.map(\.name))
            }
        }
        if saved { dismiss() }
    }
}
