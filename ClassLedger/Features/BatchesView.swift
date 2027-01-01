import SwiftData
import SwiftUI

struct BatchesView: View {
    /// Shows one class on the Students screen.
    let onOpen: (ClassFilter) -> Void

    @Query(sort: \Batch.name) private var batches: [Batch]
    @Query(sort: \ClassPlace.name) private var places: [ClassPlace]
    @Query private var students: [Student]
    @State private var showsForm = false
    @State private var edited: Batch?

    var body: some View {
        NavigationStack {
            List {
                ForEach(batches) { batch in
                    Section {
                        Button { edited = batch } label: {
                            HStack {
                                Text(batch.name).font(.title3.weight(.semibold))
                                Spacer()
                                Text("Edit").font(.subheadline).foregroundStyle(Color.brand)
                            }
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                        .accessibilityLabel("Edit \(batch.name)")
                        ForEach(places.filter { $0.batchID == batch.id }) { place in
                            Button { onOpen(ClassFilter(batchID: batch.id, placeID: place.id)) } label: { row(place) }
                                .buttonStyle(.plain)
                        }
                    }
                }
            }
            .overlay {
                if batches.isEmpty {
                    ContentUnavailableView {
                        Label("No batches yet", systemImage: "rectangle.stack")
                    } description: {
                        Text("For example, 2027 Theory with the places Panala, Kuliyapitiya and Narammala.")
                    } actions: {
                        Button("New batch") { showsForm = true }.buttonStyle(.borderedProminent)
                    }
                }
            }
            .navigationTitle("Batches")
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) { Button("Add batch", systemImage: "plus") { showsForm = true } }
            }
        }
        .sheet(isPresented: $showsForm) { BatchFormView(batch: nil, places: []) }
        .sheet(item: $edited) { batch in BatchFormView(batch: batch, places: places.filter { $0.batchID == batch.id }) }
    }

    private func row(_ place: ClassPlace) -> some View {
        let count = students.filter { $0.placeID == place.id }.count
        return HStack {
            Text(place.name)
            Spacer()
            Text("\(count) \(count == 1 ? "student" : "students")").font(.subheadline).foregroundStyle(.secondary)
            Image(systemName: "chevron.right").font(.footnote.weight(.semibold)).foregroundStyle(.tertiary)
        }
        .contentShape(Rectangle())
    }
}

struct BatchFormView: View {
    /// Nil creates a new batch.
    let batch: Batch?

    @Environment(\.modelContext) private var context
    @Environment(\.dismiss) private var dismiss
    @State private var name: String
    @State private var places: [PlaceDraft]
    @State private var asksToDelete = false
    @State private var error: String?

    init(batch: Batch?, places: [ClassPlace]) {
        self.batch = batch
        _name = State(initialValue: batch?.name ?? "")
        _places = State(initialValue: places.isEmpty ? [PlaceDraft()] : places.map { PlaceDraft(id: $0.id, name: $0.name) })
    }

    var body: some View {
        NavigationStack {
            Form {
                Section("Batch") { TextField("Batch name", text: $name).textInputAutocapitalization(.words) }
                Section("Class places") {
                    ForEach($places) { $place in
                        HStack {
                            TextField("Place name", text: $place.name).textInputAutocapitalization(.words)
                            if places.count > 1 {
                                Button { places.removeAll { $0.id == place.id } } label: {
                                    Image(systemName: "minus.circle").foregroundStyle(Color.unpaid)
                                }
                                .buttonStyle(.borderless)
                                .accessibilityLabel("Remove \(place.name)")
                            }
                        }
                    }
                    Button("Add place", systemImage: "plus") { places.append(PlaceDraft()) }
                }
                if batch != nil {
                    Section { Button("Delete batch", role: .destructive) { asksToDelete = true } }
                }
            }
            .navigationTitle(batch == nil ? "New batch" : "Edit batch")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Save", action: save)
                        .disabled(name.trimmed.isEmpty || places.allSatisfy { $0.name.trimmed.isEmpty })
                }
            }
            .alert("Delete \(batch?.name ?? "")?", isPresented: $asksToDelete) {
                Button("Delete", role: .destructive, action: delete)
                Button("Cancel", role: .cancel) {}
            } message: {
                Text("A batch can be deleted only when it has no students.")
            }
            .errorAlert($error)
        }
    }

    private func save() {
        if attempt($error, { try Ledger(context).saveBatch(batch, name: name, places: places) }) { dismiss() }
    }

    private func delete() {
        guard let batch else { return }
        if attempt($error, { try Ledger(context).deleteBatch(batch) }) { dismiss() }
    }
}
