import Foundation

struct PayoffDebt: Equatable {
    let name: String
    let balance: Double
    let apr: Double       // yearly rate, 0.2499 = 24.99%
    let payment: Double   // per month
}

struct PayoffResult {
    let order: [String]               // the order debts are attacked in
    let owed: Double
    let monthsPlan: Int?              // nil = more than 20 years
    let monthsPace: Int?              // nil = a payment does not even cover its interest
    let interestPlan: Double
    let interestPace: Double
    let planBalances: [Double]        // total owed today, then after each month
    let paceBalances: [Double]
    let clearedMonth: [String: Int]   // with the plan: the month each debt is cleared
    let tooLow: [String]              // debts whose payment does not cover the interest

    var monthsSooner: Int? {
        guard let p = monthsPlan, let q = monthsPace else { return nil }
        return q - p
    }

    var interestSaved: Double? {
        guard monthsPlan != nil, monthsPace != nil else { return nil }
        return max(0, interestPace - interestPlan)
    }
}

/// The same payoff arithmetic as the spreadsheet's simulator. "Today's pace" means every debt keeps its own
/// payment and nothing rolls over; the plan adds the extra to the first debt in line and rolls each cleared
/// debt's payment onto the next one.
enum Payoff {
    static let limit = 240

    /// Number of payments needed to clear a balance, or nil when the payment never gets there.
    static func nper(rate: Double, payment: Double, balance: Double) -> Double? {
        if balance <= 0 { return 0 }
        if rate <= 0 { return payment > 0 ? balance / payment : nil }
        guard payment > balance * rate else { return nil }
        return -log(1 - balance * rate / payment) / log(1 + rate)
    }

    static func simulate(_ all: [PayoffDebt], extra: Double, smallestFirst: Bool) -> PayoffResult {
        let active = all.filter { $0.balance > 0 }
        let indexed = Array(active.enumerated())
        let sorted = indexed.sorted { x, y in
            if smallestFirst {
                if x.element.balance != y.element.balance { return x.element.balance < y.element.balance }
            } else if x.element.apr != y.element.apr {
                return x.element.apr > y.element.apr
            }
            return x.offset < y.offset
        }
        let debts = sorted.map { $0.element }
        let owed = debts.reduce(0) { $0 + $1.balance }
        let budget = debts.reduce(0) { $0 + $1.payment } + max(0, extra)

        // With the plan.
        var left = debts.map { $0.balance }
        var paid = 0.0
        var monthsPlan: Int? = nil
        var planBalances = [owed]
        var cleared: [String: Int] = [:]
        if !debts.isEmpty {
            for t in 1...limit {
                var grown: [Double] = []
                var minimum: [Double] = []
                for k in debts.indices {
                    let b = left[k] * (1 + debts[k].apr / 12)
                    grown.append(b)
                    minimum.append(min(b, debts[k].payment))
                }
                let pool = max(0, budget - minimum.reduce(0, +))
                var used = 0.0
                for k in debts.indices {
                    let x = min(grown[k] - minimum[k], max(0, pool - used))
                    used += x
                    left[k] = grown[k] - minimum[k] - x
                    paid += minimum[k] + x
                    if left[k] <= 0.005 && cleared[debts[k].name] == nil { cleared[debts[k].name] = t }
                }
                let total = left.reduce(0, +)
                planBalances.append(max(0, total))
                if total <= 0.005 {
                    monthsPlan = t
                    break
                }
            }
        } else {
            monthsPlan = 0
        }

        // At today's pace.
        var tooLow: [String] = []
        var interestPace = 0.0
        var longest = 0
        for d in debts {
            if let n = nper(rate: d.apr / 12, payment: d.payment, balance: d.balance) {
                interestPace += n * d.payment - d.balance
                longest = max(longest, Int((n - 0.000000001).rounded(.up)))
            } else {
                tooLow.append(d.name)
            }
        }
        var paceLeft = debts.map { $0.balance }
        var paceBalances = [owed]
        if !debts.isEmpty {
            for _ in 1...limit {
                for k in debts.indices {
                    let b = paceLeft[k] * (1 + debts[k].apr / 12)
                    paceLeft[k] = b - min(b, debts[k].payment)
                }
                let total = paceLeft.reduce(0, +)
                paceBalances.append(max(0, total))
                if total <= 0.005 { break }
            }
        }

        return PayoffResult(order: debts.map { $0.name }, owed: owed, monthsPlan: monthsPlan,
                            monthsPace: tooLow.isEmpty ? longest : nil,
                            interestPlan: monthsPlan == nil ? 0 : max(0, paid - owed), interestPace: interestPace,
                            planBalances: planBalances, paceBalances: paceBalances, clearedMonth: cleared, tooLow: tooLow)
    }
}
