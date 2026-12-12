import AVFoundation
import Speech
import SwiftData
import SwiftUI

struct ChatMessage: Identifiable {
    let id = UUID()
    let isUser: Bool
    let text: String
    let timestamp: Date = .now
}

@MainActor
final class VoiceInputManager: ObservableObject {
    @Published var isRecording = false
    @Published var transcript = ""

    private let audioEngine = AVAudioEngine()
    private var recognitionRequest: SFSpeechAudioBufferRecognitionRequest?
    private var recognitionTask: SFSpeechRecognitionTask?
    private let speechRecognizer = SFSpeechRecognizer(locale: Locale(identifier: "zh-HK"))
    private var sessionToken = UUID()
    private var silenceTimer: Timer?
    private var activeOnFinal: ((String) -> Void)?

    func toggleRecording(onFinal: @escaping (String) -> Void) {
        if isRecording {
            stopRecording(onFinal: onFinal)
        } else {
            startRecording(onFinal: onFinal)
        }
    }

    func startRecording(onFinal: @escaping (String) -> Void) {
        SFSpeechRecognizer.requestAuthorization { [weak self] status in
            guard status == .authorized else { return }
            DispatchQueue.main.async {
                self?.beginSession(onFinal: onFinal)
            }
        }
    }

    private func beginSession(onFinal: @escaping (String) -> Void) {
        stopAudioOnly()
        self.activeOnFinal = onFinal
        let token = UUID()
        self.sessionToken = token
        self.transcript = ""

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
            Task { @MainActor in
                guard self.sessionToken == token, self.isRecording else { return }
                if let result {
                    let text = result.bestTranscription.formattedString
                    self.transcript = text
                    if !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                        self.resetSilenceTimer(token: token)
                    }
                }
                if error != nil {
                    self.stopAudioOnly()
                }
            }
        }
    }

    private func resetSilenceTimer(token: UUID) {
        silenceTimer?.invalidate()
        silenceTimer = Timer.scheduledTimer(withTimeInterval: 1.8, repeats: false) { [weak self] _ in
            Task { @MainActor [weak self] in
                guard let self, self.sessionToken == token, self.isRecording else { return }
                if let callback = self.activeOnFinal {
                    self.stopRecording(onFinal: callback)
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

    func cancelRecording() {
        stopAudioOnly()
    }

    private func stopAudioOnly() {
        silenceTimer?.invalidate()
        silenceTimer = nil
        activeOnFinal = nil
        sessionToken = UUID()
        isRecording = false
        transcript = ""
        if audioEngine.isRunning {
            audioEngine.stop()
        }
        audioEngine.inputNode.removeTap(onBus: 0)
        recognitionRequest?.endAudio()
        recognitionRequest = nil
        recognitionTask?.cancel()
        recognitionTask = nil
        try? AVAudioSession.sharedInstance().setActive(false, options: .notifyOthersOnDeactivation)
    }
}

struct AIAssistantView: View {
    @Query(sort: \ExpenseItem.createdAt, order: .reverse) private var allExpenses: [ExpenseItem]
    @AppStorage("monthlyBudget") private var manualBudget: Double = 5000
    @Query private var bills: [RecurringExpense]
    private var monthlyBudget: Double {
        UserDefaults.standard.bool(forKey: "planEnabled") ? MonthlyAllocation.current(bills: bills, entries: allExpenses).ledgerBudget : manualBudget
    }
    @AppStorage("currency") private var currency: String = LedgerCurrency.generic
    @AppStorage("useCloudAI") private var useCloudAI: Bool = false
    @AppStorage("aiServerURL") private var aiServerURL: String = "https://nova-satisfied-assumptions-genetics.trycloudflare.com"

    @StateObject private var voice = VoiceInputManager()
    @FocusState private var isInputFocused: Bool

    @State private var messages: [ChatMessage] = [
        ChatMessage(isUser: false, text: "你好！我係你嘅私人財務顧問 ✨\n直接打字或者按下面麥克風講廣東話，我即刻幫你計數同分析開支！")
    ]
    @State private var inputText: String = ""
    @State private var isLoading: Bool = false

    private let quickPrompts = [
        "我今個月飲奶茶洗咗幾多錢？",
        "幫我分析今個月邊類洗得最多",
        "每日仲可以洗幾多先唔會超支？",
        "俾啲實際慳錢建議"
    ]

    private var statusBadge: (text: String, color: Color) {
        if DirectAIService.hasAPIKey {
            return ("真 AI 直連中", .green)
        } else if useCloudAI {
            return ("Hermes 伺服器", .cyan)
        }
        return ("離線快捷模式", .blue)
    }

    var body: some View {
        NavigationStack {
            VStack(spacing: 0) {
                // Status bar
                HStack(spacing: 6) {
                    Circle()
                        .fill(statusBadge.color)
                        .frame(width: 8, height: 8)
                    Text(statusBadge.text)
                        .font(.caption.weight(.medium))
                        .foregroundStyle(Color.secondary)
                    Spacer()
                }
                .padding(.horizontal, 18)
                .padding(.vertical, 6)

                ScrollViewReader { proxy in
                    ScrollView {
                        if messages.count <= 1 && !isLoading {
                            VStack(spacing: 20) {
                                Image(systemName: "sparkles")
                                    .font(.system(size: 40))
                                    .foregroundStyle(Color.white)
                                    .frame(width: 76, height: 76)
                                    .background(
                                        LinearGradient(colors: [Journal.blue, .cyan], startPoint: .topLeading, endPoint: .bottomTrailing),
                                        in: Circle()
                                    )
                                    .shadow(color: Journal.accent.opacity(0.35), radius: 14, y: 6)
                                    .padding(.top, 36)

                                VStack(spacing: 6) {
                                    Text("翻一翻你嘅消費手帳")
                                        .font(.title3.bold())
                                    Text("講廣東話或者點下面卡片，即刻幫你睇清開支")
                                        .font(.caption)
                                        .foregroundStyle(Color.secondary)
                                }

                                VStack(spacing: 10) {
                                    ForEach(quickPrompts, id: \.self) { q in
                                        Button {
                                            sendQuestion(q)
                                        } label: {
                                            HStack {
                                                Text(q)
                                                    .font(.subheadline.weight(.medium))
                                                    .foregroundStyle(Color.primary)
                                                Spacer()
                                                Image(systemName: "arrow.up.right")
                                                    .font(.caption.bold())
                                                    .foregroundStyle(Journal.accent)
                                            }
                                            .padding(.horizontal, 16)
                                            .padding(.vertical, 14)
                                            .background(Color(.secondarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 16))
                                            .shadow(color: Color.black.opacity(0.04), radius: 6, y: 2)
                                        }
                                        .buttonStyle(.plain)
                                    }
                                }
                                .padding(.horizontal, 20)
                                .padding(.top, 8)
                            }
                        } else {
                            LazyVStack(alignment: .leading, spacing: 14) {
                                ForEach(messages) { msg in
                                    messageBubble(msg)
                                        .id(msg.id)
                                }

                                if isLoading {
                                    HStack(spacing: 10) {
                                        aiAvatar
                                        HStack(spacing: 8) {
                                            ProgressView()
                                                .scaleEffect(0.85)
                                            Text("正在分析你嘅帳單...")
                                                .font(.caption)
                                                .foregroundStyle(Color.secondary)
                                        }
                                        .padding(.horizontal, 14)
                                        .padding(.vertical, 10)
                                        .background(Color(.secondarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 18))
                                    }
                                }
                            }
                            .padding(.horizontal, 16)
                            .padding(.vertical, 12)
                        }
                    }
                    .background(JournalPaper())
                    .onTapGesture { isInputFocused = false }
                    .onChange(of: messages.count) { _, _ in
                        if let last = messages.last {
                            withAnimation { proxy.scrollTo(last.id, anchor: .bottom) }
                        }
                    }
                }

                // Quick prompt pills
                if messages.count > 1 {
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 8) {
                        ForEach(quickPrompts, id: \.self) { q in
                            Button(q) {
                                sendQuestion(q)
                            }
                            .font(.caption.weight(.medium))
                            .padding(.horizontal, 13)
                            .padding(.vertical, 8)
                            .background(Journal.accent.opacity(0.12), in: Capsule())
                            .foregroundStyle(Journal.accent)
                            .disabled(isLoading)
                        }
                    }
                    .padding(.horizontal, 14)
                    .padding(.vertical, 9)
                }
                .background(Color(.systemBackground))

                }
                // Floating Pill Input Bar
                HStack(spacing: 10) {
                    Button {
                        isInputFocused = false
                        let impact = UIImpactFeedbackGenerator(style: .medium)
                        impact.impactOccurred()
                        voice.toggleRecording { spoken in
                            inputText = ""
                            sendQuestion(spoken)
                        }
                    } label: {
                        Image(systemName: voice.isRecording ? "stop.fill" : "mic.fill")
                            .font(.subheadline.bold())
                            .foregroundStyle(Color.white)
                            .frame(width: 36, height: 36)
                            .background(
                                (voice.isRecording ? Color.red : Journal.accent).gradient,
                                in: Circle()
                            )
                    }
                    .disabled(isLoading)

                    TextField(voice.isRecording ? "聆聽中..." : "問任何消費或理財問題...", text: $inputText)
                        .font(.subheadline)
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
                        Image(systemName: "arrow.up")
                            .font(.subheadline.bold())
                            .foregroundStyle(Color.white)
                            .frame(width: 34, height: 34)
                            .background(
                                (inputText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty || isLoading ? Color.gray.opacity(0.4) : Journal.accent),
                                in: Circle()
                            )
                    }
                    .disabled(inputText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty || isLoading)
                }
                .padding(.horizontal, 10)
                .padding(.vertical, 8)
                .background(Color(.secondarySystemGroupedBackground), in: Capsule())
                .padding(.horizontal, 14)
                .padding(.vertical, 10)
                .background(Color(.systemBackground))
            }
            .journalPage()
            .navigationTitle("AI 助手")
            .navigationBarTitleDisplayMode(.inline)
            .onChange(of: voice.transcript) { _, newText in
                if voice.isRecording {
                    inputText = newText
                }
            }
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button("清除") {
                        inputText = ""
                        messages = [
                            ChatMessage(isUser: false, text: "對話已重置！有咩消費問題隨時問我～")
                        ]
                    }
                    .font(.caption.weight(.medium))
                }
            }
        }
    }

    private var aiAvatar: some View {
        Image(systemName: "sparkles")
            .font(.caption.bold())
            .foregroundStyle(Color.white)
            .frame(width: 30, height: 30)
            .background(
                LinearGradient(colors: [Journal.blue, .cyan], startPoint: .topLeading, endPoint: .bottomTrailing),
                in: Circle()
            )
    }

    private func messageBubble(_ msg: ChatMessage) -> some View {
        HStack(alignment: .top, spacing: 8) {
            if msg.isUser {
                Spacer(minLength: 48)
                Text(msg.text)
                    .font(.subheadline)
                    .padding(.horizontal, 15)
                    .padding(.vertical, 11)
                    .background(
                        LinearGradient(colors: [.blue, .indigo], startPoint: .topLeading, endPoint: .bottomTrailing),
                        in: RoundedRectangle(cornerRadius: 18)
                    )
                    .foregroundStyle(Color.white)
            } else {
                aiAvatar
                Text(msg.text)
                    .font(.subheadline)
                    .lineSpacing(3)
                    .padding(.horizontal, 15)
                    .padding(.vertical, 11)
                    .background(Color(.secondarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 18))
                    .foregroundStyle(Color.primary)
                    .shadow(color: Color.black.opacity(0.04), radius: 4, y: 2)
                Spacer(minLength: 32)
            }
        }
    }

    private func sendQuestion(_ question: String) {
        voice.cancelRecording()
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
                        inputText = ""
                        messages.append(ChatMessage(isUser: false, text: directReply))
                        isLoading = false
                    }
                    return
                }
                let fallback = OfflineFinanceQA.answer(question: question, allExpenses: allExpenses, monthlyBudget: monthlyBudget, currency: currency)
                await MainActor.run {
                    inputText = ""
                    messages.append(ChatMessage(isUser: false, text: fallback))
                    isLoading = false
                }
            }
            return
        }

        // 2. 100% Offline instant Q&A mode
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

        let summary = DirectAIService.buildSummary(allExpenses: allExpenses, monthlyBudget: monthlyBudget, currency: currency)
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
            let fallback = OfflineFinanceQA.answer(question: question, allExpenses: allExpenses, monthlyBudget: monthlyBudget, currency: currency)
            await MainActor.run {
                inputText = ""
                messages.append(ChatMessage(isUser: false, text: fallback))
                isLoading = false
            }
        }
    }
}
