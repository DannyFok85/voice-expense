import Foundation

/// Upgraded 100% Offline Cantonese/Chinese financial Q&A engine (v2.1).
enum OfflineFinanceQA {
    static func isQuestion(_ text: String) -> Bool {
        let q = text.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        let questionMarkers = [
            "查詢", "查询", "幾多", "幾錢", "多少", "邊類", "最多", "最貴", "最平", "最便宜", "分析", "對比", "結餘", "預算", "剩幾多", "仲剩",
            "查帳", "查賬", "平均", "預測", "最近", "有幾多", "洗咗", "洗左", "用咗", "用了", "花了", "總共",
            "合計", "慳錢", "建議", "?", "？"
        ]
        let hasMarker = questionMarkers.contains(where: { q.contains($0) })
        // If it contains a price like "30蚊" / "$30" / "30元", treat as expense logging, not a question
        let hasPrice = q.range(of: "(\\d+|三十|二十|五十|一百|廿|卅)\\s*(蚊|紋|元|塊|块|円|人民幣|美金)|\\$\\d+", options: .regularExpression) != nil
        return hasMarker && !hasPrice
    }

    static func isUndoCommand(_ text: String) -> Bool {
        let q = text.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        let undoMarkers = ["取消上一筆", "取消頭先", "刪咗上一筆", "刪除上一筆", "刪頭先", "撤銷", "undo"]
        return undoMarkers.contains(where: { q.contains($0) })
    }

