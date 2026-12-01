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

    /// 知らせる内容を決める。nil でやめる。前と同じなら何もしない。
    func set(_ advert: DeviceAdvert?) {
        guard advert != self.advert else { return }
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
            #if DEBUG
            listener.stateUpdateHandler = { state in
                switch state {
                case .failed(let error), .waiting(let error):
                    NSLog("[Uchidake] presence problem=%@", error.localizedDescription)
                default:
                    break
                }
            }
            NSLog("[Uchidake] presence role=%@", advert.role.rawValue)
            #endif
            listener.start(queue: .main)
            self.listener = listener
        } catch {
            #if DEBUG
            NSLog("[Uchidake] presence unavailable=%@", error.localizedDescription)
            #endif
        }
    }
}
