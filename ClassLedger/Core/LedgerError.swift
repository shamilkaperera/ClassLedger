import Foundation

enum LedgerError: LocalizedError, Equatable {
    case emptyName(String)
    case invalidPhone
    case duplicateBatch
    case duplicatePlace
    case noPlaces
    case chooseClass
    case batchHasStudents(Int)
    case placeHasStudents(String)
    case duplicatePeriod
    case periodInUse
    case alreadyPaid
    case notPaid
    case randomUnavailable
    case saveFailed
    case readFailed

    var errorDescription: String? {
        switch self {
        case .emptyName(let field): return "Enter a \(field)."
        case .invalidPhone: return "Enter a phone number with 7 to 15 digits, or leave it empty."
        case .duplicateBatch: return "There is already a batch with this name."
        case .duplicatePlace: return "Each class place in a batch needs a different name."
        case .noPlaces: return "Add at least one class place."
        case .chooseClass: return "Choose a batch and a class place."
        case .batchHasStudents(let count):
            return "This batch still has \(count) \(count == 1 ? "student" : "students"). Move or delete them first."
        case .placeHasStudents(let place): return "\(place) still has students. Move or delete them first."
        case .duplicatePeriod: return "There is already a payment period with this name."
        case .periodInUse: return "This period already has payments, so it can't be removed."
        case .alreadyPaid: return "This student is already marked as paid for this period."
        case .notPaid: return "This payment has already been undone."
        case .randomUnavailable: return "A receipt code could not be created. Nothing was saved. Try again."
        case .saveFailed: return "The change could not be saved, so nothing was changed. Check that your iPhone has free storage and try again."
        case .readFailed: return "The records could not be read. Close the app and try again."
        }
    }
}
