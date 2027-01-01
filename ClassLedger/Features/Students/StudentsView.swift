import SwiftData
import SwiftUI

struct StudentsView: View {
    let period: Period

    @Query(sort: \Student.fullName) private var students: [Student]
    @Query(sort: \Batch.name) private var batches: [Batch]
    @Query private var places: [ClassPlace]
    @Query private var payments: [Payment]
    @Query private var enrollments: [Enrollment]
    @State private var search = ""
    @State private var status = StatusFilter.all
    @State private var batchFilter: UUID?
    @State private var showsForm = false

    enum StatusFilter: String, CaseIterable, Identifiable {
        case all = "All active", paid = "Paid", unpaid = "Unpaid", archived = "Archived"
        var id: String { rawValue }
    }

    init(period: Period) {
        self.period = period
        let key = period.key
        _payments = Query(filter: #Predicate<Payment> { $0.periodKey == key && !$0.isReversed })
    }

    var body: some View {
        let paidIDs = Set(payments.map(\.studentID))
        let expectedIDs = Set(enrollments.filter { $0.covers(period) }.map(\.studentID))
        let shown = filtered(paidIDs: paidIDs, expectedIDs: expectedIDs)
        let names = ClassNames(batches: batches, places: places)
        NavigationStack {
            List {
                Section {
                    ForEach(shown) { student in
                        NavigationLink(value: student.id) {
                            StudentRow(student: student, className: names.text(student),
                                       status: pill(student, paidIDs: paidIDs, expectedIDs: expectedIDs))
                        }
                    }
                } header: {
                    if !shown.isEmpty {
                        Text("\(shown.count) \(shown.count == 1 ? "student" : "students"), \(period.title)")
                    }
                }
            }
            .overlay { if shown.isEmpty { emptyState } }
            .navigationTitle("Students")
            .navigationDestination(for: UUID.self) { StudentDetailView(studentID: $0) }
            .searchable(text: $search, prompt: "Name, phone or student ID")
            .toolbar {
                ToolbarItem(placement: .topBarLeading) { filterMenu }
                ToolbarItem(placement: .topBarTrailing) {
                    Button { showsForm = true } label: { Label("Add student", systemImage: "plus") }
                }
            }
        }
        .sheet(isPresented: $showsForm) { StudentFormView(student: nil) }
    }

    private var filterMenu: some View {
        let isFiltering = status != .all || batchFilter != nil
        return Menu {
            Picker("Status", selection: $status) {
                ForEach(StatusFilter.allCases) { Text($0.rawValue).tag($0) }
            }
            Picker("Batch", selection: $batchFilter) {
                Text("All batches").tag(UUID?.none)
                ForEach(batches.filter { !$0.isArchived }) { batch in
                    Text("\(batch.name), \(batch.academicYear)").tag(UUID?.some(batch.id))
                }
            }
            .pickerStyle(.menu)
            if isFiltering {
                Button("Clear filters", systemImage: "xmark") {
                    status = .all
                    batchFilter = nil
                }
            }
        } label: {
            Label("Filter", systemImage: isFiltering ? "line.3.horizontal.decrease.circle.fill" : "line.3.horizontal.decrease.circle")
        }
    }

    @ViewBuilder private var emptyState: some View {
        if !search.trimmed.isEmpty {
            ContentUnavailableView.search(text: search)
        } else if students.isEmpty {
            ContentUnavailableView {
                Label("No students yet", systemImage: "person.2")
            } description: {
                Text("Register your first student to start recording payments.")
            } actions: {
                Button("Add student") { showsForm = true }.buttonStyle(.borderedProminent)
            }
        } else {
            ContentUnavailableView("No students match", systemImage: "line.3.horizontal.decrease.circle",
                                   description: Text("Change or clear the filters."))
        }
    }

    private func filtered(paidIDs: Set<UUID>, expectedIDs: Set<UUID>) -> [Student] {
        students.filter { student in
            switch status {
            case .all: guard !student.isArchived else { return false }
            case .paid: guard !student.isArchived, paidIDs.contains(student.id) else { return false }
            case .unpaid:
                guard !student.isArchived, expectedIDs.contains(student.id), !paidIDs.contains(student.id) else { return false }
            case .archived: guard student.isArchived else { return false }
            }
            if let batchFilter, student.batchID != batchFilter { return false }
            return student.matches(search)
        }
    }

    private func pill(_ student: Student, paidIDs: Set<UUID>, expectedIDs: Set<UUID>) -> StatusPill.Status? {
        if student.isArchived { return .archived }
        if paidIDs.contains(student.id) { return .paid }
        return expectedIDs.contains(student.id) ? .unpaid : nil
    }
}

extension Student {
    func matches(_ query: String) -> Bool {
        StudentSearch.matches(query: query, name: fullName, code: code, phones: [phone, guardianPhone])
    }
}

/// Looks up class names once per screen instead of once per row.
struct ClassNames {
    private let batches: [UUID: Batch]
    private let places: [UUID: ClassPlace]

    init(batches: [Batch], places: [ClassPlace]) {
        self.batches = Dictionary(batches.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
        self.places = Dictionary(places.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
    }

    func text(_ student: Student) -> String {
        guard let batch = student.batchID.flatMap({ batches[$0] }) else { return "Unassigned" }
        guard let place = student.placeID.flatMap({ places[$0] }) else { return batch.name }
        return "\(batch.name), \(place.name)"
    }
}

struct StudentRow: View {
    let student: Student
    let className: String
    var status: StatusPill.Status?

    var body: some View {
        HStack(spacing: 12) {
            VStack(alignment: .leading, spacing: 3) {
                Text(student.fullName).font(.body.weight(.medium))
                Text(student.code).font(.footnote.monospacedDigit()).foregroundStyle(.secondary)
                Text(className).font(.footnote).foregroundStyle(.secondary)
            }
            Spacer(minLength: 8)
            if let status { StatusPill(status: status) }
        }
        .padding(.vertical, 2)
        .accessibilityElement(children: .combine)
    }
}
