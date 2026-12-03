import SwiftUI

/// カメラを始める前の画面。置き方を伝え、名前を付けてもらう。
///
/// 前回カメラだった端末は、開くとそのままカメラに戻るので、ここは通らない。
struct CameraPrepView: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    @AppStorage(DeviceName.storageKey) private var deviceName = ""

    var body: some View {
        ZStack {
            Theme.background.ignoresSafeArea()
            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    Image(systemName: "video.fill")
                        .font(.system(size: 36))
                        .foregroundStyle(Theme.accent)
                    Text("カメラにする")
                        .font(.system(size: 28, weight: .bold, design: .rounded))
                    Text("使っていない iPhone を、見守りたい場所に置きます。充電しながら、アプリを開いたままにしてください。")
                        .font(.callout)
                        .foregroundStyle(.secondary)

                    VStack(alignment: .leading, spacing: 8) {
                        Text("この端末の名前")
                            .font(.headline)
                        TextField("この端末の名前（例: リビング）", text: $deviceName)
                            .textFieldStyle(.roundedBorder)
                            .submitLabel(.done)
                        Text("映像を見る端末に、この名前で出ます。")
                            .font(.footnote)
                            .foregroundStyle(.secondary)
                    }
                    .padding(20)
                    .background(Theme.panel, in: RoundedRectangle(cornerRadius: 20))

                    Button {
                        dismiss()
                        model.startCamera(name: deviceName)
                    } label: {
                        Text("カメラを始める")
                            .font(.headline)
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 8)
                    }
                    .buttonStyle(.borderedProminent)
                    .tint(Theme.accent)
                    .foregroundStyle(.black)

                    Button {
                        dismiss()
                    } label: {
                        Text("やめる")
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 10)
                            .contentShape(Rectangle())
                    }
                    .tint(.secondary)
                }
                .frame(maxWidth: 440)
                .padding(24)
                .frame(maxWidth: .infinity)
            }
            .scrollDismissesKeyboard(.interactively)
        }
        .preferredColorScheme(.dark)
        .onDisappear {
            // 「やめる」で閉じても、変えた名前は残る。ほかの端末に知らせ直す
            model.refreshPresence(inBackground: false)
        }
    }
}
