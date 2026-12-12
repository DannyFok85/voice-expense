import Foundation

struct ParsedExpense {
    let amount: Double
    let title: String
    let category: String
    let rawText: String
    let date: Date
    let tag: String
    let paymentMethod: String
    let notes: String
    let isIncome: Bool
}

/// Phase 2 extension point: swap in a server AI parser when ready.
protocol ExpenseParserProtocol {
    func parse(_ rawText: String) -> ParsedExpense
    func parseMultiple(_ rawText: String) -> [ParsedExpense]
}

enum LedgerCurrency {
    static let generic = "$"
    static var selected: String { UserDefaults.standard.string(forKey: "currency") ?? generic }
}

struct LocalExpenseParser: ExpenseParserProtocol {
    var currency: String = LedgerCurrency.selected

    private static let categoryKeywords: [(String, [String])] = [
        ("餐飲", [
            "奶茶", "咖啡", "茶", "飲", "喝", "食", "吃", "飯", "麵", "粉", "早餐", "午餐", "晚餐", "宵夜", "下午茶",
            "外賣", "麥當勞", "肯德基", "茶餐廳", "壽司", "火鍋", "燒烤", "麵包", "蛋糕", "甜品", "雪糕", "水果",
            "飲料", "水", "酒", "啤酒", "紅酒", "拉麵", "米線", "便當", "手搖", "星巴克", "starbucks", "cafe",
            "可樂", "汽水", "雪碧", "檸檬茶", "檸茶", "凍檸茶", "燒賣", "魚蛋", "點心", "零食", "薯片", "朱古力",
            "買餸", "買菜", "街市", "豬肉", "牛肉", "雞肉", "魚", "蝦", "菜心", "生菜", "白菜", "豆腐", "雞蛋", "米",
            "譚仔", "大家樂", "大快活", "美心", "太興", "壽司郎", "元氣", "喜茶", "奈雪", "foodpanda", "keeta",
            "deliveroo", "薩莉亞", "吉野家", "pacific", "燒味", "叉燒", "燒肉", "自助餐", "糖水", "居酒屋", "酒吧"
        ]),
        ("交通", [
            "的士", "計程車", "打車", "uber", "地鐵", "港鐵", "mtr", "巴士", "九巴", "城巴", "公車", "小巴", "叮叮",
            "火車", "高鐵", "機票", "油錢", "入油", "加油", "停車", "泊車", "停車場", "隧道費", "車費", "搭車",
            "坐車", "船", "渡輪", "天星小輪", "過海", "洗車", "換油", "驗車"
        ]),
        ("購物", [
            "衫", "衣", "褲", "鞋", "波鞋", "袋", "包", "銀包", "帽", "錶", "淘寶", "拼多多", "京東", "網購",
            "amazon", "hktvmall", "買野", "化妝品", "護膚品", "香水", "耳機", "手機", "電腦", "配件", "禮物",
            "書", "文具", "uniqlo", "zara", "nike", "adidas", "apple", "lululemon", "gu", "muji", "ikea", "首飾"
        ]),
        ("日用品", [
            "超市", "百佳", "惠康", "759", "aeon", "donki", "萬寧", "屈臣氏", "全聯", "7-11", "ok便利店", "便利店",
            "紙巾", "洗頭水", "沐浴露", "牙膏", "洗衣液", "柔順劑", "日用品", "雜貨", "家品", "清潔", "垃圾袋", "電池"
        ]),
        ("娛樂", [
            "戲飛", "睇戲", "電影", "英皇", "百老匯", "唱k", "遊戲", "game", "switch", "ps5", "steam", "課金",
            "netflix", "disney", "spotify", "youtube", "演唱會", "門票", "展覽", "旅遊", "酒店", "按摩", "健身",
            "gym", "瑜伽", "盲盒", "公仔", "波地", "打波"
        ]),
        ("醫療", [
            "醫生", "睇醫生", "診所", "醫院", "急症", "藥", "藥房", "牙醫", "洗牙", "體檢", "保健品", "維他命",
            "配眼鏡", "隱形眼鏡", "中醫", "跌打", "物理治療"
        ]),
        ("居住", [
            "租", "房租", "交租", "供樓", "水費", "電費", "煤氣", "管理費", "差餉", "上網", "寬頻", "電話費",
            "月費", "維修", "裝修", "補習", "學費", "小朋友", "交稅", "保險"
        ])
    ]

    private static let chineseDigits: [Character: Int] = [
        "零": 0, "〇": 0, "一": 1, "二": 2, "兩": 2, "两": 2, "三": 3, "四": 4,
        "五": 5, "六": 6, "七": 7, "八": 8, "九": 9
    ]

