import Foundation

enum LedgerError: LocalizedError, Equatable {
    case emptyName(String)
    case invalidPhone
    case duplicateBatch
    case duplicatePlace
    case notFound(String)
    case placeHasStudents(Int)
    case batchArchived
    case studentArchived
    case nothingToTransfer
    case invalidAmount
    case noClass(String)
    case noFee(String)
    case invalidPeriod
    case futurePaymentDate
    case alreadyPaid(period: String, reference: String)
    case alreadyReversed
    case reasonTooShort
    case randomUnavailable
    case referenceUnavailable
    case currencyLocked
    case saveFailed
    case readFailed

    var errorDescription: String? {
        switch self {
        case .emptyName(let field): return "Enter a \(field)."
        case .invalidPhone: return "Enter a phone number with 7 to 15 digits, or leave it empty."
        case .duplicateBatch: return "There is already an active batch with this name and academic year."
        case .duplicatePlace: return "This batch already has a class place with this name."
        case .notFound(let item): return "This \(item) could not be found."
        case .placeHasStudents(let count):
            return "\(count == 1 ? "1 student is" : "\(count) students are") still in this place. Transfer them first, then archive it."
        case .batchArchived: return "This batch is archived. Restore it before adding students or places."
        case .studentArchived: return "This student is archived. Restore the student first."
        case .nothingToTransfer: return "These students are already in that batch and place."
        case .invalidAmount: return "Enter an amount greater than zero."
        case .noClass(let student): return "\(student) is not in a batch yet. Add the student to a batch first, so the app knows the fee."
        case .noFee(let batch): return "Set the monthly fee for \(batch) first. You only need to do this once."
        case .invalidPeriod: return "Choose a valid payment period."
        case .futurePaymentDate: return "The payment date can't be in the future."
        case .alreadyPaid(let period, let reference):
            return "\(period) is already paid for this student (reference \(reference)). Reverse that payment first if it was wrong."
        case .alreadyReversed: return "This payment has already been reversed."
        case .reasonTooShort: return "Enter a reason of at least 5 characters."
        case .randomUnavailable, .referenceUnavailable:
            return "A payment reference could not be created. Nothing was saved. Try again."
        case .currencyLocked: return "The currency can't be changed after payments have been recorded."
        case .saveFailed: return "The change could not be saved, so nothing was changed. Check that your iPhone has free storage and try again."
        case .readFailed: return "The records could not be read. Close the app and try again."
        }
    }
}
