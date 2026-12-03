import Foundation
import Network
import Observation

/// いまアプリを開いている端末を探す（Bonjour の `_uchidake-here._udp`）。設定画面の「家の端末」に使う。
@MainActor
@Observable
final class DeviceFinder {
    /// 読めた広告。別の組のものや、同じ端末の重複が混ざっている（`DeviceRoster` が整える）
    private(set) var found: [DeviceAdvert] = []
    /// 探せないときの理由
    private(set) var problem: Problem?

    @ObservationIgnored private var browser: NWBrowser?

    func start() {
        guard browser == nil else { return }
        let parameters = NWParameters()
        #if !targetEnvironment(simulator)
        parameters.includePeerToPeer = true
        #endif
        let browser = NWBrowser(
            for: .bonjourWithTXTRecord(type: PresenceBeacon.serviceType, domain: nil), using: parameters)
        browser.stateUpdateHandler = { [weak self] newState in
            MainActor.assumeIsolated {
                guard let self else { return }
                switch newState {
                case .ready:
                    self.problem = nil
                case .failed(let error):
                    self.problem = .browserFailed(error.localizedDescription)
                case .waiting(let error):
                    // ローカルネットワークの許可が無いときなどはここに来る
                    self.problem = .browserWaiting(error.localizedDescription)
                default:
                    break
                }
            }
        }
        browser.browseResultsChangedHandler = { [weak self] results, _ in
            MainActor.assumeIsolated {
                self?.found = results.compactMap { result in
                    guard case .bonjour(let record) = result.metadata else { return nil }
                    return DeviceAdvert(txt: record.dictionary)
                }
            }
        }
        browser.start(queue: .main)
        self.browser = browser
    }

    func stop() {
        browser?.cancel()
        browser = nil
        found = []
        problem = nil
    }
}
