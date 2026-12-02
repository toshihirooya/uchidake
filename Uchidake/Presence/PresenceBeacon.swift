import Foundation
import Network

/// 「この端末がいます」と、名前と役割を家の中に知らせる（Bonjour の `_uchidake-here._udp`）。
///
/// 運ぶのは TXT レコードだけ。つないできた相手はすぐ切る。
/// 設定画面の一覧のためのもので、うまく動かなくても、カメラや視聴は止めない。
@MainActor
final class PresenceBeacon {
    /// Info.plist の NSBonjourServices と一致させること
    static let serviceType = "_uchidake-here._udp"

    private var listener: NWListener?
    private var advert: DeviceAdvert?
    /// `set` のたびに進める。失敗のあとのやり直しが、古い内容で動かないようにする
    private var generation = 0

    /// 知らせる内容を決める。nil でやめる。前と同じなら何もしない。
    func set(_ advert: DeviceAdvert?) {
        guard advert != self.advert || (advert != nil && listener == nil) else { return }
        generation += 1
        self.advert = advert
        // 動いている待ち受けの広告を書き換えると不安定なので、作り直す（CameraEngine.setAdvert と同じ）
        listener?.stateUpdateHandler = nil
        listener?.cancel()
        listener = nil
        guard let advert else { return }

        let parameters = NWParameters.udp
        #if !targetEnvironment(simulator)
        parameters.includePeerToPeer = true
        #endif
        do {
            let listener = try NWListener(using: parameters)
            listener.service = NWListener.Service(
                name: advert.deviceID, type: Self.serviceType, domain: nil, txtRecord: NWTXTRecord(advert.txt))
            listener.newConnectionHandler = { connection in
                connection.cancel()
            }
            listener.stateUpdateHandler = { [weak self, weak listener] state in
                MainActor.assumeIsolated {
                    guard case .failed(let error) = state, let self, let listener, self.listener === listener else { return }
                    #if DEBUG
                    NSLog("[Uchidake] presence failed=%@", error.localizedDescription)
                    #endif
                    self.retrySoon()
                }
            }
            #if DEBUG
            NSLog("[Uchidake] presence role=%@", advert.role.rawValue)
            #endif
            listener.start(queue: .main)
            self.listener = listener
        } catch {
            #if DEBUG
            NSLog("[Uchidake] presence unavailable=%@", error.localizedDescription)
            #endif
            retrySoon()
        }
    }

    /// 待ち受けが作れなかった・途中で失敗したとき、少し待って同じ内容でやり直す。
    /// 置きっぱなしのカメラが、Wi-Fi の瞬断のあと一覧から消えたままにならないようにする。
    private func retrySoon() {
        listener?.stateUpdateHandler = nil
        listener?.cancel()
        listener = nil
        let failed = generation
        DispatchQueue.main.asyncAfter(deadline: .now() + 3) { [weak self] in
            MainActor.assumeIsolated {
                // 待っているあいだに `set` が呼ばれていたら、そちらに任せる
                guard let self, self.generation == failed, self.listener == nil else { return }
                self.set(self.advert)
            }
        }
    }
}
