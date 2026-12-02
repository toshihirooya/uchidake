import SwiftUI

/// 最初の画面。この端末をカメラにするか、映像を見る側にするかを選ぶ。
///
/// 押すものは 2 つだけにしてある。端末の追加や家族プランは、右上の設定に置く。
struct HomeView: View {
    @Environment(AppModel.self) private var model
    @State private var showingCode = false
    @State private var showingPrep = false
    @State private var showingSettings = false

    private var isPad: Bool { UIDevice.current.userInterfaceIdiom == .pad }

    var body: some View {
        ZStack {
            Theme.background.ignoresSafeArea()
            ScrollView {
                VStack(spacing: 20) {
                    VStack(spacing: 6) {
                        Image(systemName: "house.fill")
                            .font(.system(size: 40))
                            .foregroundStyle(Theme.accent)
                        Text(verbatim: AppInfo.displayName)
                            .font(.system(size: 32, weight: .bold, design: .rounded))
                        Text("映像は、家の中の端末どうしでだけやり取りします")
                            .font(.footnote)
                            .foregroundStyle(.secondary)
                            .multilineTextAlignment(.center)
                    }
                    .padding(.top, 32)

                    if model.setupNotice != nil {
                        nextStepCard
                    }

                    Text(isPad ? "この iPad をどちらで使いますか？" as LocalizedStringKey : "この iPhone をどちらで使いますか？")
                        .font(.headline)
                        .padding(.top, 8)

                    RoleButton(
                        systemImage: "video.fill", title: "カメラにする", detail: "見守りたい場所に置く端末"
                    ) {
                        showingPrep = true
                    }
                    RoleButton(
                        systemImage: "eye.fill", title: "映像を見る", detail: "手元で様子を確認する端末"
                    ) {
                        model.startViewer()
                    }
                }
                .frame(maxWidth: 440)
                .padding()
                .frame(maxWidth: .infinity)
            }
        }
        .overlay(alignment: .topTrailing) {
            Button {
                showingSettings = true
            } label: {
                Image(systemName: "gearshape.fill")
                    .font(.title3)
                    .foregroundStyle(Color.white.opacity(0.7))
                    .frame(width: 48, height: 48)
            }
            .accessibilityLabel("設定")
            .padding(.trailing, 8)
        }
        .sheet(isPresented: $showingCode, onDismiss: {
            // 2 台目の追加の案内は 1 回だけ。閉じたあとは、次にすることの案内だけ残す
            if model.setupNotice == .created {
                model.setupNotice = .joined
            }
        }) {
            PairingCodeView(isFirstDevice: model.setupNotice == .created)
        }
        .sheet(isPresented: $showingPrep) {
            CameraPrepView()
        }
        .sheet(isPresented: $showingSettings) {
            SettingsView()
        }
        .onAppear {
            // 1 台目で鍵を作った直後は、続けて 2 台目を追加できるように QR コードを出す
            if model.setupNotice == .created {
                showingCode = true
            }
        }
    }

    /// 設定が済んだ直後にだけ出す、次にすることの案内。
    private var nextStepCard: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Label("準備ができました", systemImage: "checkmark.circle.fill")
                    .font(.headline)
                    .foregroundStyle(Theme.accent)
                Spacer()
                Button {
                    model.setupNotice = nil
                } label: {
                    Image(systemName: "xmark")
                        .font(.footnote.bold())
                        .foregroundStyle(.secondary)
                        .frame(width: 32, height: 32)
                }
                .accessibilityLabel("案内を閉じる")
            }
            Text("見守りたい場所に置く端末で「カメラにする」を、手元の端末で「映像を見る」を押してください。")
                .font(.footnote)
            Text("ほかの端末をつなぐときは、右上の設定から QR コードを表示します。")
                .font(.footnote)
                .foregroundStyle(.secondary)
        }
        .padding(16)
        .background(Theme.accent.opacity(0.14), in: RoundedRectangle(cornerRadius: 20))
        .overlay(RoundedRectangle(cornerRadius: 20).stroke(Theme.accent.opacity(0.5)))
    }
}

/// ホームの大きなボタン。2 つを同じ強さで並べる（どちらが主ということは無い）。
private struct RoleButton: View {
    let systemImage: String
    let title: LocalizedStringKey
    let detail: LocalizedStringKey
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            HStack(spacing: 16) {
                Image(systemName: systemImage)
                    .font(.system(size: 28))
                    .foregroundStyle(Theme.accent)
                    .frame(width: 44)
                VStack(alignment: .leading, spacing: 4) {
                    Text(title)
                        .font(.title2.bold())
                    Text(detail)
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                }
                Spacer()
                Image(systemName: "chevron.right")
                    .foregroundStyle(.secondary)
            }
            .padding(.horizontal, 20)
            .padding(.vertical, 24)
            .background(Theme.panel, in: RoundedRectangle(cornerRadius: 20))
        }
        .buttonStyle(.plain)
    }
}
