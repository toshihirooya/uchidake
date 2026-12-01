import XCTest
@testable import Uchidake

/// 端末がいることの広告（`_uchidake-here._udp`）の中身と、設定画面の一覧の組み立て。
final class DevicePresenceTests: XCTestCase {
    private func ad(_ id: String, name: String = "iPhone", role: DeviceRole = .idle, tag: String = "t") -> DeviceAdvert {
        DeviceAdvert(familyTag: tag, deviceID: id, name: name, role: role)
    }

    private var me: DeviceAdvert { ad("me", name: "わたし") }

    // MARK: - TXT レコード

    func testAdvertSurvivesTXT() {
        let advert = DeviceAdvert(familyTag: "t", deviceID: "a", name: "リビング", role: .camera)
        XCTAssertEqual(advert.txt, ["f": "t", "i": "a", "n": "リビング", "m": "c"])
        XCTAssertEqual(DeviceAdvert(txt: advert.txt), advert)
    }

    /// ほかのアプリの広告や、欠けた広告は読めないものとして扱う
    func testBrokenTXTIsNotAnAdvert() {
        XCTAssertNil(DeviceAdvert(txt: [:]))
        XCTAssertNil(DeviceAdvert(txt: ["f": "t", "i": "a", "n": "", "m": "c"]))
        XCTAssertNil(DeviceAdvert(txt: ["f": "t", "i": "", "n": "x", "m": "c"]))
        XCTAssertNil(DeviceAdvert(txt: ["i": "a", "n": "x", "m": "c"]))
    }

    /// 新しい版が足した役割を、古い版は待機中として出す
    func testUnknownRoleIsIdle() {
        XCTAssertEqual(DeviceAdvert(txt: ["f": "t", "i": "a", "n": "x", "m": "x"])?.role, .idle)
        XCTAssertEqual(DeviceAdvert(txt: ["f": "t", "i": "a", "n": "x"])?.role, .idle)
    }

    // MARK: - 一覧

    func testRosterShowsMeEvenWhenNothingIsFound() {
        XCTAssertEqual(
            DeviceRoster.entries(me: me, found: []),
            [RosterEntry(id: "me", name: "わたし", role: .idle, isMe: true)])
    }

    /// 自分の広告（役割が古いままのことがある）が見つかっても、自分は 1 行で、いまの役割で出す
    func testRosterPutsMeFirstOnce() {
        let entries = DeviceRoster.entries(
            me: me, found: [ad("a", name: "あ"), ad("me", name: "古い名前", role: .camera)])
        XCTAssertEqual(entries.map(\.id), ["me", "a"])
        XCTAssertEqual(entries[0], RosterEntry(id: "me", name: "わたし", role: .idle, isMe: true))
        XCTAssertFalse(entries[1].isMe)
    }

    func testRosterDropsOtherFamilies() {
        let entries = DeviceRoster.entries(me: me, found: [ad("a", tag: "other"), ad("b")])
        XCTAssertEqual(entries.map(\.id), ["me", "b"])
    }

    /// 同じ端末が 2 つの経路で見つかったり、広告の作り直しの途中だったりする
    func testRosterMergesSameIDPreferringActiveRole() {
        let entries = DeviceRoster.entries(
            me: me, found: [ad("a", role: .idle), ad("a", role: .camera), ad("a", role: .idle)])
        XCTAssertEqual(entries.count, 2)
        XCTAssertEqual(entries[1].role, .camera)
    }

    func testRosterSortsOthersByNameAndKeepsSameNames() {
        let entries = DeviceRoster.entries(
            me: me,
            found: [ad("1", name: "リビング"), ad("3", name: "iPhone"), ad("2", name: "iPhone"), ad("4", name: "iPad")])
        XCTAssertEqual(entries.dropFirst().map(\.name), ["iPad", "iPhone", "iPhone", "リビング"])
        XCTAssertEqual(entries.dropFirst().map(\.id), ["4", "2", "3", "1"])
    }

    // MARK: - 名前

    func testTidyNameTrimsAndFallsBack() {
        XCTAssertEqual(DeviceName.tidy("  リビング \n", fallback: "iPhone"), "リビング")
        XCTAssertEqual(DeviceName.tidy("", fallback: "iPhone"), "iPhone")
        XCTAssertEqual(DeviceName.tidy(" \n ", fallback: "iPhone"), "iPhone")
    }

    func testTidyNameKeepsTwentyCharacters() {
        XCTAssertEqual(DeviceName.tidy(String(repeating: "あ", count: 25), fallback: "x"), String(repeating: "あ", count: 20))
    }

    /// TXT レコードの 1 項目は 255 バイトまで。絵文字は 1 文字が 25 バイトのことがある
    func testTidyNameFitsInTXTRecord() {
        let name = DeviceName.tidy(String(repeating: "👨‍👩‍👧‍👦", count: 20), fallback: "x")
        XCTAssertFalse(name.isEmpty)
        XCTAssertLessThanOrEqual(name.utf8.count, 200)
        XCTAssertTrue(name.allSatisfy { $0 == "👨‍👩‍👧‍👦" })
    }

    // MARK: - 広告を出すか

    func testAdvertisesWhateverTheRoleInForeground() {
        for role in [DeviceRole.camera, .viewer, .idle] {
            XCTAssertTrue(AppModel.shouldAdvertise(role: role, isWatchingLive: false, inBackground: false))
        }
    }

    /// 背面に回っても動き続けるのは、カメラと、映像を開いて見ている端末だけ
    func testAdvertisesInBackgroundOnlyWhileWorking() {
        XCTAssertTrue(AppModel.shouldAdvertise(role: .camera, isWatchingLive: false, inBackground: true))
        XCTAssertTrue(AppModel.shouldAdvertise(role: .viewer, isWatchingLive: true, inBackground: true))
        XCTAssertFalse(AppModel.shouldAdvertise(role: .viewer, isWatchingLive: false, inBackground: true))
        XCTAssertFalse(AppModel.shouldAdvertise(role: .idle, isWatchingLive: false, inBackground: true))
    }
}
