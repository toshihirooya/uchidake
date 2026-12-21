import SwiftUI

/// 設定。この端末の名前、家の端末の一覧、端末の追加、家族プラン、設定のやり直し。
struct SettingsView: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    @AppStorage(DeviceName.storageKey) private var deviceName = ""
    @State private var finder = DeviceFinder()
    @State private var showingCode = false
    @State private var showingPlan = false
    @State private var confirmingReset = false

    var body: some View {
        ZStack {
            Theme.background.ignoresSafeArea()
            ScrollView {
                VStack(alignment: .leading, spacing: 20) {
                    HStack {
                        Text("設定")
                            .font(.system(size: 28, weight: .bold, design: .rounded))
                        Spacer()
                        Button("閉じる") {
                            dismiss()
                        }
                        .tint(Theme.accent)
                    }

                    nameCard
                    devicesCard
                    addDeviceCard
                    familyPlanCard

                    Button("設定をやり直す") {
                        confirmingReset = true
                    }
                    .font(.footnote)
                    .tint(.secondary)
                    .frame(maxWidth: .infinity)
                }
                .frame(maxWidth: 440)
                .padding(24)
                .frame(maxWidth: .infinity)
            }
            .scrollDismissesKeyboard(.interactively)
        }
        .preferredColorScheme(.dark)
        .onAppear {
            finder.start()
        }
        .onDisappear {
            finder.stop()
            // 変えた名前を、ほかの端末に知らせ直す
            model.refreshPresence(inBackground: false)
        }
        .sheet(isPresented: $showingCode) {
            PairingCodeView(isFirstDevice: false)
        }
        .sheet(isPresented: $showingPlan) {
            FamilyPlanView()
        }
        .confirmationDialog(
            "この端末の鍵を消して、最初の設定からやり直します。",
            isPresented: $confirmingReset, titleVisibility: .visible
        ) {
            Button("鍵を消してやり直す", role: .destructive) {
                dismiss()
                model.resetKey()
            }
            Button("やめる", role: .cancel) {}
        } message: {
            Text("ほかの端末とは、同じ QR コードで設定し直すまでつながらなくなります。")
        }
    }

    /// 一覧に出す行。自分の行は、打っている途中の名前をそのまま映す。
    private var entries: [RosterEntry] {
        guard var me = model.myAdvert else { return [] }
        me.name = DeviceName.tidy(deviceName, fallback: DeviceName.fallback)
        return DeviceRoster.entries(me: me, found: finder.found)
    }

    private var nameCard: some View {
        VStack(alignment: .leading, spacing: 12) {
            Label("この端末の名前", systemImage: "pencil")
                .font(.title3.bold())
            TextField("この端末の名前（例: リビング）", text: $deviceName)
                .textFieldStyle(.roundedBorder)
                .submitLabel(.done)
                .onSubmit {
                    model.refreshPresence(inBackground: false)
                }
            Text("見守る場所や使う人の名前を付けると、一覧で見分けられます。")
                .font(.footnote)
                .foregroundStyle(.secondary)
        }
        .padding(20)
        .background(Theme.panel, in: RoundedRectangle(cornerRadius: 20))
    }

    private var devicesCard: some View {
        let entries = entries
        return VStack(alignment: .leading, spacing: 12) {
            Label("家の端末", systemImage: "house.fill")
                .font(.title3.bold())

            VStack(spacing: 0) {
                ForEach(entries) { entry in
                    DeviceRow(entry: entry)
                    if entry.id != entries.last?.id {
                        Divider()
                    }
                }
            }

            if let problem = finder.problem {
                Text(problem.message)
                    .font(.footnote)
                    .foregroundStyle(Theme.warning)
            } else if entries.count <= 1 {
                Text("ほかの端末は見つかっていません。同じ Wi-Fi で、アプリを開いている端末だけが出ます。")
                    .font(.footnote)
                    .foregroundStyle(.secondary)
            } else {
                Text("アプリを開いている端末だけが出ます")
                    .font(.footnote)
                    .foregroundStyle(.secondary)
            }
        }
        .padding(20)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Theme.panel, in: RoundedRectangle(cornerRadius: 20))
    }

    private var addDeviceCard: some View {
        VStack(alignment: .leading, spacing: 12) {
            Label("端末を追加", systemImage: "qrcode")
                .font(.title3.bold())
            Text("もう 1 台の iPhone / iPad をつなぐときは、この端末に QR コードを表示して、追加する端末で読み取ります。")
                .font(.footnote)
                .foregroundStyle(.secondary)
            Button {
                showingCode = true
            } label: {
                Text("QR コードを表示")
                    .font(.headline)
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 6)
            }
            .buttonStyle(.bordered)
            .tint(Theme.accent)
        }
        .padding(20)
        .background(Theme.panel, in: RoundedRectangle(cornerRadius: 20))
    }

    private var familyPlanCard: some View {
        VStack(alignment: .leading, spacing: 12) {
            Label("家族プラン", systemImage: "person.3.fill")
                .font(.title3.bold())
            Text(model.plan.isActive
                 ? "家族プランが有効です" as LocalizedStringKey
                 : "1 台のカメラを同時に 4 台まで見られ、カメラを 2 台以上使えます。")
                .font(.footnote)
                .foregroundStyle(model.plan.isActive ? Theme.accent : .secondary)
            Button {
                showingPlan = true
            } label: {
                Text(model.plan.isActive ? "内容を見る" as LocalizedStringKey : "家族プランを見る")
                    .font(.headline)
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 6)
            }
            .buttonStyle(.bordered)
            .tint(Theme.accent)
        }
        .padding(20)
        .background(Theme.panel, in: RoundedRectangle(cornerRadius: 20))
    }
}

/// 「家の端末」の 1 行。名前と、いまの役割。
private struct DeviceRow: View {
    let entry: RosterEntry

    private var symbol: String {
        switch entry.role {
        case .camera: "video.fill"
        case .viewer: "eye.fill"
        case .idle: "iphone"
        }
    }

    private var roleName: LocalizedStringKey {
        switch entry.role {
        case .camera: "カメラ"
        case .viewer: "ディスプレイ"
        case .idle: "待機中"
        }
    }

    var body: some View {
        HStack(spacing: 12) {
            Image(systemName: symbol)
                .foregroundStyle(entry.role == .idle ? Color.secondary : Theme.accent)
                .frame(width: 28)
            VStack(alignment: .leading, spacing: 2) {
                Text(verbatim: entry.name)
                    .font(.body.weight(.semibold))
                if entry.isMe {
                    Text("この端末")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
            }
            Spacer()
            Text(roleName)
                .font(.subheadline)
                .foregroundStyle(entry.role == .idle ? Color.secondary : Theme.accent)
        }
        .padding(.vertical, 10)
        .accessibilityElement(children: .combine)
    }
}
