import Foundation

struct ElectricityPrice {
    let eurosPerKWh: Double

    // December 2026 household benchmark, cents/kWh before 20% VAT.
    // TIWAG energy + TINETZ supply network and losses + renewable contributions + electricity tax.
    static let aschau = Self(eurosPerKWh: (9.80 + 6.81 + 0.293 + 0.583 + 0.037 + 0.1) * 1.20 / 100)

    static func configured(_ override: String) -> Self? {
        let text = override.trimmingCharacters(in: .whitespacesAndNewlines)
        if text.isEmpty { return .aschau }
        guard let rate = Double(text.replacingOccurrences(of: ",", with: ".")), rate.isFinite, rate >= 0 else { return nil }
        return Self(eurosPerKWh: rate)
    }

    func euros(forWh wh: Double) -> Double { wh / 1000 * eurosPerKWh }

    func estimate(forWh wh: Double) -> String {
        let euros = euros(forWh: wh)
        if euros > 0 && euros < 1 {
            return "≈ " + (euros * 100).formatted(.number.precision(.significantDigits(1...2))) + " ct"
        }
        return "≈ " + euros.formatted(.currency(code: "EUR"))
    }
}
