import SwiftData
import SwiftUI

struct ChatMessage: Identifiable {
    let id = UUID()
    let isUser: Bool
    let text: String
}

struct AIAssistantView: View {
    @Query(sort: \ExpenseItem.createdAt, order: .reverse) private var allExpenses: [ExpenseItem]
    @AppStorage("monthlyBudget") private var monthlyBudget: Double = 5000
    @AppStorage("currency") private var currency: String = "HK$"
    @AppStorage("aiServerURL") private var aiServerURL: String = "https://nova-satisfied-assumptions-genetics.trycloudflare.com"

    @State private var messages: [ChatMessage] = [
        ChatMessage(isUser: false, text: "你好！我係你嘅 Hermes 私人財務助手。直接問我任何關於你消費紀錄嘅問題啦～")
    ]
    @State private var inputText: String = ""
    @State private var isLoading: Bool = false

    private let quickPrompts = [
        "我今個月飲奶茶洗咗幾多錢？",
        "幫我分析今個月邊類洗得最多",
        "俾啲實際慳錢建議"
    ]

    var body: some View {
        NavigationStack {
            VStack(spacing: 0) {
                ScrollViewReader { proxy in
                    ScrollView {
                        LazyVStack(alignment: .leading, spacing: 12) {
                            ForEach(messages) { msg in
                                HStack {
                                    if msg.isUser { Spacer(minLength: 40) }
                                    Text(msg.text)
                                        .font(.subheadline)
                                        .padding(.horizontal, 14)
                                        .padding(.vertical, 10)
                                        .background(
                                            msg.isUser ? Color.blue : Color.secondary.opacity(0.18),
                                            in: RoundedRectangle(cornerRadius: 16)
                                        )
                                        .foregroundStyle(msg.isUser ? Color.white : Color.primary)
                                    if !msg.isUser { Spacer(minLength: 40) }
                                }
                                .id(msg.id)
                            }

                            if isLoading {
                                HStack(spacing: 8) {
                                    ProgressView()
                                    Text("Hermes 助手思考中...")
                                        .font(.caption)
                                        .foregroundStyle(Color.secondary)
                                }
                                .padding(.vertical, 4)
                            }
                        }
                        .padding()
                    }
                    .onChange(of: messages.count) { _, _ in
                        if let last = messages.last {
                            withAnimation { proxy.scrollTo(last.id, anchor: .bottom) }
                        }
                    }
                }

                // Quick prompts
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 8) {
                        ForEach(quickPrompts, id: \.self) { q in
                            Button(q) {
                                sendQuestion(q)
                            }
                            .font(.caption)
                            .padding(.horizontal, 12)
                            .padding(.vertical, 7)
                            .background(Color.blue.opacity(0.15), in: Capsule())
                            .foregroundStyle(Color.blue)
                            .disabled(isLoading)
                        }
                    }
                    .padding(.horizontal, 12)
                    .padding(.vertical, 8)
                }

                Divider()

                HStack(spacing: 8) {
                    TextField("問 Hermes 財務助手...", text: $inputText)
                        .textFieldStyle(.roundedBorder)
                        .submitLabel(.send)
                        .onSubmit {
                            let q = inputText.trimmingCharacters(in: .whitespacesAndNewlines)
                            if !q.isEmpty { sendQuestion(q) }
                        }

                    Button {
                        let q = inputText.trimmingCharacters(in: .whitespacesAndNewlines)
                        if !q.isEmpty { sendQuestion(q) }
                    } label: {
                        Image(systemName: "arrow.up.circle.fill")
                            .font(.title2)
                    }
                    .disabled(inputText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty || isLoading)
                }
                .padding(.horizontal, 12)
                .padding(.vertical, 10)
            }
            .navigationTitle("Hermes AI 助手")
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button("清除") {
                        messages = [
                            ChatMessage(isUser: false, text: "對話已重置！有咩消費問題隨時問我～")
                        ]
                    }
                    .font(.caption)
                }
            }
        }
    }

    private func buildExpenseSummary() -> String {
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
            "近期明細（最多80筆）："
        ]
        for item in monthItems.prefix(80) {
            let typeStr = item.isIncome ? "收入" : "支出"
            lines.append("- \(f.string(from: item.createdAt)) [\(typeStr)/\(item.category)/\(item.tag)] \(item.title): \(item.amount)")
        }
        return lines.joined(separator: "\n")
    }

    private func sendQuestion(_ question: String) {
        inputText = ""
        messages.append(ChatMessage(isUser: true, text: question))
        isLoading = true

        let base = aiServerURL.trimmingCharacters(in: .whitespacesAndNewlines).trimmingCharacters(in: CharacterSet(charactersIn: "/"))
        guard let url = URL(string: "\(base)/api/ai/chat") else {
            messages.append(ChatMessage(isUser: false, text: "伺服器網址格式錯誤，請到「設定」檢查 Hermes AI 伺服器網址。"))
            isLoading = false
            return
        }

        let summary = buildExpenseSummary()
        var request = URLRequest(url: url)
        request.httpMethod = "POST"
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.timeoutInterval = 95

        let body: [String: String] = ["question": question, "summary": summary]
        request.httpBody = try? JSONSerialization.data(withJSONObject: body)

        Task {
            do {
                let (data, _) = try await URLSession.shared.data(for: request)
                if let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any] {
                    let reply = (json["reply"] as? String) ?? (json["error"] as? String) ?? "收到空回覆"
                    await MainActor.run {
                        messages.append(ChatMessage(isUser: false, text: reply))
                        isLoading = false
                    }
                } else {
                    await MainActor.run {
                        messages.append(ChatMessage(isUser: false, text: "無法解析伺服器回傳內容。"))
                        isLoading = false
                    }
                }
            } catch {
                await MainActor.run {
                    messages.append(ChatMessage(isUser: false, text: "連線失敗：\(error.localizedDescription)\n請確認電腦上的記帳伺服器與通道已啟動，並在「設定」檢查網址。"))
                    isLoading = false
                }
            }
        }
    }
}