    private static let chineseUnits: [Character: Int] = [
        "十": 10, "拾": 10, "廿": 20, "卅": 30, "百": 100, "佰": 100,
        "千": 1000, "仟": 1000, "萬": 10000, "万": 10000
    ]

    // Approximate offline FX rates to HKD
    private static let foreignCurrencies: [(pattern: String, code: String, rateToHKD: Double)] = [
        ("澳門元|澳門幣|澳门元|澳门币|mop", "MOP", 1.0 / 1.03),
        ("港元|港幣|港紙|hkd|hk\\$", "HKD", 1),
        ("人民幣|人仔|rmb|cny|¥", "RMB", 1.08),
        ("日圓|日元|円|jpy", "JPY", 0.052),
        ("台幣|新台幣|twd|nt\\$", "TWD", 0.24),
        ("美金|美元|usd|us\\$", "USD", 7.8)
    ]

    private static let localCurrencyWords = "(?:蚊雞|蚊|紋|文|元|塊錢|塊|块|港幣|港紙|港元|hkd|\\$)"

    func parseMultiple(_ rawText: String) -> [ParsedExpense] {
        let trimmed = rawText.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return [] }

        let (baseDate, noDate) = extractDate(from: stripPrefix(trimmed))
        let correctedText = applySelfCorrection(noDate)
        let (baseTag, noTag) = extractTag(from: correctedText)
        let (basePay, cleaned) = extractPaymentMethod(from: noTag)

        // 1. Try splitting by explicit connectors first
        let splitPattern = "\\s*(?:同埋|仲有|加埋|還有|以及|另外|加上|同|跟|加|[，,、；;])\\s*"
        let connectorParts = splitByRegex(cleaned, pattern: splitPattern)
            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { !$0.isEmpty }

        if connectorParts.count >= 2 {
            let parsed = connectorParts.map {
                parseSingle($0, rawText: trimmed, fallbackDate: baseDate, fallbackTag: baseTag, fallbackPay: basePay)
            }
            if parsed.filter({ $0.amount > 0 }).count >= 2 {
                return parsed.filter { $0.amount > 0 }
            }
        }

        // 2. Connector-free split: detect multiple "number + currency" spans (e.g. "豬肉48蚊菜心15蚊豆腐8蚊")
        let priceTokenPattern = "(?:\\d+(?:\\.\\d{1,2})?|[零〇一二兩两三四五六七八九十拾廿卅百佰千仟萬万]+)\\s*(?:蚊雞|蚊|紋|文|元|塊錢|塊|块|人民幣|人仔|日圓|日元|円|台幣|美金)(?:半)?"
        if let regex = try? NSRegularExpression(pattern: priceTokenPattern, options: [.caseInsensitive]) {
            let nsRange = NSRange(cleaned.startIndex..<cleaned.endIndex, in: cleaned)
            let matches = regex.matches(in: cleaned, range: nsRange)
            if matches.count >= 2 {
                var slices: [String] = []
                var startIdx = cleaned.startIndex
                for m in matches {
                    if let r = Range(m.range, in: cleaned) {
                        slices.append(String(cleaned[startIdx..<r.upperBound]).trimmingCharacters(in: .whitespaces))
                        startIdx = r.upperBound
                    }
                }
                let parsed = slices.map {
                    parseSingle($0, rawText: trimmed, fallbackDate: baseDate, fallbackTag: baseTag, fallbackPay: basePay)
                }
                if parsed.filter({ $0.amount > 0 }).count >= 2 {
                    return parsed.filter { $0.amount > 0 }
                }
            }
        }

