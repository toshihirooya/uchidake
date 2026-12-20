import Foundation
import UserNotifications

/// カメラが動きを見つけたことを、この端末の通知で知らせる（docs/spec.md の7章）。
///
/// サーバーは使わない。カメラとつながっている見る側が、自分の端末に通知を出す。
/// アプリが前に出ているあいだは、通知は表示されない（画面に出すので要らない）。
struct MotionNotifier {
    /// 「動きがあったら通知する」の設定を覚えるキー
    static let settingKey = "motionNotice"

    /// 動きがあったカメラの名前を渡す。テストでは偽物に差し替える。
    var notify: @MainActor (_ cameraName: String) -> Void

    /// 設定が入っているときだけ、通知を出す本物
    static let system = MotionNotifier { cameraName in
        guard UserDefaults.standard.bool(forKey: settingKey) else { return }
        let content = UNMutableNotificationContent()
        content.title = cameraName
        content.body = String(localized: "動きがありました")
        content.sound = .default
        // 同じカメラの通知は 1 つにまとめる（見ないあいだに積み上がらないように）
        let request = UNNotificationRequest(identifier: "motion-\(cameraName)", content: content, trigger: nil)
        UNUserNotificationCenter.current().add(request)
    }

    /// 通知の許可を求める。すでに決まっていれば、その答えを返す。
    static func requestPermission() async -> Bool {
        (try? await UNUserNotificationCenter.current().requestAuthorization(options: [.alert, .sound])) ?? false
    }

    /// 設定は入っているのに、あとから設定アプリで通知を止められていないか。
    static func isDenied() async -> Bool {
        await UNUserNotificationCenter.current().notificationSettings().authorizationStatus == .denied
    }
}
