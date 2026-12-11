import Foundation

/// 100% Offline, 0.01s Cantonese/Chinese financial Q&A engine.
/// Works with zero server and zero API costs.
enum OfflineFinanceQA {
    static func answer(
        question: String,
        allExpenses: [ExpenseItem],
        monthlyBudget: Double,
        currency: String
    ) -> String {
        let q = question.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        let cal = Calendar.current
        let now = Date.now

        let monthItems = allExpenses.filter { cal.isDate($0.createdAt, equalTo: now, toGranularity: .month) }
        let monthSpend = monthItems.filter { !$0.isIncome }
        let monthIncome = monthItems.filter { $0.isIncome }
        let totalSpend = monthSpend.reduce(0) { $0 + $1.amount }
        let totalIncome = monthIncome.reduce(0) { $0 + $1.amount }

        // 1. Today's spending
        if q.contains("今日") || q.contains("今天") {
            let todayItems = monthSpend.filter { cal.isDateInToday($0.createdAt) }
            let sum = todayItems.reduce(0) { $0 + $1.amount }
            if todayItems.isEmpty {
                return "今日暫時未有消費紀錄，慳得好好！"
            }
            let top = todayItems.prefix(3).map { "\($0.title) \(currency)\(fmt($0.amount))" }.joined(separator: "、")
            return "今日共消費 \(currency)\(fmt(sum))（\(todayItems.count) 筆），包括：\(top)。"
        }

        // 2. This week's spending
        if q.contains("星期") || q.contains("本週") || q.contains("本周") {
            let weekItems = allExpenses.filter { !$0.isIncome && cal.isDate($0.createdAt, equalTo: now, toGranularity: .weekOfYear) }
            let sum = weekItems.reduce(0) { $0 + $1.amount }
            return "今個星期共消費 \(currency)\(fmt(sum))（\(weekItems.count) 筆）。"
        }

        // 3. Tag queries (報銷 / 家庭)
        if q.contains("報銷") || q.contains("报销") || q.contains("claim") {
            let items = monthSpend.filter { $0.tag == "報銷" }
            let sum = items.reduce(0) { $0 + $1.amount }
            return "今個月「報銷」標籤共有 \(items.count) 筆，合共 \(currency)\(fmt(sum))。你可以喺「設定」一鍵匯出報銷 CSV！"
        }
        if q.contains("家庭") || q.contains("屋企") || q.contains("買餸") {
            let items = monthSpend.filter { $0.tag == "家庭" }
            let sum = items.reduce(0) { $0 + $1.amount }
            return "今個月「家庭」開支共有 \(items.count) 筆，合共 \(currency)\(fmt(sum))。"
        }

        // 4. Income / Net balance
        if q.contains("收入") || q.contains("出糧") || q.contains("結餘") {
            let net = totalIncome - totalSpend
            let netStr = net >= 0 ? "+\(currency)\(fmt(net))" : "-\(currency)\(fmt(abs(net)))"
            return "今個月總收入 \(currency)\(fmt(totalIncome))，總支出 \(currency)\(fmt(totalSpend))，淨結餘 \(netStr)。"
        }

        // 5. Last month comparison
        if q.contains("上個月") || q.contains("上月") || q.contains("對比") {
            let prevDate = cal.date(byAdding: .month, value: -1, to: now) ?? now
            let prevSpend = allExpenses
                .filter { !$0.isIncome && cal.isDate($0.createdAt, equalTo: prevDate, toGranularity: .month) }
                .reduce(0) { $0 + $1.amount }
            if prevSpend == 0 {
                return "上個月暫時冇紀錄，今個月至今消費 \(currency)\(fmt(totalSpend))。"
            }
            let diff = totalSpend - prevSpend
            if diff > 0 {
                return "今個月消費 \(currency)\(fmt(totalSpend))，比上個月（\(currency)\(fmt(prevSpend))）多咗 \(currency)\(fmt(diff))。"
            } else {
                return "今個月消費 \(currency)\(fmt(totalSpend))，比上個月（\(currency)\(fmt(prevSpend))）慳咗 \(currency)\(fmt(abs(diff)))！"
            }
        }

        // 6. Top category / saving advice
        if q.contains("邊類") || q.contains("最多") || q.contains("分析") || q.contains("慳錢") || q.contains("建議") {
            guard !monthSpend.isEmpty else { return "今個月未有消費紀錄，記返幾筆再幫你分析啦！" }
            let grouped = Dictionary(grouping: monthSpend, by: \.category)
                .map { (cat: $0.key, sum: $0.value.reduce(0) { $0 + $1.amount }, count: $0.value.count) }
                .sorted { $0.sum > $1.sum }
            let topLines = grouped.prefix(3).map { row -> String in
                let pct = totalSpend > 0 ? Int((row.sum / totalSpend) * 100) : 0
                return "• \(ExpenseCategory.icon(for: row.cat)) \(row.cat)：\(currency)\(fmt(row.sum))（\(pct)%，\(row.count) 筆）"
            }.joined(separator: "\n")

            let remain = monthlyBudget - totalSpend
            let budgetHint = remain >= 0
                ? "預算仲剩 \(currency)\(fmt(remain))。"
                : "已經超支 \(currency)\(fmt(abs(remain)))，建議先縮減「\(grouped[0].cat)」開支！"
            return "今個月消費最高頭 3 類：\n\(topLines)\n\n總支出 \(currency)\(fmt(totalSpend))，\(budgetHint)"
        }

        // 7. Specific keyword lookup (e.g. "奶茶", "咖啡", "的士", "可樂", "食飯")
        let stopWords = ["我", "今個月", "本月", "呢個月", "洗咗", "洗左", "用咗", "用了", "花了", "幾多錢", "幾錢", "多少錢", "幾多", "飲", "買", "食", "搭", "總共", "一共", "？", "?", "呀", "啊", "呢", "嗎"]
        var keyword = q
        for sw in stopWords {
            keyword = keyword.replacingOccurrences(of: sw, with: "")
        }
        keyword = keyword.trimmingCharacters(in: .whitespacesAndNewlines)

        if keyword.count >= 1 {
            let matched = monthSpend.filter {
                $0.title.lowercased().contains(keyword)
                    || $0.category.lowercased().contains(keyword)
                    || $0.notes.lowercased().contains(keyword)
            }
            if !matched.isEmpty {
                let sum = matched.reduce(0) { $0 + $1.amount }
                let pct = totalSpend > 0 ? Int((sum / totalSpend) * 100) : 0
                return "今個月關於「\(keyword)」共有 \(matched.count) 筆，合共 \(currency)\(fmt(sum))（佔本月支出 \(pct)%）。"
            }
        }

        // 8. Default monthly overview
        let remain = monthlyBudget - totalSpend
        let budgetMsg = remain >= 0 ? "預算剩餘 \(currency)\(fmt(remain))" : "已超支 \(currency)\(fmt(abs(remain)))"
        return "今個月共有 \(monthSpend.count) 筆支出，合共 \(currency)\(fmt(totalSpend))，\(budgetMsg)。\n你可以試下問：「今日洗咗幾多？」「飲奶茶洗咗幾多？」「邊類洗得最多？」"
    }

    private static func fmt(_ value: Double) -> String {
        value.truncatingRemainder(dividingBy: 1) == 0 ? String(Int(value)) : String(format: "%.2f", value)
    }
}
