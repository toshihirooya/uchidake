import Foundation
import UIKit

/// 端末がいま何をしているか。設定画面の「家の端末」に出す。
enum DeviceRole: String {
    /// カメラとして撮っている
    case camera = "c"
    /// 見る側（カメラを探している最中も、見ている最中も）
    case viewer = "v"
    /// どちらでもない（ホームや設定画面を開いている）
    case idle = "h"
}

/// 端末がいることを知らせる広告（`_uchidake-here._udp`）の TXT レコードに載せる情報（docs/spec.md の3章）。
///
/// カメラ用の広告（`CameraAdvert`）とは別物。こちらは一覧に出すためだけに使い、つなぐ相手は決めない。
struct DeviceAdvert: Equatable {
    /// 組の目印。`CameraAdvert.familyTag(key:)` と同じ値
    var familyTag: String
    /// この端末の ID
    var deviceID: String
    /// 端末の名前
    var name: String
    var role: DeviceRole

    init(familyTag: String, deviceID: String, name: String, role: DeviceRole) {
        self.familyTag = familyTag
        self.deviceID = deviceID
        self.name = name
        self.role = role
    }

    /// 欠けていれば nil（ほかのアプリの広告など）。知らない役割は、待機中として読む（あとの版が役割を足せるように）。
    init?(txt: [String: String]) {
        guard let familyTag = txt["f"], !familyTag.isEmpty,
              let deviceID = txt["i"], !deviceID.isEmpty,
              let name = txt["n"], !name.isEmpty else { return nil }
        self.init(
            familyTag: familyTag, deviceID: deviceID, name: name,
            role: txt["m"].flatMap(DeviceRole.init(rawValue:)) ?? .idle)
    }

    var txt: [String: String] {
        ["f": familyTag, "i": deviceID, "n": name, "m": role.rawValue]
    }
}

/// 「家の端末」の 1 行。
struct RosterEntry: Identifiable, Equatable {
    let id: String
    let name: String
    let role: DeviceRole
    /// この端末自身か
    let isMe: Bool
}

enum DeviceRoster {
    /// 一覧に出す行を作る。
    ///
    /// - 自分はいちばん上に、いまの内容で 1 行だけ出す（自分の広告が見つかっていなくても、見つかった広告が古くても）。
    /// - ほかの端末は、同じ組のものだけ。同じ ID は 1 行にまとめ、名前の順に並べる。
    static func entries(me: DeviceAdvert, found: [DeviceAdvert]) -> [RosterEntry] {
        var others: [String: DeviceAdvert] = [:]
        for advert in found where advert.familyTag == me.familyTag && advert.deviceID != me.deviceID {
            // 同じ端末の広告が食い違うのは、役割が変わって作り直している途中。動いているほうを出す
            if let known = others[advert.deviceID], known.role != .idle || advert.role == .idle { continue }
            others[advert.deviceID] = advert
        }
        let rows = others.values
            .sorted { ($0.name, $0.deviceID) < ($1.name, $1.deviceID) }
            .map { RosterEntry(id: $0.deviceID, name: $0.name, role: $0.role, isMe: false) }
        return [RosterEntry(id: me.deviceID, name: me.name, role: me.role, isMe: true)] + rows
    }
}

/// 端末の名前。カメラにしたときの名前（見る側の一覧に出る名前）にも、同じものを使う。
enum DeviceName {
    /// 前は「カメラの名前」だった。付けてあった名前を引き継ぐために、保存先は変えない
    static let storageKey = "cameraName"
    static let maxLength = 20
    /// TXT レコードの 1 項目（255 バイト）に収めるための上限
    static let maxBytes = 200

    /// 名前を付けていないときの名前（「iPhone」「iPad」）。iOS は、利用者が付けた端末名をアプリに渡さない。
    @MainActor static var fallback: String { UIDevice.current.model }

    /// 前後の空白を落とし、長すぎれば切る。空なら `fallback`。
    static func tidy(_ raw: String, fallback: String) -> String {
        var name = String(raw.trimmingCharacters(in: .whitespacesAndNewlines).prefix(maxLength))
        while name.utf8.count > maxBytes {
            name.removeLast()
        }
        name = name.trimmingCharacters(in: .whitespacesAndNewlines)
        return name.isEmpty ? fallback : name
    }

    /// いま保存されている名前（整えたもの）。
    @MainActor static var current: String {
        tidy(UserDefaults.standard.string(forKey: storageKey) ?? "", fallback: fallback)
    }
}

enum DeviceIdentity {
    /// この端末の ID。最初に使ったときに作って、覚えておく。カメラ用の広告の `i` と同じ値。
    static func id() -> String {
        let defaults = UserDefaults.standard
        if let saved = defaults.string(forKey: "cameraDeviceID") { return saved }
        let created = UUID().uuidString
        defaults.set(created, forKey: "cameraDeviceID")
        return created
    }
}
