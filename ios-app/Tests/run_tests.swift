import Foundation

@main
struct TestRunner {
    static func assertEqual<T: Equatable>(_ actual: T, _ expected: T, _ msg: String) {
        if actual != expected {
            fputs("FAIL: \(msg) | expected: \(expected), got: \(actual)\n", stderr)
            exit(1)
        }
    }

    static func assertTrue(_ cond: Bool, _ msg: String) {
        if !cond {
            fputs("FAIL: \(msg)\n", stderr)
            exit(1)
        }
    }

    static func main() {
        let parser = LocalExpenseParser(currency: LedgerCurrency.generic)
        assertEqual(LocalExpenseParser(currency: "MOP").parse("早餐30澳門元").amount, 30, "Patacas in local ledger")
        assertEqual(LocalExpenseParser(currency: "USD").parse("咖啡USD4.50").amount, 4.5, "USD prefix")
        assertEqual(LocalExpenseParser(currency: "USD").parse("午餐50美元").amount, 50, "USD suffix")

        // 1. Single Cantonese expense
        let p1 = parser.parse("記錄：買左一杯奶茶30紋")
        assertEqual(p1.amount, 30.0, "Single milk tea amount")
        assertEqual(p1.category, "餐飲", "Milk tea category")

        // 2. Multi-item with single '同'
        let p2 = parser.parseMultiple("買一杯奶茶30蚊同搭的士85蚊")
        assertEqual(p2.count, 2, "Split with single '同'")
        assertEqual(p2[0].amount, 30.0, "First item 30")
        assertEqual(p2[1].amount, 85.0, "Second item 85")
        assertEqual(p2[1].category, "交通", "Taxi category")

        // 3. Connector-free grocery split
        let p3 = parser.parseMultiple("豬肉48蚊菜心15蚊豆腐8蚊")
        assertEqual(p3.count, 3, "Connector-free 3-item split")
        assertEqual(p3[0].amount, 48.0, "Pork 48")
        assertEqual(p3[1].amount, 15.0, "Veggie 15")
        assertEqual(p3[2].amount, 8.0, "Tofu 8")

        // 4. AA division
        let p4 = parser.parse("食壽司450蚊AA三人")
        assertEqual(p4.amount, 150.0, "AA 450 / 3 = 150")

        // 5. Foreign currency (JPY)
        let p5 = parser.parse("拉麵1000円")
        assertTrue(p5.amount > 40 && p5.amount < 70, "JPY 1000 converted to HKD")

        // 6. Tag & Payment method
        let p6 = parser.parse("八達通搭的士85蚊報銷")
        assertEqual(p6.tag, "報銷", "Reimburse tag")
        assertEqual(p6.paymentMethod, "八達通", "Octopus payment")

        // 7. Multiplication & "一共" guard
        let p7 = parser.parse("買咗兩斤豬肉每斤40蚊")
        assertEqual(p7.amount, 80.0, "2 * 40 = 80")
        let p8 = parser.parse("買咗三杯奶茶一共90蚊")
        assertEqual(p8.amount, 90.0, "Total word '一共' should not multiply")

        // 8. Spoken self-correction
        let p9 = parser.parse("食飯800蚊，唔係，係850蚊")
        assertEqual(p9.amount, 850.0, "Self-correction 800 -> 850")

        // 9. Question & Undo intent detection
        assertTrue(OfflineFinanceQA.isQuestion("查詢最貴係邊筆"), "Detect '查詢最貴係邊筆' as question")
        assertTrue(OfflineFinanceQA.isQuestion("今日最貴係邊筆"), "Detect '今日最貴係邊筆' as question")
        assertTrue(OfflineFinanceQA.isQuestion("我今個月飲奶茶洗咗幾多錢"), "Detect milk tea query")
        assertTrue(!OfflineFinanceQA.isQuestion("買一杯奶茶30蚊"), "Do not misclassify expense as question")
        assertTrue(OfflineFinanceQA.isUndoCommand("取消上一筆"), "Detect undo command")

        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "Asia/Macau")!
        let midnight = calendar.date(from: DateComponents(year: 2026, month: 12, day: 12))!
        let previous = midnight.addingTimeInterval(-1)
        let entries = [(32, midnight), (43, midnight), (73, previous), (32, previous), (48, previous)].map {
            ExpenseItem(amount: Double($0.0), title: "Sample", createdAt: $0.1)
        }
        let today = entries.entries(on: midnight, calendar: calendar)
        let yesterday = entries.entries(on: previous, calendar: calendar)
        assertEqual(today.count, 2, "Two entries on Dec 12")
        assertEqual(today.spendingTotal, 75, "Dec 12 spending")
        assertEqual(yesterday.count, 3, "Three entries on Dec 11")
        assertEqual(yesterday.spendingTotal, 153, "Dec 11 spending")
        assertEqual(entries.spendingTotal, 228, "Combined spending")
        let rent = RecurringExpense(title: "Rent", amount: 16000)
        let payment = ExpenseItem(amount: 16000, title: "Rent", source: "recurring:" + rent.id.uuidString, createdAt: midnight)
        let plan = MonthlyAllocation(income: 30000, saving: 8000, percentage: false,
            bills: [rent], entries: entries + [payment], date: midnight, calendar: calendar)
        assertEqual(plan.limit, 6000, "Reserve bills and savings")
        assertEqual(plan.spent, 228, "Fixed payment must not consume day-to-day budget")
        assertEqual(plan.daysLeft, 20, "Include selected day")
        assertEqual(plan.daily, 5847.0 / 20, "Daily allowance after yesterday")
        let forecast = MonthlyAllocation(income: 30000, saving: 50, percentage: true,
            bills: [rent], entries: entries, date: midnight, calendar: calendar)
        assertEqual(forecast.limit, 7000, "Save half of post-bill income before bill falls due")
        let deficit = MonthlyAllocation(income: 10000, saving: 500, percentage: false,
            bills: [rent], entries: [], date: midnight, calendar: calendar)
        assertEqual(deficit.available, -6500, "Expose shortfall")
        assertEqual(deficit.daily, 0, "No new spending allowance when in deficit")
        print("ALL_AUTOMATED_TESTS_PASSED")
    }
}
