import SwiftUI

struct OnboardingView: View {
    @AppStorage("hasSeenOnboarding") private var hasSeenOnboarding: Bool = false
    @Environment(\.dismiss) private var dismiss
    @State private var page = 0

    var body: some View {
        NavigationStack {
            VStack(spacing: 0) {
                TabView(selection: $page) {
                    welcomePage.tag(0)
                    step1ShortcutPage.tag(1)
                    step2VocalShortcutPage.tag(2)
                    step3RecordPhrasePage.tag(3)
                }
                .tabViewStyle(.page(indexDisplayMode: .always))

                Button {
                    if page < 3 {
                        withAnimation { page += 1 }
                    } else {
                        hasSeenOnboarding = true
                        dismiss()
                    }
                } label: {
                    Text(page < 3 ? "下一步 (\(page + 1)/4)" : "我學會了，開始使用！")
                        .font(.headline)
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 14)
                }
                .buttonStyle(.borderedProminent)
                .padding(.horizontal, 24)
                .padding(.bottom, 28)
            }
            .navigationTitle("免開屏語音教學")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("略過") {
                        hasSeenOnboarding = true
                        dismiss()
                    }
                }
            }
        }
    }

    private var welcomePage: some View {
        VStack(spacing: 18) {
            Spacer()
            Image(systemName: "mic.circle.fill")
                .font(.system(size: 76))
                .foregroundStyle(Color.blue.gradient)
            Text("一句廣東話，3 秒記帳")
                .font(.title2.bold())
            Text("100% 離線私密、免月費。\n你可以點主頁右下角 🎤 直接講話，\n或花 30 秒設定「免開屏喊『記錄』」！")
                .font(.subheadline)
                .foregroundStyle(Color.secondary)
                .multilineTextAlignment(.center)
                .padding(.horizontal, 24)
            Spacer()
        }
    }

    private var step1ShortcutPage: some View {
        VStack(spacing: 14) {
            stepBadge("步驟 1 / 3", title: "只需建 1 個「三合一」捷徑")
            Text("打開 iPhone「捷徑」→ 點「+」→ 若見到「描述捷徑」請點右上角「編輯」→ 依序加入以下 3 個動作（以後記帳、查帳、取消全部通用！）：")
                .font(.caption)
                .foregroundStyle(Color.secondary)
                .multilineTextAlignment(.center)
                .padding(.horizontal, 18)

            // Visual Mockup Card
            VStack(spacing: 8) {
                HStack {
                    Image(systemName: "mic.fill")
                        .foregroundStyle(Color.white)
                        .padding(6)
                        .background(Color.cyan, in: RoundedRectangle(cornerRadius: 8))
                    VStack(alignment: .leading, spacing: 2) {
                        Text("① 聽寫文字")
                            .font(.subheadline.bold())
                        Text("停止聆聽：短時間暫停之後")
                            .font(.caption2)
                            .foregroundStyle(Color.blue)
                    }
                    Spacer()
                }
                .padding(10)
                .background(Color.secondary.opacity(0.14), in: RoundedRectangle(cornerRadius: 12))

                Image(systemName: "arrow.down").font(.caption2.bold()).foregroundStyle(Color.blue)

                HStack {
                    Image(systemName: "list.bullet.rectangle.fill")
                        .foregroundStyle(Color.white)
                        .padding(6)
                        .background(Color.blue, in: RoundedRectangle(cornerRadius: 8))
                    VStack(alignment: .leading, spacing: 2) {
                        Text("② 記錄消費（語音記帳本）")
                            .font(.subheadline.bold())
                        Text("消費內容：選「聽寫的文字」")
                            .font(.caption2)
                            .foregroundStyle(Color.blue)
                    }
                    Spacer()
                }
                .padding(10)
                .background(Color.secondary.opacity(0.14), in: RoundedRectangle(cornerRadius: 12))

                Image(systemName: "arrow.down").font(.caption2.bold()).foregroundStyle(Color.blue)

                HStack {
                    Image(systemName: "speaker.wave.2.fill")
                        .foregroundStyle(Color.white)
                        .padding(6)
                        .background(Color.green, in: RoundedRectangle(cornerRadius: 8))
                    VStack(alignment: .leading, spacing: 2) {
                        Text("③ 朗讀文字（可選，語音回覆）")
                            .font(.subheadline.bold())
                        Text("朗讀上一步「記錄消費」的結果")
                            .font(.caption2)
                            .foregroundStyle(Color.blue)
                    }
                    Spacer()
                }
                .padding(10)
                .background(Color.secondary.opacity(0.14), in: RoundedRectangle(cornerRadius: 12))
            }
            .padding(14)
            .background(Color.secondary.opacity(0.08), in: RoundedRectangle(cornerRadius: 18))
            .padding(.horizontal, 18)

            Spacer()
        }
        .padding(.top, 14)
    }

    private var step2VocalShortcutPage: some View {
        VStack(spacing: 16) {
            stepBadge("步驟 2 / 3", title: "打開 iPhone「語音捷徑」")
            Text("不需要喊 Hey Siri！打開 iPhone 系統設定，照下面路徑點進去：")
                .font(.caption)
                .foregroundStyle(Color.secondary)
                .multilineTextAlignment(.center)
                .padding(.horizontal, 20)

            // Visual Settings Path Mockup
            VStack(spacing: 0) {
                settingsRow(icon: "gearshape.fill", color: .gray, title: "設定 (Settings)")
                Divider().padding(.leading, 48)
                settingsRow(icon: "accessibility", color: .blue, title: "輔助使用 (Accessibility)")
                Divider().padding(.leading, 48)
                settingsRow(icon: "waveform", color: .primary, title: "語音捷徑 → 開啟", highlight: true)
            }
            .background(Color.secondary.opacity(0.12), in: RoundedRectangle(cornerRadius: 16))
            .padding(.horizontal, 24)

            Spacer()
        }
        .padding(.top, 18)
    }

    private var step3RecordPhrasePage: some View {
        VStack(spacing: 16) {
            stepBadge("步驟 3 / 3", title: "綁定捷徑並錄 3 次「記錄」")
            Text("⚠️ 切記要選「捷徑」裡的「記錄消費」，不要選最上面的 Siri 要求！")
                .font(.caption.bold())
                .foregroundStyle(Color.orange)
                .multilineTextAlignment(.center)
                .padding(.horizontal, 20)

            VStack(alignment: .leading, spacing: 12) {
                bulletStep("1", "在「選擇動作」搜尋並點選「記錄消費」（粉紅／捷徑區）")
                bulletStep("2", "輸入自訂短語：「記錄」")
                bulletStep("3", "對著 iPhone 講 3 次「記錄」完成錄音")
            }
            .padding(16)
            .background(Color.secondary.opacity(0.12), in: RoundedRectangle(cornerRadius: 16))
            .padding(.horizontal, 20)

            Text("完成後直接對手機喊「記錄」→「買一杯奶茶30蚊」，全程 0 點擊自動入帳！")
                .font(.caption)
                .foregroundStyle(Color.green)
                .multilineTextAlignment(.center)
                .padding(.horizontal, 24)

            Spacer()
        }
        .padding(.top, 18)
    }

    private func stepBadge(_ tag: String, title: String) -> some View {
        VStack(spacing: 6) {
            Text(tag)
                .font(.caption.bold())
                .padding(.horizontal, 10)
                .padding(.vertical, 4)
                .background(Color.blue.opacity(0.18), in: Capsule())
                .foregroundStyle(Color.blue)
            Text(title)
                .font(.title3.bold())
        }
    }

    private func settingsRow(icon: String, color: Color, title: String, highlight: Bool = false) -> some View {
        HStack(spacing: 12) {
            Image(systemName: icon)
                .foregroundStyle(Color.white)
                .frame(width: 28, height: 28)
                .background(color, in: RoundedRectangle(cornerRadius: 7))
            Text(title)
                .font(.subheadline.weight(highlight ? .bold : .regular))
                .foregroundStyle(highlight ? Color.blue : Color.primary)
            Spacer()
            Image(systemName: "chevron.right")
                .font(.caption)
                .foregroundStyle(Color.secondary)
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 12)
    }

    private func bulletStep(_ num: String, _ text: String) -> some View {
        HStack(alignment: .top, spacing: 10) {
            Text(num)
                .font(.caption.bold())
                .foregroundStyle(Color.white)
                .frame(width: 22, height: 22)
                .background(Color.blue, in: Circle())
            Text(text)
                .font(.subheadline)
        }
    }
}
