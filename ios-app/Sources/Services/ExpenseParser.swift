import Foundation

struct ParsedExpense {
    let amount: Double
    let title: String
    let category: String
    let rawText: String
    let date: Date
}

/// Phase 2 extension point: swap in a server AI parser when ready.
protocol ExpenseParserProtocol {
    func parse(_ rawText: String) -> ParsedExpense
    func parseMultiple(_ rawText: String) -> [ParsedExpense]
}

struct LocalExpenseParser: ExpenseParserProtocol {
    private static let categoryKeywords: [(String, [String])] = [
        ("餐飲", ["奶茶", "咖啡", "茶", "飲", "喝", "食", "吃", "飯", "麵", "粉", "早餐", "午餐", "晚餐", "宵夜", "下午茶", "外賣", "麥當勞", "肯德基", "茶餐廳", "壽司", "火鍋", "燒烤", "麵包", "蛋糕", "甜品", "雪糕", "水果", "飲料", "水", "酒", "拉麵", "米線", "便當", "手搖", "星巴克", "starbucks", "cafe", "可樂", "汽水", "雪碧", "檸檬茶", "檸茶", "燒賣", "魚蛋", "點心", "零食", "薯片", "朱古力"]),
        ("交通", ["的士", "計程車", "uber", "地鐵", "港鐵", "mtr", "巴士", "公車", "小巴", "火車", "高鐵", "機票", "油錢", "入油", "加油", "停車", "泊車", "八達通", "悠遊卡", "車費", "搭車", "坐車", "船", "渡輪"]),
        ("購物", ["衫", "衣", "褲", "鞋", "袋", "包", "帽", "錶", "淘寶", "網購", "amazon", "買野", "化妝品", "護膚品", "香水", "耳機", "手機", "電腦", "配件", "禮物", "書", "文具"]),
        ("日用品", ["超市", "百佳", "惠康", "759", "萬寧", "屈臣氏", "全聯", "7-11", "紙巾", "洗頭水", "沐浴露", "牙膏", "洗衣液", "日用品", "雜貨"]),
        ("娛樂", ["戲飛", "電影", "唱k", "遊戲", "game", "switch", "ps5", "steam", "netflix", "spotify", "youtube", "演唱會", "門票", "旅遊", "酒店", "按摩", "健身"]),
        ("醫療", ["醫生", "睇醫生", "診所", "醫院", "藥", "藥房", "牙醫", "體檢", "保健品"]),
        ("居住", ["租", "房租", "水費", "電費", "煤氣", "管理費", "上網", "寬頻", "電話費", "月費"])
    ]

    private static let chineseDigits: [Character: Int] = [
        "零": 0, "〇": 0, "一": 1, "二": 2, "兩": 2, "两": 2, "三": 3, "四": 4,
        "五": 5, "六": 6, "七": 7, "八": 8, "九": 9
    ]

    private static let chineseUnits: [Character: Int] = [
        "十": 10, "拾": 10, "廿": 20, "卅": 30, "百": 100, "佰": 100,
        "千": 1000, "仟": 1000, "萬": 10000, "万": 10000
    ]

    private static let currencyWords = "(?:蚊雞|蚊|紋|文|元|塊錢|塊|块|港幣|港紙|港元|台幣|人民幣|hkd|twd|rmb|cny|usd|\\$)"

    func parseMultiple(_ rawText: String) -> [ParsedExpense] {
        let trimmed = rawText.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return [] }

        let (baseDate, withoutGlobalDate) = extractDate(from: stripPrefix(trimmed))

        // Split on natural multi-item connectors (safe because we require >= 2 priced items)
        let splitPattern = "\\s*(?:同埋|仲有|加埋|還有|以及|另外|加上|同|跟|加|[，,、；;])\\s*"
        let rawParts = splitByRegex(withoutGlobalDate, pattern: splitPattern)
            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { !$0.isEmpty }

        if rawParts.count <= 1 {
            return [parseSingle(withoutGlobalDate, rawText: trimmed, fallbackDate: baseDate)]
        }