        return [parseSingle(cleaned, rawText: trimmed, fallbackDate: baseDate, fallbackTag: baseTag, fallbackPay: basePay)]
    }

    func parse(_ rawText: String) -> ParsedExpense {
        let trimmed = rawText.trimmingCharacters(in: .whitespacesAndNewlines)
        let (date, noDate) = extractDate(from: stripPrefix(trimmed))
        let correctedText = applySelfCorrection(noDate)
        let (tag, noTag) = extractTag(from: correctedText)
        let (pay, cleaned) = extractPaymentMethod(from: noTag)
        return parseSingle(cleaned, rawText: trimmed, fallbackDate: date, fallbackTag: tag, fallbackPay: pay)
    }

    /// Handles spoken self-correction like "食飯800蚊，唔係，係850蚊" -> "食飯 850蚊"
    private func applySelfCorrection(_ text: String) -> String {
        let pattern = "(?:\\d+(?:\\.\\d{1,2})?|[零〇一二兩两三四五六七八九十拾廿卅百佰千仟萬万]+)\\s*\(Self.localCurrencyWords)?\\s*[，,。\\s]*(?:唔係|不是|講錯|讲错|改為|改为|改做|應該係|应该是)[，,。\\s]*(?:係|是)?"
        if let match = firstMatch(in: text, pattern: pattern) {
            var updated = text
            updated.replaceSubrange(match.fullRange, with: " ")
            return updated.trimmingCharacters(in: .whitespaces)
        }
        return text
    }

    private func parseSingle(
        _ input: String,
        rawText: String,
        fallbackDate: Date,
        fallbackTag: String,
        fallbackPay: String
    ) -> ParsedExpense {
        let (itemDate, s1) = extractDate(from: input, defaultDate: fallbackDate)
        let (itemTag, s2) = extractTag(from: s1, defaultTag: fallbackTag)
        let (itemPay, s3) = extractPaymentMethod(from: s2, defaultPay: fallbackPay)
        let (aaDivisor, cleaned) = extractAADivisor(from: s3)

        var amount: Double?
        var matchedRange: Range<String.Index>?
        var noteParts: [String] = []

        // 0. Check foreign currency first (e.g. 1200円, 180人民幣, 50美金)
        for fx in Self.foreignCurrencies {
            let number = "(\\d+(?:\\.\\d{1,2})?)"
            let suffix = number + "\\s*(?:" + fx.pattern + ")"
            let prefix = "(?:" + fx.pattern + ")\\s*" + number
            if let match = firstMatch(in: cleaned, pattern: suffix) ?? firstMatch(in: cleaned, pattern: prefix) {
                if let orig = Double(match.groups[1]) {
                    let baseCode = ["HK$": "HKD", "NT$": "TWD", "¥": "RMB"][currency] ?? currency
                    let baseRate = Self.foreignCurrencies.first { $0.code == baseCode }?.rateToHKD ?? 1
                    amount = fx.code == baseCode ? orig : orig * (fx.rateToHKD / baseRate)
                    matchedRange = match.fullRange
                    if fx.code != baseCode && !(currency == LedgerCurrency.generic && fx.code == "HKD") {
                        noteParts.append("原幣 \(fx.code) \(match.groups[1])")
                    }
                    break
                }
            }
        }

        // 1. Currency symbol before number: $30, HK$30.5
        if amount == nil,
           let match = firstMatch(in: cleaned, pattern: "(?:hk\\$|\\$|港幣)\\s*(\\d+(?:\\.\\d{1,2})?)") {
            amount = Double(match.groups[1])
            matchedRange = match.fullRange
        }

        // 2. Number followed by local currency word: 30蚊, 30紋, 30.5元, 30蚊半
        if amount == nil,
           let match = firstMatch(in: cleaned, pattern: "(\\d+(?:\\.\\d{1,2})?)\\s*\(Self.localCurrencyWords)(半)?") {
            if let base = Double(match.groups[1]) {
                let half = match.groups.count > 2 && match.groups[2] == "半" ? 0.5 : 0.0
                amount = base + half
                matchedRange = match.fullRange
            }
        }

        // 3. Chinese numeral followed by currency word: 三十蚊, 廿五蚊半
        if amount == nil,
           let match = firstMatch(in: cleaned, pattern: "([零〇一二兩两三四五六七八九十拾廿卅百佰千仟萬万]+)\\s*\(Self.localCurrencyWords)(半)?") {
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

        var finalAmount = amount ?? 0.0
        // Unit multiplication: e.g. "兩斤豬肉每斤40蚊" -> 2 * 40 = 80
        let multiplier = extractMultiplier(from: cleaned)
        if multiplier > 1 && finalAmount > 0 {
            noteParts.append("\(multiplier)份 × \(String(format: "%.0f", finalAmount))")
            finalAmount = finalAmount * Double(multiplier)
        }
        if aaDivisor > 1 && finalAmount > 0 {
            noteParts.append("AA \(aaDivisor)人（原額 \(String(format: "%.0f", finalAmount))）")
            finalAmount = finalAmount / Double(aaDivisor)
        }
        finalAmount = (finalAmount * 100).rounded() / 100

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

        // Check personal habit memory first, then built-in dictionary
        let isIncome = detectIncome(cleaned)
        let category = isIncome ? "其他" : (CategoryMemoryStore.match(in: cleaned) ?? detectCategory(cleaned))
        return ParsedExpense(
            amount: finalAmount,
            title: title,
            category: category,
            rawText: rawText,
            date: itemDate,
            tag: itemTag,
            paymentMethod: itemPay,
            notes: noteParts.joined(separator: " · "),
            isIncome: isIncome
        )
    }

    private func detectIncome(_ text: String) -> Bool {
        let lower = text.lowercased()
        let incomeKeywords = ["收入", "出糧", "人工", "薪水", "工資", "獎金", "花紅", "收到", "收返", "俾返", "退稅", "股息", "兼職", "賺左", "賺咗", "利是", "紅包"]
        return incomeKeywords.contains(where: { lower.contains($0) })
    }

    private func extractMultiplier(from text: String) -> Int {
        // Never multiply if total-price words appear ("一共", "合共", "總共")
        if text.range(of: "一共|合共|總共|总共|共", options: .regularExpression) != nil {
            return 1
        }
        // Trigger only when explicit unit-price words appear ("每斤", "每杯", "每個", "每份", "各")
        guard text.range(of: "每[斤杯個个份支罐盒包張张碗碟]|各\\s*\\d+", options: .regularExpression) != nil else {
            return 1
        }
        if let match = firstMatch(in: text, pattern: "([2-9]|兩|两|二|三|四|五|六|七|八|九)\\s*(?:斤|杯|個|个|份|支|罐|盒|包|張|张|碗|碟)") {
            let token = match.groups[1]
            if let num = Int(token) { return num }
            if let ch = token.first, let d = Self.chineseDigits[ch] { return max(1, d) }
        }
        return 1
    }

    private func extractAADivisor(from text: String) -> (Int, String) {
        // Matches: "AA兩人", "AA 3人", "aa制4人", "除2", "平分三人"
        let pattern = "(?:aa制?|平分|除)\\s*([2-9]|兩|两|二|三|四|五|六|七|八|九)\\s*(?:個人|人|份)?"
        if let match = firstMatch(in: text, pattern: pattern) {
            let token = match.groups[1]
            let divisor: Int
            if let num = Int(token) {
                divisor = num
            } else if let ch = token.first, let d = Self.chineseDigits[ch] {
                divisor = d
            } else {
                divisor = 2
            }
            var updated = text
            updated.removeSubrange(match.fullRange)
            return (max(2, divisor), updated.trimmingCharacters(in: .whitespaces))
        }
        if let match = firstMatch(in: text, pattern: "aa制?") {
            var updated = text
            updated.removeSubrange(match.fullRange)
            return (2, updated.trimmingCharacters(in: .whitespaces))
        }
        return (1, text)
    }

    private func extractTag(from text: String, defaultTag: String = "個人") -> (String, String) {
        let rules: [(String, String)] = [
            ("報銷|报销|claim|公數|公司", "報銷"),
            ("家庭|屋企|家用|買餸|街市", "家庭")
        ]
        for (pattern, tag) in rules {
            if let match = firstMatch(in: text, pattern: pattern) {
                // Keep 買餸/街市 in title, only strip explicit tag words
                if pattern.contains("報銷") {
                    var updated = text
                    updated.removeSubrange(match.fullRange)
                    return (tag, updated.trimmingCharacters(in: .whitespaces))
                }
                if match.groups[0] == "家庭" || match.groups[0] == "屋企" || match.groups[0] == "家用" {
                    var updated = text
                    updated.removeSubrange(match.fullRange)
                    return (tag, updated.trimmingCharacters(in: .whitespaces))
                }
                return (tag, text)
            }
        }
        return (defaultTag, text)
    }

    private func extractPaymentMethod(from text: String, defaultPay: String = "") -> (String, String) {
        let rules: [(String, String)] = [
            ("八達通|嘟卡", "八達通"),
            ("信用卡|碌卡|刷卡", "信用卡"),
            ("payme", "PayMe"),
            ("alipay|支付寶", "Alipay"),
            ("轉數快|fps", "轉數快"),
            ("現金|cash", "現金")
        ]
        for (pattern, method) in rules {
            if let match = firstMatch(in: text, pattern: pattern) {
                var updated = text
                updated.removeSubrange(match.fullRange)
                return (method, updated.trimmingCharacters(in: .whitespaces))
            }
        }
        return (defaultPay, text)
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
            if let match = firstMatch(in: text, pattern: pattern) {
                let targetDate = cal.date(byAdding: .day, value: offset, to: .now) ?? defaultDate
                var updated = text
                updated.removeSubrange(match.fullRange)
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
        result = result.replacingOccurrences(of: "^[，,。.\\-：:花了用了洗左洗咗消費了消費咗用\\s]+", with: "", options: .regularExpression)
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
