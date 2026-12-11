import AVFoundation
import Speech
import SwiftData
import SwiftUI

struct ChatMessage: Identifiable {
    let id = UUID()
    let isUser: Bool
    let text: String
}

@MainActor
final class VoiceInputManager: ObservableObject {
    @Published var isRecording = false
    @Published var transcript = ""

    private let audioEngine = AVAudioEngine()
    private var recognitionRequest: SFSpeechAudioBufferRecognitionRequest?
    private var recognitionTask: SFSpeechRecognitionTask?
    private let speechRecognizer = SFSpeechRecognizer(locale: Locale(identifier: "zh-HK"))

    func toggleRecording(onFinal: @escaping (String) -> Void) {
        if isRecording {
            stopRecording(onFinal: onFinal)
        } else {
            startRecording()
        }
    }

    func startRecording() {
        SFSpeechRecognizer.requestAuthorization { [weak self] status in
            guard status == .authorized else { return }
            DispatchQueue.main.async {
                self?.beginSession()
            }
        }
    }

    private func beginSession() {
        stopAudioOnly()
        transcript = ""

        let session = AVAudioSession.sharedInstance()
        try? session.setCategory(.record, mode: .measurement, options: .duckOthers)
        try? session.setActive(true, options: .notifyOthersOnDeactivation)

        let request = SFSpeechAudioBufferRecognitionRequest()
        request.shouldReportPartialResults = true
        self.recognitionRequest = request

        let inputNode = audioEngine.inputNode
        let format = inputNode.outputFormat(forBus: 0)
        inputNode.removeTap(onBus: 0)
        inputNode.installTap(onBus: 0, bufferSize: 1024, format: format) { buffer, _ in
            request.append(buffer)
        }

        audioEngine.prepare()
        try? audioEngine.start()
        isRecording = true

        recognitionTask = speechRecognizer?.recognitionTask(with: request) { [weak self] result, error in
            guard let self else { return }
            if let result {
                Task { @MainActor in
                    self.transcript = result.bestTranscription.formattedString
                }
            }
            if error != nil {
                Task { @MainActor in
                    self.stopAudioOnly()
                }
            }
        }
    }

    func stopRecording(onFinal: @escaping (String) -> Void) {
        let finalText = transcript.trimmingCharacters(in: .whitespacesAndNewlines)
        stopAudioOnly()
        if !finalText.isEmpty {
            onFinal(finalText)
        }
    }

    private func stopAudioOnly() {
        if audioEngine.isRunning {
            audioEngine.stop()
            audioEngine.inputNode.removeTap(onBus: 0)
        }
        recognitionRequest?.endAudio()
        recognitionRequest = nil
        recognitionTask?.cancel()
        recognitionTask = nil
        isRecording = false
    }
}

struct AIAssistantView: View {
    @Query(sort: \ExpenseItem.createdAt, order: .reverse) private var allExpenses: [ExpenseItem]
    @AppStorage("monthlyBudget") private var monthlyBudget: Double = 5000
    @AppStorage("currency") private var currency: String = "HK$"
    @AppStorage("useCloudAI") private var useCloudAI: Bool = false
    @AppStorage("aiServerURL") private var aiServerURL: String = "https://nova-satisfied-assumptions-genetics.trycloudflare.com"

    @StateObject private var voice = VoiceInputManager()
    @FocusState private var isInputFocused: Bool

    @State private var messages: [ChatMessage] = [
        ChatMessage(isUser: false, text: "你好！我係你嘅 Hermes 私人財務助手。直接打字或者按下面麥克風講廣東話問我啦～")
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
                    .onTapGesture { isInputFocused = false }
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
                    // Tap to speak / tap again to send
                    Button {
                        isInputFocused = false
                        voice.toggleRecording { spoken in
                            sendQuestion(spoken)
                        }
                    } label: {
                        Image(systemName: voice.isRecording ? "stop.circle.fill" : "mic.circle.fill")
                            .font(.title2)
                            .foregroundStyle(voice.isRecording ? Color.red : Color.blue)
                    }
                    .disabled(isLoading)

                    TextField(voice.isRecording ? "正在聽你講（再點停止發送）..." : "問 Hermes 財務助手...", text: $inputText)
                        .textFieldStyle(.roundedBorder)
                        .focused($isInputFocused)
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
            .onChange(of: voice.transcript) { _, newText in
                if voice.isRecording && !newText.isEmpty {
                    inputText = newText
                }
            }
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
        isInputFocused = false
        inputText = ""
        messages.append(ChatMessage(isUser: true, text: question))

        // 1. Direct iPhone -> DeepSeek/OpenAI API (Zero PC needed!)
        if DirectAIService.hasAPIKey {
            isLoading = true
            Task {
                if let directReply = await DirectAIService.ask(
                    question: question,
                    allExpenses: allExpenses,
                    monthlyBudget: monthlyBudget,
                    currency: currency
                ) {
                    await MainActor.run {
                        messages.append(ChatMessage(isUser: false, text: directReply))
                        isLoading = false
                    }
                    return
                }
                let fallback = OfflineFinanceQA.answer(question: question, allExpenses: allExpenses, monthlyBudget: monthlyBudget, currency: currency)
                await MainActor.run {
                    messages.append(ChatMessage(isUser: false, text: fallback))
                    isLoading = false
                }
            }
            return
        }

        // 2. 100% Offline instant Q&A mode (default when no API key & cloud off)
        if !useCloudAI {
            let reply = OfflineFinanceQA.answer(
                question: question,
                allExpenses: allExpenses,
                monthlyBudget: monthlyBudget,
                currency: currency
            )
            messages.append(ChatMessage(isUser: false, text: reply))
            return
        }

        isLoading = true

        let base = aiServerURL.trimmingCharacters(in: .whitespacesAndNewlines).trimmingCharacters(in: CharacterSet(charactersIn: "/"))
        guard let url = URL(string: "\(base)/api/ai/chat") else {
            let fallback = OfflineFinanceQA.answer(question: question, allExpenses: allExpenses, monthlyBudget: monthlyBudget, currency: currency)
            messages.append(ChatMessage(isUser: false, text: fallback))
            isLoading = false
            return
        }

        let summary = buildExpenseSummary()
        var request = URLRequest(url: url)
        request.httpMethod = "POST"
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.timeoutInterval = 30

        let body: [String: String] = ["question": question, "summary": summary]
        request.httpBody = try? JSONSerialization.data(withJSONObject: body)

        Task {
            do {
                let (data, _) = try await URLSession.shared.data(for: request)
                if let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
                   let reply = (json["reply"] as? String) ?? (json["error"] as? String) {
                    await MainActor.run {
                        inputText = ""
                        messages.append(ChatMessage(isUser: false, text: reply))
                        isLoading = false
                    }
                    return
                }
            } catch {}
            // Graceful offline fallback if server is unreachable
            let fallback = OfflineFinanceQA.answer(question: question, allExpenses: allExpenses, monthlyBudget: monthlyBudget, currency: currency)
            await MainActor.run {
                messages.append(ChatMessage(isUser: false, text: fallback))
                isLoading = false
            }
        }
    }
}