        // Only keep split if at least 2 parts contain a valid amount
        let parsedParts = rawParts.map { parseSingle($0, rawText: trimmed, fallbackDate: baseDate) }
        let pricedCount = parsedParts.filter { $0.amount > 0 }.count
        if pricedCount >= 2 {
            return parsedParts.filter { $0.amount > 0 }
        }
        return [parseSingle(withoutGlobalDate, rawText: trimmed, fallbackDate: baseDate)]
    }

    func parse(_ rawText: String) -> ParsedExpense {
        let trimmed = rawText.trimmingCharacters(in: .whitespacesAndNewlines)
        let (date, cleaned) = extractDate(from: stripPrefix(trimmed))
        return parseSingle(cleaned, rawText: trimmed, fallbackDate: date)
    }

    private func parseSingle(_ input: String, rawText: String, fallbackDate: Date) -> ParsedExpense {
        let (itemDate, cleaned) = extractDate(from: input, defaultDate: fallbackDate)

        var amount: Double?
        var matchedRange: Range<String.Index>?

        // 1. Currency symbol before number: $30, HK$30.5
        if let match = firstMatch(in: cleaned, pattern: "(?:hk\\$|nt\\$|\\$|港幣|台幣|人民幣)\\s*(\\d+(?:\\.\\d{1,2})?)") {
            amount = Double(match.groups[1])
            matchedRange = match.fullRange
        }

        // 2. Number followed by currency word: 30蚊, 30紋, 30.5元, 30蚊半
        if amount == nil,
           let match = firstMatch(in: cleaned, pattern: "(\\d+(?:\\.\\d{1,2})?)\\s*\(Self.currencyWords)(半)?") {
            if let base = Double(match.groups[1]) {
                let half = match.groups.count > 2 && match.groups[2] == "半" ? 0.5 : 0.0
                amount = base + half
                matchedRange = match.fullRange
            }
        }

        // 3. Chinese numeral followed by currency word: 三十蚊, 廿五蚊半
        if amount == nil,
           let match = firstMatch(in: cleaned, pattern: "([零〇一二兩两三四五六七八九十拾廿卅百佰千仟萬万]+)\\s*\(Self.currencyWords)(半)?") {
            let suffix = match.groups.count > 2 && match.groups[2] == "半" ? "半" : ""
            if let val = chineseToNumber(match.groups[1] + suffix) {
                amount = val
                matchedRange = match.fullRange
            }
        }

        // 4. Fallback: last standalone Arabic number
        if amount == nil, let match = lastMatch(in: cleaned, pattern: "(\\d+(?:\\.\\d{1,2})?)") {
            amount = Double(match.groups[1])
            matchedRange = match.fullRange
        }

        let finalAmount = ((amount ?? 0.0) * 100).rounded() / 100

        var title: String
        if let range = matchedRange {
            let before = String(cleaned[..<range.lowerBound]).trimmingCharacters(in: .whitespaces)
            let after = String(cleaned[range.upperBound...]).trimmingCharacters(in: .whitespaces)
            title = [before, after].filter { !$0.isEmpty }.joined(separator: " ")
        } else {
            title = cleaned
        }

        title = cleanTitleEdges(title)
        if title.isEmpty {
            title = "一般消費"
        }

        let category = detectCategory(cleaned)
        return ParsedExpense(amount: finalAmount, title: title, category: category, rawText: rawText, date: itemDate)
    }

    private func extractDate(from text: String, defaultDate: Date = .now) -> (Date, String) {
        let cal = Calendar.current
        let rules: [(String, Int)] = [
            ("大前日|大前天", -3),
            ("前日|前天", -2),
            ("尋日|寻日|昨日|昨天|琴日", -1),
            ("今日|今天", 0)
        ]
        for (pattern, offset) in rules {
            if let regex = try? NSRegularExpression(pattern: pattern),
               let match = regex.firstMatch(in: text, range: NSRange(text.startIndex..<text.endIndex, in: text)),
               let range = Range(match.range, in: text) {
                let targetDate = cal.date(byAdding: .day, value: offset, to: .now) ?? defaultDate
                var updated = text
                updated.removeSubrange(range)
                return (targetDate, updated.trimmingCharacters(in: .whitespaces))
            }
        }
        return (defaultDate, text)
    }

    private func stripPrefix(_ text: String) -> String {
        let pattern = "^\\s*(?:幫我|請幫我|帮我|请帮我)?\\s*(?:記錄|记录|記帳|记账|記低|记低|記下|记下|寫低|写低)\\s*[:：,，\\s]*"
        return text.replacingOccurrences(of: pattern, with: "", options: .regularExpression)
            .trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private func cleanTitleEdges(_ text: String) -> String {
        var result = text
        result = result.replacingOccurrences(of: "^[，,。.\\-：:花了用了洗左洗咗消費了消費咗\\s]+", with: "", options: .regularExpression)
        result = result.replacingOccurrences(of: "[，,。.\\-：:花了用了洗左洗咗\\s]+$", with: "", options: .regularExpression)
        return result.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private func detectCategory(_ text: String) -> String {
        let lower = text.lowercased()
        for (category, keywords) in Self.categoryKeywords {
            if keywords.contains(where: { lower.contains($0) }) {
                return category
            }
        }
        return "其他"
    }

    private func chineseToNumber(_ input: String) -> Double? {
        guard !input.isEmpty else { return nil }
        var text = input
        var half = false
        if text.hasSuffix("半") {
            half = true
            text.removeLast()
            if text.isEmpty { return 0.5 }
        }

        var total = 0
        var section = 0
        var number = 0

        for ch in text {
            if let d = Self.chineseDigits[ch] {
                number = d
            } else if ch == "廿" || ch == "卅", let unit = Self.chineseUnits[ch] {
                section += unit
                number = 0
            } else if let unit = Self.chineseUnits[ch] {
                if unit == 10000 {
                    section = (section + number) * unit
                    total += section
                    section = 0
                    number = 0
                } else {
                    if number == 0 { number = 1 }
                    section += number * unit
                    number = 0
                }
            } else {
                return nil
            }
        }

        let result = Double(total + section + number) + (half ? 0.5 : 0.0)
        return result > 0 ? result : nil
    }

    private struct RegexResult {
        let fullRange: Range<String.Index>
        let groups: [String]
    }

    private func splitByRegex(_ text: String, pattern: String) -> [String] {
        guard let regex = try? NSRegularExpression(pattern: pattern) else { return [text] }
        let nsRange = NSRange(text.startIndex..<text.endIndex, in: text)
        let matches = regex.matches(in: text, range: nsRange)
        guard !matches.isEmpty else { return [text] }
        var parts: [String] = []
        var lastIndex = text.startIndex
        for m in matches {
            if let r = Range(m.range, in: text) {
                parts.append(String(text[lastIndex..<r.lowerBound]))
                lastIndex = r.upperBound
            }
        }
        parts.append(String(text[lastIndex...]))
        return parts
    }

    private func firstMatch(in text: String, pattern: String) -> RegexResult? {
        guard let regex = try? NSRegularExpression(pattern: pattern, options: [.caseInsensitive]) else { return nil }
        let nsRange = NSRange(text.startIndex..<text.endIndex, in: text)
        guard let match = regex.firstMatch(in: text, range: nsRange),
              let fullRange = Range(match.range, in: text) else { return nil }
        return RegexResult(fullRange: fullRange, groups: extractGroups(match, in: text))
    }

    private func lastMatch(in text: String, pattern: String) -> RegexResult? {
        guard let regex = try? NSRegularExpression(pattern: pattern, options: [.caseInsensitive]) else { return nil }
        let nsRange = NSRange(text.startIndex..<text.endIndex, in: text)
        let matches = regex.matches(in: text, range: nsRange)
        guard let match = matches.last,
              let fullRange = Range(match.range, in: text) else { return nil }
        return RegexResult(fullRange: fullRange, groups: extractGroups(match, in: text))
    }

    private func extractGroups(_ match: NSTextCheckingResult, in text: String) -> [String] {
        (0..<match.numberOfRanges).map { idx in
            let r = match.range(at: idx)
            if r.location != NSNotFound, let range = Range(r, in: text) {
                return String(text[range])
            }
            return ""
        }
    }
}
