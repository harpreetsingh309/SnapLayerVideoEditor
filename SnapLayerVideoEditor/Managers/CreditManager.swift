import Foundation
import Observation

@Observable
final class CreditManager {
    private enum Keys {
        static let remainingCredits = "snaplayer.remainingCredits"
        static let lastResetDate = "snaplayer.lastResetDate"
        static let unlimitedPro = "snaplayer.unlimitedPro"
    }

    private let defaults: UserDefaults
    private let dailyAllowance = 3

    var remainingCredits: Int {
        didSet { defaults.set(remainingCredits, forKey: Keys.remainingCredits) }
    }

    var lastResetDate: Date {
        didSet { defaults.set(lastResetDate, forKey: Keys.lastResetDate) }
    }

    var hasUnlimitedPro: Bool {
        didSet { defaults.set(hasUnlimitedPro, forKey: Keys.unlimitedPro) }
    }

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        let storedCredits = defaults.object(forKey: Keys.remainingCredits) as? Int
        self.remainingCredits = storedCredits ?? 3
        self.lastResetDate = defaults.object(forKey: Keys.lastResetDate) as? Date ?? Date()
        self.hasUnlimitedPro = defaults.bool(forKey: Keys.unlimitedPro)
        checkAndResetCredits()
    }

    func checkAndResetCredits() {
        let calendar = Calendar.current
        if !calendar.isDate(lastResetDate, inSameDayAs: Date()) {
            remainingCredits = dailyAllowance
            lastResetDate = Date()
        }
    }

    @discardableResult
    func consumeCredit() -> Bool {
        checkAndResetCredits()
        if hasUnlimitedPro { return true }
        guard remainingCredits > 0 else { return false }
        remainingCredits -= 1
        return true
    }

    /// True when an export may proceed (does not debit).
    func hasAvailableCredit() -> Bool {
        checkAndResetCredits()
        return hasUnlimitedPro || remainingCredits > 0
    }

    /// Restore one credit after a failed/cancelled export that already consumed.
    func refundCredit() {
        checkAndResetCredits()
        if hasUnlimitedPro { return }
        remainingCredits += 1
    }

    func addCredits(_ amount: Int) {
        checkAndResetCredits()
        remainingCredits += amount
    }

    func grantUnlimitedPro() {
        hasUnlimitedPro = true
    }

    var creditsLabel: String {
        if hasUnlimitedPro {
            return "Unlimited Exports"
        }
        return "\(remainingCredits)/\(dailyAllowance) Free Exports Today"
    }
}