    static func answer(
        question: String,
        allExpenses: [ExpenseItem],
        monthlyBudget: Double,
        currency: String
    ) -> String {
        let q = question.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        let cal = Calendar.current
        let now = Date.now

        // 0. Casual / too-short / greeting inputs
        let greetings = ["你好", "hi", "hello", "哈囉", "早晨", "早安", "晚安", "多謝", "謝謝", "ok"]
        if greetings.contains(where: { q == $0 }) || q.count <= 2 && !["查帳", "查賬", "預算", "結餘", "報銷", "家庭", "今日", "尋日", "昨天", "最貴", "平均", "分析"].contains(q) {
            return "你好呀！我係你嘅離線財務小助手，你可以直接問我：\n• 「今日／尋日洗咗幾多？」\n• 「今個月飲奶茶洗咗幾多？」\n• 「最貴係邊筆？」「平均每日洗幾多？」\n• 「邊類洗得最多？」「每日仲可以洗幾多？」"
        }

        let monthItems = allExpenses.filter { cal.isDate($0.createdAt, equalTo: now, toGranularity: .month) }
        let monthSpend = monthItems.filter { !$0.isIncome }
        let monthIncome = monthItems.filter { $0.isIncome }
        let totalSpend = monthSpend.reduce(0) { $0 + $1.amount }
        let totalIncome = monthIncome.reduce(0) { $0 + $1.amount }

        // 1. Most expensive item (check BEFORE today/yesterday so "今日最貴係邊筆" works!)
        if q.contains("最貴") || q.contains("最大筆") || (q.contains("最高") && !q.contains("邊類")) {
            let scope: [ExpenseItem]
            let scopeName: String
            if q.contains("今日") || q.contains("今天") {
                scope = monthSpend.filter { cal.isDateInToday($0.createdAt) }
                scopeName = "今日"
            } else if q.contains("尋日") || q.contains("昨天") || q.contains("昨日") {
                let yday = cal.date(byAdding: .day, value: -1, to: now) ?? now
                scope = allExpenses.filter { !$0.isIncome && cal.isDate($0.createdAt, inSameDayAs: yday) }
                scopeName = "尋日"
            } else {
                scope = monthSpend
                scopeName = "今個月"
            }
            guard let maxItem = scope.max(by: { $0.amount < $1.amount }) else {
                return "\(scopeName)暫時未有消費紀錄。"
            }
            return "\(scopeName)最貴嗰筆係「\(maxItem.title)」，用咗 \(currency)\(fmt(maxItem.amount))（\(maxItem.category)）。"
        }

        // 2. Yesterday's spending
        if q.contains("尋日") || q.contains("昨天") || q.contains("昨日") || q.contains("琴日") {
            let yday = cal.date(byAdding: .day, value: -1, to: now) ?? now
            let items = allExpenses.filter { !$0.isIncome && cal.isDate($0.createdAt, inSameDayAs: yday) }
            let sum = items.reduce(0) { $0 + $1.amount }
            if items.isEmpty { return "尋日冇任何消費紀錄喎！" }
            let list = items.prefix(3).map { "\($0.title) \(currency)\(fmt($0.amount))" }.joined(separator: "、")
            return "尋日共消費 \(currency)\(fmt(sum))（\(items.count) 筆），包括：\(list)。"
        }

        // 3. Today's spending
        if q.contains("今日") || q.contains("今天") {
            let todayItems = monthSpend.filter { cal.isDateInToday($0.createdAt) }
            let sum = todayItems.reduce(0) { $0 + $1.amount }
            if todayItems.isEmpty { return "今日暫時未有消費紀錄，慳得好好！" }
            let top = todayItems.prefix(3).map { "\($0.title) \(currency)\(fmt($0.amount))" }.joined(separator: "、")
            return "今日共消費 \(currency)\(fmt(sum))（\(todayItems.count) 筆），包括：\(top)。"
        }

        // 4. This week's spending
        if q.contains("星期") || q.contains("本週") || q.contains("本周") {
            let weekItems = allExpenses.filter { !$0.isIncome && cal.isDate($0.createdAt, equalTo: now, toGranularity: .weekOfYear) }
            let sum = weekItems.reduce(0) { $0 + $1.amount }
            return "今個星期共消費 \(currency)\(fmt(sum))（\(weekItems.count) 筆）。"
        }

        // 5. Recent items
        if q.contains("最近") || q.contains("頭先") || q.contains("買咗咩") {
            guard !monthSpend.isEmpty else { return "今個月未有消費紀錄。" }
            let recent = monthSpend.prefix(5).map { "• \($0.title)：\(currency)\(fmt($0.amount))（\($0.category)）" }.joined(separator: "\n")
            return "最近 \(min(5, monthSpend.count)) 筆消費：\n\(recent)"
        }

        // 6. Daily average / remaining daily budget / projection
        if q.contains("平均") || q.contains("預測") || q.contains("每日仲可以") || q.contains("仲可以洗") {
            let dayOfMonth = max(1, cal.component(.day, from: now))
            let daysInMonth = cal.range(of: .day, in: .month, for: now)?.count ?? 30
            let remainingDays = max(1, daysInMonth - dayOfMonth + 1)
            let dailyAvg = totalSpend / Double(dayOfMonth)
            let projected = dailyAvg * Double(daysInMonth)
            let remain = monthlyBudget - totalSpend
            let dailyAllow = max(0, remain / Double(remainingDays))
            return "今個月平均每日洗 \(currency)\(fmt(dailyAvg))，照呢個速度月底預計會洗 \(currency)\(fmt(projected))。\n預算仲剩 \(currency)\(fmt(max(0, remain)))，即係之後每日仲可以洗約 \(currency)\(fmt(dailyAllow))。"
        }

        // 7. Payment method lookup
        for method in PaymentMethodOption.allCases where !method.rawValue.isEmpty {
            if q.contains(method.rawValue.lowercased()) {
                let items = monthSpend.filter { $0.paymentMethod == method.rawValue }
                let sum = items.reduce(0) { $0 + $1.amount }
                return "今個月用「\(method.rawValue)」共有 \(items.count) 筆，合共 \(currency)\(fmt(sum))。"
            }
        }

        // 8. Tag queries (報銷 / 家庭)
        if q.contains("報銷") || q.contains("报销") || q.contains("claim") {
            let items = monthSpend.filter { $0.tag == "報銷" }
            let sum = items.reduce(0) { $0 + $1.amount }
            return "今個月「報銷」標籤共有 \(items.count) 筆，合共 \(currency)\(fmt(sum))。"
        }
        if q.contains("家庭") || q.contains("屋企") || q.contains("買餸") {
            let items = monthSpend.filter { $0.tag == "家庭" }
            let sum = items.reduce(0) { $0 + $1.amount }
            return "今個月「家庭」開支共有 \(items.count) 筆，合共 \(currency)\(fmt(sum))。"
        }

        // 9. Income / Net balance
        if q.contains("收入") || q.contains("出糧") || q.contains("結餘") {
            let net = totalIncome - totalSpend
            let netStr = net >= 0 ? "+\(currency)\(fmt(net))" : "-\(currency)\(fmt(abs(net)))"
            return "今個月總收入 \(currency)\(fmt(totalIncome))，總支出 \(currency)\(fmt(totalSpend))，淨結餘 \(netStr)。"
        }

        // 10. Last month comparison
        if q.contains("上個月") || q.contains("上月") || q.contains("對比") {
            let prevDate = cal.date(byAdding: .month, value: -1, to: now) ?? now
            let prevSpend = allExpenses
                .filter { !$0.isIncome && cal.isDate($0.createdAt, equalTo: prevDate, toGranularity: .month) }
                .reduce(0) { $0 + $1.amount }
            if prevSpend == 0 {
                return "上個月暫時冇紀錄，今個月至今消費 \(currency)\(fmt(totalSpend))。"
            }
            let diff = totalSpend - prevSpend
            return diff > 0
                ? "今個月消費 \(currency)\(fmt(totalSpend))，比上個月（\(currency)\(fmt(prevSpend))）多咗 \(currency)\(fmt(diff))。"
                : "今個月消費 \(currency)\(fmt(totalSpend))，比上個月（\(currency)\(fmt(prevSpend))）慳咗 \(currency)\(fmt(abs(diff)))！"
        }

        // 11. Top category / saving advice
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
            let budgetHint = remain >= 0 ? "預算仲剩 \(currency)\(fmt(remain))。" : "已超支 \(currency)\(fmt(abs(remain)))，建議先縮減「\(grouped[0].cat)」開支！"
            return "今個月消費最高頭 3 類：\n\(topLines)\n\n總支出 \(currency)\(fmt(totalSpend))，\(budgetHint)"
        }

