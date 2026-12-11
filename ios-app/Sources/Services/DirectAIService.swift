import Foundation

/// Direct iPhone -> DeepSeek / OpenAI-compatible API client (Zero PC / Zero Server needed).
enum DirectAIService {
    static var hasAPIKey: Bool {
        let key = (UserDefaults.standard.string(forKey: "directAPIKey") ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        return !key.isEmpty
    }

    static func ask(
        question: String,
        allExpenses: [ExpenseItem],
        monthlyBudget: Double,
        currency: String
    ) async -> String? {
        let apiKey = (UserDefaults.standard.string(forKey: "directAPIKey") ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        guard !apiKey.isEmpty else { return nil }

        let rawURL = (UserDefaults.standard.string(forKey: "directBaseURL") ?? "https://api.deepseek.com/chat/completions")
            .trimmingCharacters(in: .whitespacesAndNewlines)
        let model = (UserDefaults.standard.string(forKey: "directModel") ?? "deepseek-flash")
            .trimmingCharacters(in: .whitespacesAndNewlines)

        guard let url = URL(string: rawURL) else { return nil }

        let summary = buildSummary(allExpenses: allExpenses, monthlyBudget: monthlyBudget, currency: currency)
        let systemPrompt = """
        你是用戶 iPhone「語音記帳本」的專屬私人財務顧問。
        請使用自然、親切、精簡的廣東話／繁體中文回答（適合手機閱讀或語音朗讀，不要使用 Markdown 星號 **）。
        直接根據用戶提供的帳務明細精準計算並給出具體數字與建議。
        """

        let payload: [String: Any] = [
            "model": model.isEmpty ? "deepseek-flash" : model,
            "messages": [
                ["role": "system", "content": systemPrompt],
                ["role": "user", "content": "以下是我的帳務資料：\n\(summary)\n\n問題：\(question)"]
            ],
            "temperature": 0.3,
            "max_tokens": 450
        ]

        var request = URLRequest(url: url)
        request.httpMethod = "POST"
        request.setValue("Bearer \(apiKey)", forHTTPHeaderField: "Authorization")
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.timeoutInterval = 25
        request.httpBody = try? JSONSerialization.data(withJSONObject: payload)

        guard let (data, _) = try? await URLSession.shared.data(for: request),
              let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let choices = json["choices"] as? [[String: Any]],
              let message = choices.first?["message"] as? [String: Any],
              let content = message["content"] as? String else {
            return nil
        }

        return content
            .replacingOccurrences(of: "**", with: "")
            .trimmingCharacters(in: .whitespacesAndNewlines)
    }

    static func buildSummary(allExpenses: [ExpenseItem], monthlyBudget: Double, currency: String) -> String {
        let cal = Calendar.current
        let monthItems = allExpenses.filter { cal.isDate($0.createdAt, equalTo: .now, toGranularity: .month) }
        let spending = monthItems.filter { !$0.isIncome }
        let income = monthItems.filter { $0.isIncome }
        let totalSpend = spending.reduce(0) { $0 + $1.amount }
        let totalIncome = income.reduce(0) { $0 + $1.amount }

        let f = DateFormatter()
        f.dateFormat = "MM-dd HH:mm"

        var lines: [String] = [
            "幣別：\(currency)，每月預算：\(Int(monthlyBudget))",
            "本月總支出：\(String(format: "%.2f", totalSpend))（\(spending.count)筆），本月總收入：\(String(format: "%.2f", totalIncome))",
            "近期明細（最多100筆）："
        ]
        for item in monthItems.prefix(100) {
            let typeStr = item.isIncome ? "收入" : "支出"
            let payStr = item.paymentMethod.isEmpty ? "" : "/\(item.paymentMethod)"
            lines.append("- \(f.string(from: item.createdAt)) [\(typeStr)/\(item.category)/\(item.tag)\(payStr)] \(item.title): \(item.amount)")
        }
        return lines.joined(separator: "\n")
    }
}
