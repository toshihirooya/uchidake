import Observation
import SwiftUI

@main
struct UchidakeApp: App {
    @State private var model = AppModel()

    var body: some Scene {
        WindowGroup {
            RootView()
                .environment(model)
                .preferredColorScheme(.dark)
                .onAppear {
                    #if DEBUG
                    model.applyDebugLaunchOptions()
                    #endif
                    model.plan.start()
                    model.resumeLastRole()
                    Task { await model.saver.recoverLeftovers() }
                }
        }
    }
}

/// いまどの画面にいるか（最初の画面・カメラ・見る側）と、端末どうしで共有する鍵。
@MainActor
@Observable
final class AppModel {
    enum Mode {
        case home
        case camera(CameraStation)
        case viewer(CameraFinder)
    }

    private static let lastRoleKey = "lastRole"

    /// 写真と動画を「写真」に入れる。見る画面より長く生きるので、アプリ全体で 1 つ持つ。
    let saver = MediaSaver()
    /// 家族プランの購入と、この端末で有効かどうか
    let plan = FamilyPlanStore()

    private(set) var mode: Mode = .home
    /// 端末どうしで共有する鍵。未設定なら nil。
    private(set) var key: Data? = PairingKey.load()
    /// 検証用: 見る側で、最初に見つかったカメラを自動で開く
    private(set) var opensFirstCamera = false
    /// 検証用: 最初に開いたカメラで、写真を 1 枚撮る
    private(set) var autoPhoto = false
    /// 検証用: 最初に開いたカメラで、この秒数だけ録画する
    private(set) var autoRecordSeconds: Double?

    /// 見る側で、カメラの映像を開いているか（背面に回っても動き続ける）
    var isWatchingLive = false

    @ObservationIgnored private var didResume = false
    @ObservationIgnored private let beacon = PresenceBeacon()

    var hasKey: Bool { key != nil }
    /// 設定が済んだ直後か。最初の画面で、次にすることを案内するために使う。
    var setupNotice: SetupNotice?

    enum SetupNotice {
        /// この端末で鍵を作った（1 台目）。続けて 2 台目を追加してもらう。
        case created
        /// ほかの端末の QR コードを読み取った（2 台目以降）。
        case joined
    }

    /// 最初の 1 台として、新しい鍵を作る。
    func createKey() -> Bool {
        guard let generated = PairingKey.generate(), adopt(generated) else { return false }
        setupNotice = .created
        return true
    }

    /// ほかの端末の QR コードから読み取った鍵を使う。
    func adoptKey(fromCode code: String) -> Bool {
        guard let scanned = PairingKey.key(fromCode: code), adopt(scanned) else { return false }
        setupNotice = .joined
        return true
    }

    private func adopt(_ newKey: Data) -> Bool {
        guard PairingKey.save(newKey) else { return false }
        key = newKey
        return true
    }

    /// この端末の鍵を消して、最初の設定からやり直す。
    func resetKey() {
        backHome()
        PairingKey.delete()
        key = nil
        setupNotice = nil
    }

    /// この端末をカメラにする。
    func startCamera(name: String) {
        guard let key else { return }
        let cameraName = DeviceName.tidy(name, fallback: DeviceName.fallback)
        let station = CameraStation(name: cameraName, key: key, plan: plan)
        mode = .camera(station)
        // 次に開いたとき、同じ名前のカメラとして戻れるように覚えておく
        UserDefaults.standard.set("camera", forKey: Self.lastRoleKey)
        UserDefaults.standard.set(cameraName, forKey: DeviceName.storageKey)
        // カメラは開いたままで使うので、画面の自動ロックを止める
        UIApplication.shared.isIdleTimerDisabled = true
    }

    /// カメラの映像を見る側になる。
    func startViewer() {
        guard key != nil else { return }
        mode = .viewer(CameraFinder())
    }

    func backHome() {
        switch mode {
        case .camera(let station): station.stop()
        case .viewer(let finder): finder.stop()
        case .home: break
        }
        mode = .home
        isWatchingLive = false
        UserDefaults.standard.removeObject(forKey: Self.lastRoleKey)
        UIApplication.shared.isIdleTimerDisabled = false
    }

    /// 前回カメラとして使っていた端末は、開いたらそのままカメラとして動かす。
    /// 再起動やアプリの終了のあと、開くだけで見守りに戻れるようにするため。
    func resumeLastRole() {
        guard !didResume else { return }
        didResume = true
        guard case .home = mode, hasKey,
              UserDefaults.standard.string(forKey: Self.lastRoleKey) == "camera" else { return }
        startCamera(name: DeviceName.current)
    }

