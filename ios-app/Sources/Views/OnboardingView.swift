import SwiftUI

struct OnboardingView: View {
    @AppStorage("hasSeenOnboarding") private var hasSeenOnboarding: Bool = false
    @Environment(\.dismiss) private var dismiss
    @State private var page = 0

    var body: some View {
        VStack(spacing: 0) {
            TabView(selection: $page) {
                onboardingPage(
                    icon: "mic.circle.fill",
                    color: .blue,
                    title: "一句廣東話，3 秒記帳",
                    subtitle: "100% 離線運行、資料只存你部手機、零月費訂閱。\n支援自動拆單、AA 除數、外幣換算同離線掃收據。"
                )
                .tag(0)

                onboardingPage(
                    icon: "waveform.circle.fill",
                    color: .cyan,
                    title: "零設定，一按即講",
                    subtitle: "點主頁右下角藍色麥克風，直接講：\n「豬肉48蚊菜心15蚊」或「食飯450蚊AA三人」\n講完自動分類入帳！"
                )
                .tag(1)

                onboardingPage(
                    icon: "sparkles",
                    color: .purple,
                    title: "進階：免開屏喊「記錄」",
                    subtitle: "想連手機都唔使掂？去 iPhone：\n設定 → 輔助使用 → 語音捷徑 → Siri 要求\n輸入「用 語音記帳本 記帳」，錄 3 次「記錄」即成！"
                )
                .tag(2)
            }
            .tabViewStyle(.page(indexDisplayMode: .always))

            Button {
                if page < 2 {
                    withAnimation { page += 1 }
                } else {
                    hasSeenOnboarding = true
                    dismiss()
                }
            } label: {
                Text(page < 2 ? "下一步" : "開始使用語音記帳本")
                    .font(.headline)
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 14)
            }
            .buttonStyle(.borderedProminent)
            .padding(.horizontal, 24)
            .padding(.bottom, 32)
        }
    }

    private func onboardingPage(icon: String, color: Color, title: String, subtitle: String) -> some View {
        VStack(spacing: 20) {
            Spacer()
            Image(systemName: icon)
                .font(.system(size: 84))
                .foregroundStyle(color.gradient)
            Text(title)
                .font(.title2.bold())
                .multilineTextAlignment(.center)
            Text(subtitle)
                .font(.body)
                .foregroundStyle(Color.secondary)
                .multilineTextAlignment(.center)
                .padding(.horizontal, 28)
            Spacer()
        }
    }
}
