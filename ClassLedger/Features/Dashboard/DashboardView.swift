import SwiftData
import SwiftUI

struct DashboardView: View {
    let period: Period
    @Binding var tab: AppTab

    @Environment(AppSettings.self) private var settings
    @Query private var students: [Student]
    @Query private var enrollments: [Enrollment]
    @Query private var batches: [Batch]
    @Query private var places: [ClassPlace]
    @Query private var payments: [Payment]
    @State private var sheet: QuickAction?
    @State private var showsReports = false

    enum QuickAction: String, Identifiable {
        case payment, student, batch
        var id: String { rawValue }
    }

    init(period: Period, tab: Binding<AppTab>) {
        self.period = period
        _tab = tab
        // Six months is enough for everything on this screen.
        let start = period.adding(-5).start
        let key = period.key
        _payments = Query(filter: #Predicate<Payment> { $0.paidAt >= start || $0.periodKey == key },
                          sort: \Payment.recordedAt, order: .reverse)
    }

    var body: some View {
        let report = PeriodReport(period: period, students: students, enrollments: enrollments,
                                  payments: payments, batches: batches, places: places)
        NavigationStack {
            ScrollView {
                VStack(spacing: 16) {
                    revenueCard(report)
                    studentCard(report)
                    quickActions
                    if settings.backupIsDue, !students.isEmpty { backupReminder }
                    recentActivity
                }
                .padding(.horizontal, 16)
                .padding(.bottom, 24)
            }
            .background(Color.canvas)
            .navigationTitle("Dashboard")
            .navigationDestination(isPresented: $showsReports) { ReportsView() }
            .navigationDestination(for: UUID.self) { PaymentDetailView(paymentID: $0) }
        }
        .sheet(item: $sheet) { action in
            switch action {
            case .payment: RecordPaymentView()
            case .student: StudentFormView(student: nil)
            case .batch: BatchFormView(batch: nil)
            }
        }
    }

    private func revenueCard(_ report: PeriodReport) -> some View {
        Card {
            VStack(alignment: .leading, spacing: 6) {
                Text("Collected in \(period.monthName)").font(.subheadline).foregroundStyle(.secondary)
                Text(Money.format(report.receivedMinor, currency: settings.currency))
                    .font(.system(.largeTitle, design: .rounded).weight(.semibold))
                    .monospacedDigit()
                    .minimumScaleFactor(0.5)
                    .lineLimit(1)
                MonthBars(months: (-5...0).map { offset in
                    let month = period.adding(offset)
                    let total = payments.filter { !$0.isReversed && month.contains($0.paidAt) }
                        .reduce(0) { $0 + $1.amountMinor }
                    return MonthBars.Month(period: month, amount: total)
                }, currency: settings.currency)
                .padding(.top, 12)
            }
        }
    }

    private func studentCard(_ report: PeriodReport) -> some View {
        let current = report.rows.filter { !$0.student.isArchived }
        let paid = current.filter(\.isPaid).count
        let unpaid = current.count - paid
        return Card {
            VStack(alignment: .leading, spacing: 14) {
                HStack(alignment: .top) {
                    figure("Students", students.filter { !$0.isArchived }.count, color: .primary)
                    Spacer()
                    figure("Paid", paid, color: .paid)
                    Spacer()
                    figure("Unpaid", unpaid, color: .due)
                }
                if !current.isEmpty {
                    ProgressView(value: Double(paid), total: Double(current.count))
                        .tint(.paid)
                        .accessibilityLabel("\(paid) of \(current.count) students have paid for \(period.monthName)")
                }
                Text("Payment status for \(period.title)").font(.footnote).foregroundStyle(.secondary)
            }
        }
    }

    private func figure(_ title: String, _ value: Int, color: Color) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(title).font(.subheadline).foregroundStyle(.secondary)
            Text(String(value))
                .font(.system(.title, design: .rounded).weight(.semibold))
                .monospacedDigit()
                .foregroundStyle(color)
        }
        .accessibilityElement(children: .combine)
    }

    private var quickActions: some View {
        LazyVGrid(columns: [GridItem(.flexible(), spacing: 12), GridItem(.flexible())], spacing: 12) {
            actionButton("Record payment", "plus.circle.fill") { sheet = .payment }
            actionButton("Add student", "person.badge.plus") { sheet = .student }
            actionButton("New batch", "rectangle.stack.badge.plus") { sheet = .batch }
            actionButton("Reports", "chart.bar.fill") { showsReports = true }
        }
    }

    private func actionButton(_ title: String, _ icon: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            VStack(alignment: .leading, spacing: 10) {
                Image(systemName: icon).font(.title3).foregroundStyle(Color.brand).frame(height: 26)
                Text(title).font(.subheadline.weight(.medium)).foregroundStyle(.primary)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(16)
            .background(Color.card, in: RoundedRectangle(cornerRadius: 18, style: .continuous))
        }
        .buttonStyle(.plain)
    }

    private var backupReminder: some View {
        Button { tab = .settings } label: {
            HStack(spacing: 12) {
                Image(systemName: "externaldrive.badge.timemachine").font(.title3).foregroundStyle(Color.due)
                VStack(alignment: .leading, spacing: 2) {
                    Text("Time for a backup").font(.subheadline.weight(.semibold)).foregroundStyle(.primary)
                    Text("Your records exist only on this iPhone. Open Settings, then Backup.")
                        .font(.footnote).foregroundStyle(.secondary)
                }
                Spacer(minLength: 0)
            }
            .padding(16)
            .background(Color.card, in: RoundedRectangle(cornerRadius: 18, style: .continuous))
        }
        .buttonStyle(.plain)
    }

    private var recentActivity: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("Recent payments").font(.headline).padding(.horizontal, 4)
            if payments.isEmpty {
                Card { Text("Payments you record will appear here.").font(.subheadline).foregroundStyle(.secondary) }
            } else {
                VStack(spacing: 0) {
                    let recent = Array(payments.prefix(6))
                    ForEach(recent) { payment in
                        NavigationLink(value: payment.id) { PaymentRow(payment: payment).padding(.vertical, 12) }
                            .buttonStyle(.plain)
                        if payment.id != recent.last?.id { Divider() }
                    }
                }
                .padding(.horizontal, 18)
                .background(Color.card, in: RoundedRectangle(cornerRadius: 20, style: .continuous))
            }
        }
    }
}

struct MonthBars: View {
    struct Month: Identifiable {
        let period: Period
        let amount: Int
        var id: Int { period.key }
    }

    let months: [Month]
    let currency: String

    var body: some View {
        let top = max(months.map(\.amount).max() ?? 0, 1)
        HStack(alignment: .bottom, spacing: 10) {
            ForEach(months) { month in
                VStack(spacing: 6) {
                    RoundedRectangle(cornerRadius: 5, style: .continuous)
                        .fill(month.id == months.last?.id ? Color.brand : Color.brand.opacity(0.28))
                        .frame(height: max(4, 64 * CGFloat(month.amount) / CGFloat(top)))
                    Text(month.period.shortMonthName).font(.caption2).foregroundStyle(.secondary)
                }
                .frame(maxWidth: .infinity)
                .accessibilityElement(children: .ignore)
                .accessibilityLabel("\(month.period.title), \(Money.format(month.amount, currency: currency))")
            }
        }
        .frame(height: 88, alignment: .bottom)
    }
}