    // MARK: - この端末がいることの広告（docs/spec.md の3章）

    /// いまの役割。設定画面の「家の端末」に、ほかの端末から見える。
    var presenceRole: DeviceRole {
        switch mode {
        case .camera(let station): station.phase == .running ? .camera : .idle
        case .viewer: .viewer
        case .home: .idle
        }
    }

    /// ほかの端末に知らせる内容。鍵が無ければ nil。
    var myAdvert: DeviceAdvert? {
        guard let key else { return nil }
        return DeviceAdvert(
            familyTag: CameraAdvert.familyTag(key: key), deviceID: DeviceIdentity.id(),
            name: DeviceName.current, role: presenceRole)
    }

    /// 背面に回ったら知らせるのをやめる。カメラと、映像を開いて見ている端末は、背面でも動いているので続ける。
    nonisolated static func shouldAdvertise(role: DeviceRole, isWatchingLive: Bool, inBackground: Bool) -> Bool {
        guard inBackground else { return true }
        switch role {
        case .camera: return true
        case .viewer: return isWatchingLive
        case .idle: return false
        }
    }

    /// 役割・名前・前面か背面かが変わったときに呼ぶ。
    func refreshPresence(inBackground: Bool) {
        guard let advert = myAdvert,
              Self.shouldAdvertise(role: advert.role, isWatchingLive: isWatchingLive, inBackground: inBackground) else {
            beacon.set(nil)
            return
        }
        beacon.set(advert)
    }

    // MARK: - 検証用（docs/spec.md の9章）

    #if DEBUG
    func applyDebugLaunchOptions() {
        guard !didResume else { return }
        let defaults = UserDefaults.standard
        let autoKey = defaults.string(forKey: "autoKey").flatMap(PairingKey.key(base64URL:))
        let role = defaults.string(forKey: "autoRole")
        autoPhoto = defaults.bool(forKey: "autoPhoto")
        if let seconds = defaults.string(forKey: "autoRecord").flatMap(Double.init), seconds > 0 {
            autoRecordSeconds = seconds
        }
        // `-autoPlan family` / `-autoPlan free`: StoreKit を通さずに、家族プランの有無を決める
        switch defaults.string(forKey: "autoPlan") {
        case "family": plan.debugOverride = true
        case "free": plan.debugOverride = false
        default: break
        }
        guard autoKey != nil || role != nil else { return }
        didResume = true
        Task {
            if let autoKey {
                _ = adopt(autoKey)
            }
            switch role {
            case "camera":
                startCamera(name: defaults.string(forKey: "autoName") ?? DeviceName.current)
            case "viewer":
                opensFirstCamera = true
                startViewer()
            default:
                break
            }
        }
    }

    /// `-autoPhoto` と `-autoRecord` を 1 回だけ渡す（2 台目以降に開いたカメラでは何もしない）。
    func takeDebugCaptureOptions() -> (photo: Bool, recordSeconds: Double?) {
        defer {
            autoPhoto = false
            autoRecordSeconds = nil
        }
        return (autoPhoto, autoRecordSeconds)
    }
    #endif
}

struct RootView: View {
    @Environment(AppModel.self) private var model
    @Environment(\.scenePhase) private var scenePhase

    var body: some View {
        Group {
            if !model.hasKey {
                SetupView()
            } else {
                switch model.mode {
                case .home:
                    HomeView()
                case .camera(let station):
                    CameraView(station: station)
                case .viewer(let finder):
                    ViewerListView(finder: finder)
                }
            }
        }
        // この端末がいることと役割を、家の中に知らせ続ける
        .onAppear { refreshPresence() }
        .onChange(of: model.hasKey) { refreshPresence() }
        .onChange(of: model.presenceRole) { refreshPresence() }
        .onChange(of: model.isWatchingLive) { refreshPresence() }
        .onChange(of: scenePhase) { refreshPresence() }
    }

    private func refreshPresence() {
        model.refreshPresence(inBackground: scenePhase == .background)
    }
}

/// 画面共通の見た目。暗い部屋で使うことが多いので、暗い配色にする。
enum Theme {
    static let background = Color(red: 0.07, green: 0.08, blue: 0.11)
    static let panel = Color(red: 0.13, green: 0.15, blue: 0.20)
    static let accent = Color(red: 0.42, green: 0.80, blue: 0.68)
    static let warning = Color(red: 1.0, green: 0.72, blue: 0.30)
    static let recording = Color(red: 0.95, green: 0.30, blue: 0.30)
}
