import StoreKit
import SwiftUI

struct PaywallView: View {
    @Environment(\.dismiss) private var dismiss
    @AppStorage("isProUnlocked") private var isProUnlocked: Bool = false

    @State private var product: Product?
    @State private var statusMessage: String = ""
    @State private var isPurchasing = false

    private let productID = "com.voiceexpense.pro.lifetime"

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: 22) {
                    Image(systemName: "crown.fill")
                        .font(.system(size: 56))
                        .foregroundStyle(Color.yellow.gradient)
                        .padding(.top, 16)

                    VStack(spacing: 8) {
                        Text("語音記帳本 Pro 終身買斷版")
                            .font(.title2.bold())
                        Text("一次付費，終身擁有 · 拒絕月費訂閱")
                            .font(.subheadline)
                            .foregroundStyle(Color.secondary)
                    }

                    VStack(alignment: .leading, spacing: 14) {
                        featureRow("mic.fill", "無限次離線語音記帳（自動拆單、AA、外幣）")
                        featureRow("camera.viewfinder", "無限次離線拍照掃描收據 (OCR)")
                        featureRow("sparkles", "離線即時智能問答 + 選配私人 AI 連線")
                        featureRow("lock.shield.fill", "100% 離線私密儲存 + Face ID 鎖定 + JSON 備份")
                    }
                    .padding()
                    .background(Color.secondary.opacity(0.12), in: RoundedRectangle(cornerRadius: 16))

                    if isProUnlocked {
                        Label("已解鎖終身 Pro 版，感謝支持！", systemImage: "checkmark.seal.fill")
                            .font(.headline)
                            .foregroundStyle(Color.green)
                    } else {
                        Button {
                            Task { await purchase() }
                        } label: {
                            Text(isPurchasing ? "處理中..." : "一次買斷 \(product?.displayPrice ?? "US$19.99")")
                                .font(.headline)
                                .frame(maxWidth: .infinity)
                                .padding(.vertical, 14)
                        }
                        .buttonStyle(.borderedProminent)
                        .disabled(isPurchasing)

                        Button("回復購買紀錄") {
                            Task { await restore() }
                        }
                        .font(.footnote)
                        .foregroundStyle(Color.secondary)
                    }

                    if !statusMessage.isEmpty {
                        Text(statusMessage)
                            .font(.caption)
                            .foregroundStyle(Color.secondary)
                            .multilineTextAlignment(.center)
                    }
                }
                .padding(20)
            }
            .navigationTitle("升級 Pro")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("關閉") { dismiss() }
                }
            }
            .task {
                if let list = try? await Product.products(for: [productID]) {
                    product = list.first
                }
            }
        }
    }

    private func featureRow(_ icon: String, _ text: String) -> some View {
        HStack(spacing: 12) {
            Image(systemName: icon)
                .foregroundStyle(Color.blue)
                .frame(width: 24)
            Text(text)
                .font(.subheadline)
        }
    }

    private func purchase() async {
        guard let product else {
            statusMessage = "App Store 內購項目將於正式上架後啟用（目前測試版所有功能已免費開放使用）。"
            return
        }
        isPurchasing = true
        defer { isPurchasing = false }
        if let result = try? await product.purchase(), case .success(let verification) = result,
           case .verified(let tx) = verification {
            isProUnlocked = true
            await tx.finish()
            statusMessage = "購買成功！已終身解鎖 Pro 版。"
        }
    }

    private func restore() async {
        try? await AppStore.sync()
        for await result in Transaction.currentEntitlements {
            if case .verified(let tx) = result, tx.productID == productID {
                isProUnlocked = true
                statusMessage = "已成功回復你的終身 Pro 購買！"
                return
            }
        }
        statusMessage = "未找到先前的購買紀錄。"
    }
}