        // 12. Specific keyword lookup (e.g. "奶茶", "咖啡", "的士", "餐飲")
        let stopWords = ["我", "今個月", "本月", "呢個月", "洗咗", "洗左", "用咗", "用了", "花了", "幾多錢", "幾錢", "多少錢", "幾多", "飲", "買", "食", "搭", "總共", "一共", "？", "?", "呀", "啊", "呢", "嗎", "係", "的", "了", "有"]
        var keyword = q
        for sw in stopWords {
            keyword = keyword.replacingOccurrences(of: sw, with: "")
        }
        keyword = keyword.trimmingCharacters(in: .whitespacesAndNewlines)

        if !keyword.isEmpty {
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

        // 13. Budget / general summary if asked about budget or spending
        if q.contains("預算") || q.contains("幾多") || q.contains("總共") || q.contains("查帳") || q.contains("查賬") {
            let remain = monthlyBudget - totalSpend
            let budgetMsg = remain >= 0 ? "預算剩餘 \(currency)\(fmt(remain))" : "已超支 \(currency)\(fmt(abs(remain)))"
            return "今個月共有 \(monthSpend.count) 筆支出，合共 \(currency)\(fmt(totalSpend))，\(budgetMsg)。"
        }

        return "我未太明白「\(question)」。離線模式下你可以直接問我：\n• 「今日／尋日洗咗幾多？」\n• 「飲奶茶洗咗幾多？」「最貴係邊筆？」\n• 「平均每日洗幾多？」「邊類洗得最多？」\n（想自由傾計分析，亦可在設定開啟私人 Hermes AI！）"
    }

    private static func fmt(_ value: Double) -> String {
        value.truncatingRemainder(dividingBy: 1) == 0 ? String(Int(value)) : String(format: "%.2f", value)
    }
}
