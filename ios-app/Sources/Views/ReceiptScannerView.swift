import PhotosUI
import SwiftData
import SwiftUI
import UIKit
import Vision

struct ReceiptScannerSheet: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(\.modelContext) private var context

    @State private var selectedPhoto: PhotosPickerItem?
    @State private var showCamera = false
    @State private var capturedImage: UIImage?
    @State private var isScanning = false
    @State private var recognizedText = ""

    @State private var title = ""
    @State private var amount: Double = 0
    @State private var category = "餐飲"
    @State private var tag = "個人"
    @State private var scanCompleted = false

    var body: some View {
        NavigationStack {
            Form {
                Section("選擇或拍攝收據") {
                    HStack(spacing: 12) {
                        Button {
                            showCamera = true
                        } label: {
                            Label("相機拍照", systemImage: "camera.fill")
                                .frame(maxWidth: .infinity)
                        }
                        .buttonStyle(.borderedProminent)

                        PhotosPicker(selection: $selectedPhoto, matching: .images) {
                            Label("從相簿選擇", systemImage: "photo.fill")
                                .frame(maxWidth: .infinity)
                        }
                        .buttonStyle(.bordered)
                    }
                    .padding(.vertical, 4)

                    if let img = capturedImage {
                        Image(uiImage: img)
                            .resizable()
                            .scaledToFit()
                            .frame(maxHeight: 180)
                            .clipShape(RoundedRectangle(cornerRadius: 12))
                            .frame(maxWidth: .infinity)
                    }

                    if isScanning {
                        HStack {
                            ProgressView()
                            Text("正在離線辨識收據文字...")
                                .font(.caption)
                                .foregroundStyle(Color.secondary)
                        }
                    }
                }

                if scanCompleted {
                    Section("辨識結果（可微調）") {
                        TextField("店名／項目", text: $title)
                        TextField("金額", value: $amount, format: .number)
                            .keyboardType(.decimalPad)
                        Picker("分類", selection: $category) {
                            ForEach(ExpenseCategory.allCases) { cat in
                                Text("\(cat.icon) \(cat.rawValue)").tag(cat.rawValue)
                            }
                        }
                        Picker("標籤", selection: $tag) {
                            ForEach(ExpenseTag.allCases) { t in
                                Text(t.rawValue).tag(t.rawValue)
                            }
                        }
                    }

                    if !recognizedText.isEmpty {
                        Section("收據原文預覽") {
                            Text(recognizedText)
                                .font(.caption2)
                                .foregroundStyle(Color.secondary)
                                .lineLimit(6)
                        }
                    }
                }
            }
            .navigationTitle("離線掃描收據")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("取消") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("入帳") {
                        let item = ExpenseItem(
                            amount: amount,
                            title: title.trimmingCharacters(in: .whitespaces).isEmpty ? "收據消費" : title,
                            category: category,
                            rawText: String(recognizedText.prefix(200)),
                            source: "receipt",
                            tag: tag
                        )
                        context.insert(item)
                        dismiss()
                    }
                    .disabled(!scanCompleted || amount <= 0)
                }
            }
            .sheet(isPresented: $showCamera) {
                CameraPicker(image: $capturedImage)
            }
            .onChange(of: selectedPhoto) { _, newItem in
                guard let newItem else { return }
                Task {
                    if let data = try? await newItem.loadTransferable(type: Data.self),
                       let uiImg = UIImage(data: data) {
                        capturedImage = uiImg
                    }
                }
            }
            .onChange(of: capturedImage) { _, newImg in
                guard let newImg else { return }
                runOCR(on: newImg)
            }
        }
    }

    private func runOCR(on image: UIImage) {
        guard let cgImage = image.cgImage else { return }
        isScanning = true
        scanCompleted = false

        DispatchQueue.global(qos: .userInitiated).async {
            let request = VNRecognizeTextRequest()
            request.recognitionLevel = .accurate
            request.recognitionLanguages = ["zh-Hant", "zh-Hans", "en-US"]
            request.usesLanguageCorrection = true

            let handler = VNImageRequestHandler(cgImage: cgImage, options: [:])
            try? handler.perform([request])

            let lines = (request.results ?? []).compactMap { $0.topCandidates(1).first?.string }
            let joined = lines.joined(separator: "\n")
            let extracted = Self.extractReceiptFields(from: lines)

            DispatchQueue.main.async {
                self.recognizedText = joined
                self.title = extracted.title
                self.amount = extracted.amount
                self.category = extracted.category
                self.isScanning = false
                self.scanCompleted = true
            }
        }
    }

    private static func extractReceiptFields(from lines: [String]) -> (title: String, amount: Double, category: String) {
        let totalKeywords = ["總計", "总计", "合計", "合计", "應付", "应付", "實付", "实付", "total", "amount", "net", "grand"]
        let ignoreKeywords = ["找續", "找贖", "找零", "change", "餘額", "余额", "balance", "積分", "积分", "points", "電話", "tel", "fax", "日期", "date", "單號", "receipt"]
        let priceRegex = try? NSRegularExpression(pattern: "(?:hk\\$|\\$)?\\s*(\\d+(?:\\.\\d{1,2})?)", options: [.caseInsensitive])

        var bestTotal: Double = 0
        var maxAmount: Double = 0

        for line in lines {
            let lower = line.lowercased()
            if ignoreKeywords.contains(where: { lower.contains($0) }) { continue }
            let nsRange = NSRange(line.startIndex..<line.endIndex, in: line)
            let matches = priceRegex?.matches(in: line, range: nsRange) ?? []
            let nums = matches.compactMap { m -> Double? in
                let r = m.range(at: 1)
                guard r.location != NSNotFound, let range = Range(r, in: line) else { return nil }
                return Double(line[range])
            }.filter { $0 > 0 && $0 < 100000 }

            if let biggest = nums.max() {
                if biggest > maxAmount { maxAmount = biggest }
                if totalKeywords.contains(where: { lower.contains($0) }) {
                    bestTotal = max(bestTotal, biggest)
                }
            }
        }

        let finalAmount = bestTotal > 0 ? bestTotal : maxAmount

        // Pick first meaningful non-numeric line as merchant name
        let storeName = lines.first { line in
            let trimmed = line.trimmingCharacters(in: .whitespacesAndNewlines)
            return trimmed.count >= 2 && trimmed.rangeOfCharacter(from: .letters) != nil
        } ?? "收據消費"

        let parsed = LocalExpenseParser().parse(lines.prefix(5).joined(separator: " "))
        return (String(storeName.prefix(24)), finalAmount, parsed.category)
    }
}

struct CameraPicker: UIViewControllerRepresentable {
    @Binding var image: UIImage?
    @Environment(\.dismiss) private var dismiss

    func makeCoordinator() -> Coordinator { Coordinator(self) }

    func makeUIViewController(context: Context) -> UIImagePickerController {
        let picker = UIImagePickerController()
        picker.sourceType = UIImagePickerController.isSourceTypeAvailable(.camera) ? .camera : .photoLibrary
        picker.delegate = context.coordinator
        return picker
    }

    func updateUIViewController(_ uiViewController: UIImagePickerController, context: Context) {}

    final class Coordinator: NSObject, UINavigationControllerDelegate, UIImagePickerControllerDelegate {
        let parent: CameraPicker
        init(_ parent: CameraPicker) { self.parent = parent }

        func imagePickerController(_ picker: UIImagePickerController, didFinishPickingMediaWithInfo info: [UIImagePickerController.InfoKey: Any]) {
            if let img = info[.originalImage] as? UIImage {
                parent.image = img
            }
            parent.dismiss()
        }

        func imagePickerControllerDidCancel(_ picker: UIImagePickerController) {
            parent.dismiss()
        }
    }
}
