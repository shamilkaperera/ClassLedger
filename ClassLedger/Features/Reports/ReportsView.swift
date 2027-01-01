import SwiftData
import SwiftUI
import UniformTypeIdentifiers

struct ReportsView: View {
    @Environment(\.modelContext) private var context
    @Environment(AppSettings.self) private var settings
    @Query private var students: [Student]
    @Query private var enrollments: [Enrollment]
    @Query private var payments: [Payment]
    @Query private var batches: [Batch]
    @Query private var places: [ClassPlace]
    @State private var period = Period.current
    @State private var section = ReportSection.batches
    @State private var export: CSVFile?
    @State private var exportName = ""
    @State private var showsExporter = false
    @State private var error: String?

    enum ReportSection: String, CaseIterable, Identifiable {
        case batches = "Batches", unpaid = "Unpaid", paid = "Paid"
        var id: String { rawValue }
    }

    var body: some View {
        let report = PeriodReport(period: period, students: students, enrollments: enrollments,
                                  payments: payments, batches: batches, places: places)
        List {
            Section {
                PeriodStepper(period: $period)
                LabeledContent("Fees for \(period.monthName)") { amount(report.feesMinor) }
                LabeledContent("Received during \(period.monthName)") { amount(report.receivedMinor) }
                LabeledContent("Students paid") { Text("\(report.paid.count) of \(report.rows.count)").monospacedDigit() }
            } footer: {
                Text("\"Fees\" counts payments for this month, whenever they arrived. \"Received\" counts money that arrived in this month, including late and early payments.")
            }
            Section {
                Picker("Show", selection: $section) { ForEach(ReportSection.allCases) { Text($0.rawValue).tag($0) } }
                    .pickerStyle(.segmented)
                    .listRowBackground(Color.clear)
                    .listRowInsets(EdgeInsets())
            }
            switch section {
            case .batches: batchSections(report)
            case .unpaid: studentSection(report.unpaid, empty: "Everyone has paid for \(period.title).")
            case .paid: studentSection(report.paid, empty: "No payments for \(period.title) yet.")
            }
        }
        .navigationTitle("Reports")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                Menu {
                    Section("Export CSV for \(period.title)") {
                        Button("Payments") { share("Payments", ReportCSV.payments(payments.filter { $0.periodKey == period.key })) }
                        Button("Paid students") { share("Paid students", ReportCSV.students(report, rows: report.paid)) }
                        Button("Unpaid students") { share("Unpaid students", ReportCSV.students(report, rows: report.unpaid)) }
                        Button("Batch totals") { share("Batch totals", ReportCSV.batches(report, currency: settings.currency)) }
                    }
                    Section("All periods") {
                        Button("Full payment history") { share("All payments", ReportCSV.payments(payments), dated: false) }
                    }
                } label: {
                    Label("Export", systemImage: "square.and.arrow.up")
                }
            }
        }
        .fileExporter(isPresented: $showsExporter, document: export, contentType: .commaSeparatedText,
                      defaultFilename: exportName) { result in
            export = nil
            switch result {
            case .success: attempt($error) { try Ledger(context).log(.reportExported, exportName) }
            case .failure(let failure): error = failure.localizedDescription
            }
        }
        .errorAlert($error)
    }

    private func amount(_ minor: Int) -> some View {
        Text(Money.format(minor, currency: settings.currency)).fontWeight(.semibold).monospacedDigit().foregroundStyle(.primary)
    }

    @ViewBuilder private func batchSections(_ report: PeriodReport) -> some View {
        if report.batches.isEmpty {
            Section { Text("No students were enrolled in \(period.title).").foregroundStyle(.secondary) }
        }
        ForEach(report.batches) { batch in
            Section {
                totalRow(batch, isTotal: true)
                ForEach(batch.places) { totalRow($0, isTotal: false) }
            } header: {
                Text(batch.detail.isEmpty ? batch.name : "\(batch.name), \(batch.detail)")
            }
        }
    }

    private func totalRow(_ total: ClassTotal, isTotal: Bool) -> some View {
        HStack {
            VStack(alignment: .leading, spacing: 3) {
                Text(isTotal ? "All places" : total.name).fontWeight(isTotal ? .semibold : .regular)
                Text("\(total.paid) paid, \(total.unpaid) unpaid").font(.footnote).foregroundStyle(.secondary)
            }
            Spacer()
            Text(Money.format(total.collectedMinor, currency: settings.currency))
                .fontWeight(isTotal ? .semibold : .regular).monospacedDigit()
        }
        .accessibilityElement(children: .combine)
    }

    private func studentSection(_ rows: [StudentStatus], empty: String) -> some View {
        let names = ClassNames(batches: batches, places: places)
        return Section {
            if rows.isEmpty { Text(empty).foregroundStyle(.secondary) }
            ForEach(rows) { row in
                NavigationLink { StudentDetailView(studentID: row.student.id) } label: {
                    StudentRow(student: row.student, className: names.text(row.student), status: row.isPaid ? .paid : .unpaid)
                }
            }
        }
    }

    private func share(_ name: String, _ data: Data, dated: Bool = true) {
        exportName = "ClassLedger \(name)" + (dated ? " \(period.isoTitle)" : "")
        export = CSVFile(data: data)
        showsExporter = true
    }
}

struct CSVFile: FileDocument {
    static var readableContentTypes: [UTType] { [.commaSeparatedText] }
    let data: Data

    init(data: Data) { self.data = data }

    init(configuration: ReadConfiguration) throws { data = configuration.file.regularFileContents ?? Data() }

    func fileWrapper(configuration: WriteConfiguration) throws -> FileWrapper { FileWrapper(regularFileWithContents: data) }
}
