import SwiftData
import SwiftUI

struct StudentsView: View {
    @Binding var filter: ClassFilter

    @Query(sort: \Student.fullName) private var students: [Student]
    @Query(sort: \Batch.name) private var batches: [Batch]
    @Query(sort: \ClassPlace.name) private var places: [ClassPlace]
    @Query(sort: \PayPeriod.startedAt, order: .reverse) private var periods: [PayPeriod]
    @Query private var payments: [Payment]
    @State private var search = ""
    @State private var showsForm = false
    @State private var showsBatchForm = false
    @State private var receipt: Payment?

    var body: some View {
        let inClass = students.filter {
            (filter.batchID == nil || $0.batchID == filter.batchID) && (filter.placeID == nil || $0.placeID == filter.placeID)
        }
        let shown = inClass.filter { $0.matches(search) }
        let paid = PaidStudents(period: periods.first, payments: payments)
        let names = ClassNames(batches: batches, places: places)
        NavigationStack {
            List {
                if !batches.isEmpty, !students.isEmpty {
                    filters.listRowInsets(EdgeInsets()).listRowBackground(Color.clear)
                }
                if !shown.isEmpty, let period = periods.first {
                    Section {
                        ForEach(shown) { student in
                            StudentRow(student: student, className: names.text(student), period: period,
                                       payment: paid[student.id], receipt: $receipt)
                        }
                    } header: {
                        Text("\(period.name), \(inClass.filter { paid[$0.id] != nil }.count) of \(inClass.count) paid")
                    }
                }
            }
            .overlay { if shown.isEmpty { emptyState } }
            .navigationTitle("Students")
            .navigationDestination(for: UUID.self) { StudentDetailView(studentID: $0) }
            .searchable(text: $search, prompt: "Search by name")
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button("Add student", systemImage: "plus") { showsForm = true }.disabled(batches.isEmpty)
                }
            }
        }
        .sheet(isPresented: $showsForm) { StudentFormView(student: nil, filter: filter) }
        .sheet(isPresented: $showsBatchForm) { BatchFormView(batch: nil, places: []) }
        .sheet(item: $receipt) { ReceiptView(payment: $0) }
    }

    private var filters: some View {
        HStack(spacing: 10) {
            FilterMenu(title: "All batches", options: batches.map { ($0.id, $0.name) }, selection: Binding(
                get: { filter.batchID }, set: { filter = ClassFilter(batchID: $0, placeID: nil) }
            ))
            // Choosing a place also needs to know the batch, as two batches can share a place name.
            if let batchID = filter.batchID {
                FilterMenu(title: "All places", options: places.filter { $0.batchID == batchID }.map { ($0.id, $0.name) },
                           selection: $filter.placeID)
            }
            Spacer(minLength: 0)
        }
    }

    @ViewBuilder private var emptyState: some View {
        if batches.isEmpty {
            ContentUnavailableView {
                Label("Create your first batch", systemImage: "rectangle.stack")
            } description: {
                Text("Add a batch and its class places. Then you can add students.")
            } actions: {
                Button("New batch") { showsBatchForm = true }.buttonStyle(.borderedProminent)
            }
        } else if students.isEmpty {
            ContentUnavailableView {
                Label("No students yet", systemImage: "person.2")
            } description: {
                Text("Add your first student to this list.")
            } actions: {
                Button("New student") { showsForm = true }.buttonStyle(.borderedProminent)
            }
        } else if !search.trimmed.isEmpty {
            ContentUnavailableView.search(text: search)
        } else {
            ContentUnavailableView("No students in this class", systemImage: "person.2")
        }
    }
}

extension Student {
    func matches(_ query: String) -> Bool {
        StudentSearch.matches(query: query, name: fullName, code: code, phone: phone)
    }
}

/// Who has paid in one period. Looked up once per screen instead of once per row.
struct PaidStudents {
    private let payments: [UUID: Payment]

    init(period: PayPeriod?, payments: [Payment]) {
        let active = payments.filter { $0.periodID == period?.id && $0.undoneAt == nil }
        self.payments = Dictionary(active.map { ($0.studentID, $0) }, uniquingKeysWith: { first, _ in first })
    }

    subscript(_ studentID: UUID) -> Payment? { payments[studentID] }
}

struct ClassNames {
    private let batches: [UUID: String]
    private let places: [UUID: String]

    init(batches: [Batch], places: [ClassPlace]) {
        self.batches = Dictionary(batches.map { ($0.id, $0.name) }, uniquingKeysWith: { first, _ in first })
        self.places = Dictionary(places.map { ($0.id, $0.name) }, uniquingKeysWith: { first, _ in first })
    }

    func text(_ student: Student) -> String {
        "\(batches[student.batchID] ?? ""), \(places[student.placeID] ?? "")"
    }
}

private struct FilterMenu: View {
    let title: String
    let options: [(id: UUID, name: String)]
    @Binding var selection: UUID?

    var body: some View {
        Menu {
            Picker(title, selection: $selection) {
                Text(title).tag(UUID?.none)
                ForEach(options, id: \.id) { Text($0.name).tag(UUID?.some($0.id)) }
            }
        } label: {
            HStack(spacing: 6) {
                Text(options.first { $0.id == selection }?.name ?? title).lineLimit(1)
                Image(systemName: "chevron.down").font(.caption2.weight(.bold))
            }
            .font(.subheadline.weight(.medium))
            .foregroundStyle(selection == nil ? Color.primary : Color.white)
            .padding(.horizontal, 14)
            .padding(.vertical, 9)
            .background(selection == nil ? Color.card : Color.brand, in: Capsule())
        }
        // Keeps the two menus in this list row independent of each other.
        .buttonStyle(.borderless)
    }
}

/// The circle marks the payment; the rest of the row opens the student.
struct StudentRow: View {
    let student: Student
    let className: String
    let period: PayPeriod
    let payment: Payment?
    @Binding var receipt: Payment?

    @Environment(\.modelContext) private var context
    @State private var error: String?

    var body: some View {
        HStack(spacing: 6) {
            Button(action: tapCircle) {
                Image(systemName: payment == nil ? "circle" : "checkmark.circle.fill")
                    .font(.system(size: 28, weight: .light))
                    .foregroundStyle(payment == nil ? Color.unpaid : Color.paid)
                    .frame(width: 44, height: 48)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.borderless)
            .accessibilityLabel(payment == nil ? "Mark \(student.fullName) as paid" : "Show receipt for \(student.fullName)")
            NavigationLink(value: student.id) {
                HStack(spacing: 8) {
                    VStack(alignment: .leading, spacing: 3) {
                        Text(student.fullName).font(.body.weight(.medium)).lineLimit(2)
                        Text(className).font(.footnote).foregroundStyle(.secondary).lineLimit(1)
                    }
                    Spacer(minLength: 4)
                    StatusBadge(isPaid: payment != nil)
                }
            }
        }
        .errorAlert($error)
    }

    private func tapCircle() {
        if let payment {
            receipt = payment
        } else {
            attempt($error) { receipt = try Ledger(context).markPaid(student, in: period) }
        }
    }
}
