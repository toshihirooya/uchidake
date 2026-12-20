import CoreVideo
import XCTest
@testable import Uchidake

/// 動きの検知（カメラ側）と、それを通知にするかの判断（見る側）。
final class MotionTests: XCTestCase {
    private let cells = MotionDetector.columns * MotionDetector.rows

    private func grid(_ value: UInt8) -> [UInt8] {
        [UInt8](repeating: value, count: cells)
    }

    /// 左上から `count` マスだけ明るさを変えた絵
    private func grid(_ value: UInt8, changing count: Int, to other: UInt8) -> [UInt8] {
        var grid = grid(value)
        for index in 0..<count { grid[index] = other }
        return grid
    }

    // MARK: - 絵の比較

    func testFirstPictureIsNotMotion() {
        var detector = MotionDetector()
        XCTAssertFalse(detector.feed(grid(100)))
    }

    func testStillPictureIsNotMotion() {
        var detector = MotionDetector()
        _ = detector.feed(grid(100))
        XCTAssertFalse(detector.feed(grid(100)))
    }

    func testChangedAreaIsMotion() {
        var detector = MotionDetector()
        _ = detector.feed(grid(100))
        XCTAssertTrue(detector.feed(grid(100, changing: cells / 10, to: 180)))
    }

    func testTinyChangeIsNotMotion() {
        var detector = MotionDetector()
        _ = detector.feed(grid(100))
        // 1 マスだけ（虫や映り込み）
        XCTAssertFalse(detector.feed(grid(100, changing: 1, to: 180)))
    }

    func testNoiseIsNotMotion() {
        var detector = MotionDetector()
        _ = detector.feed(grid(100))
        var noisy = grid(100)
        for index in noisy.indices { noisy[index] = index % 2 == 0 ? 104 : 96 }
        XCTAssertFalse(detector.feed(noisy))
    }

    /// 明かりがついた・露出が変わったときは、全体が同じだけ変わる。動きにしない。
    func testWholePictureBrighteningIsNotMotion() {
        var detector = MotionDetector()
        _ = detector.feed(grid(100))
        XCTAssertFalse(detector.feed(grid(160)))
    }

    func testResetForgetsThePreviousPicture() {
        var detector = MotionDetector()
        _ = detector.feed(grid(100))
        detector.reset()
        XCTAssertFalse(detector.feed(grid(100, changing: cells / 2, to: 200)), "カメラを切り替えた直後の絵とは比べない")
    }

    func testPictureOfAnotherSizeIsNotCompared() {
        var detector = MotionDetector()
        _ = detector.feed(grid(100))
        XCTAssertFalse(detector.feed([UInt8](repeating: 200, count: 10)))
    }

    // MARK: - 動いた場所

    /// 指定したマスだけ明るさを変えた絵
    private func grid(_ value: UInt8, changingColumns columns: ClosedRange<Int>, rows: ClosedRange<Int>, to other: UInt8) -> [UInt8] {
        var grid = grid(value)
        for row in rows {
            for column in columns { grid[row * MotionDetector.columns + column] = other }
        }
        return grid
    }

    func testAreaCoversTheChangedCells() {
        var detector = MotionDetector()
        _ = detector.feed(grid(100))
        XCTAssertNil(detector.area)
        // 16×12 のうち、列 4〜7・行 3〜5
        XCTAssertTrue(detector.feed(grid(100, changingColumns: 4...7, rows: 3...5, to: 200)))
        XCTAssertEqual(detector.area, MotionArea(x: 250, y: 250, width: 250, height: 250))
    }

    func testAreaIsForgottenWhenMotionStops() {
        var detector = MotionDetector()
        _ = detector.feed(grid(100))
        let moved = grid(100, changingColumns: 0...3, rows: 0...3, to: 200)
        _ = detector.feed(moved)
        XCTAssertNotNil(detector.area)
        XCTAssertFalse(detector.feed(moved))
        XCTAssertNil(detector.area)
        _ = detector.feed(grid(100))
        detector.reset()
        XCTAssertNil(detector.area)
    }

    /// 画面いっぱいに広げた映像の上で、枠がどこに来るか。
    func testAreaRectOnAFilledScreen() {
        // 縦長の映像（480×640）を、もっと縦長の画面（300×800）いっぱいに出す。
        // 高さに合わせて 600×800 になり、左右が 150 ずつはみ出す。
        let area = MotionArea(x: 500, y: 250, width: 250, height: 500, pictureWidth: 480, pictureHeight: 640)
        let rect = area.rect(in: CGSize(width: 300, height: 800))
        XCTAssertEqual(rect.minX, 150, accuracy: 0.01)
        XCTAssertEqual(rect.minY, 200, accuracy: 0.01)
        XCTAssertEqual(rect.width, 150, accuracy: 0.01)
        XCTAssertEqual(rect.height, 400, accuracy: 0.01)
    }

    func testAreaRectWithoutPictureSizeUsesTheWholeScreen() {
        let area = MotionArea(x: 0, y: 500, width: 1000, height: 500)
        XCTAssertEqual(area.rect(in: CGSize(width: 200, height: 100)), CGRect(x: 0, y: 50, width: 200, height: 50))
    }

    func testStatusMotionAreaSurvivesEncodingAndDecoding() {
        var status = CameraStatus(name: "a", battery: nil, isCharging: false, viewers: 1, usesFrontCamera: false, motions: 2)
        status.motionArea = MotionArea(x: 100, y: 200, width: 300, height: 400, pictureWidth: 480, pictureHeight: 640)
        XCTAssertEqual(MediaPacket(MediaPacket.status(status).encoded()), .status(status))
    }

    // MARK: - 知らせる間隔

    func testFirstMotionRaisesTheAlarm() {
        var alarm = MotionAlarm()
        XCTAssertFalse(alarm.update(moved: false, at: 0))
        XCTAssertTrue(alarm.update(moved: true, at: 1))
    }

    func testContinuousMotionRaisesOnlyOnce() {
        var alarm = MotionAlarm()
        XCTAssertTrue(alarm.update(moved: true, at: 0))
        for second in 1...120 {
            XCTAssertFalse(alarm.update(moved: true, at: Double(second)))
        }
    }

    func testMotionAfterQuietRaisesAgain() {
        var alarm = MotionAlarm()
        XCTAssertTrue(alarm.update(moved: true, at: 0))
        XCTAssertFalse(alarm.update(moved: true, at: MotionAlarm.quietTime - 1), "静かな時間が足りない")
        // 最後の動きから数え直す
        XCTAssertFalse(alarm.update(moved: true, at: MotionAlarm.quietTime + 5))
        XCTAssertTrue(alarm.update(moved: true, at: MotionAlarm.quietTime * 2 + 5))
    }

    // MARK: - 絵を小さくする

    func testGridFromBGRAFrame() throws {
        var created: CVPixelBuffer?
        CVPixelBufferCreate(nil, 64, 48, kCVPixelFormatType_32BGRA, nil, &created)
        let buffer = try XCTUnwrap(created)
        CVPixelBufferLockBaseAddress(buffer, [])
        let base = try XCTUnwrap(CVPixelBufferGetBaseAddress(buffer))
        let bytesPerRow = CVPixelBufferGetBytesPerRow(buffer)
        // 左半分を暗く、右半分を明るく塗る
        for y in 0..<48 {
            let row = base.advanced(by: y * bytesPerRow).assumingMemoryBound(to: UInt8.self)
            for x in 0..<64 {
                let value: UInt8 = x < 32 ? 20 : 220
                row[x * 4] = value; row[x * 4 + 1] = value; row[x * 4 + 2] = value; row[x * 4 + 3] = 255
            }
        }
        CVPixelBufferUnlockBaseAddress(buffer, [])

        let grid = try XCTUnwrap(MotionDetector.grid(from: buffer))
        XCTAssertEqual(grid.count, cells)
        XCTAssertEqual(grid[0], 20)
        XCTAssertEqual(grid[MotionDetector.columns - 1], 220)
        XCTAssertEqual(grid[cells - 1], 220)
    }

    // MARK: - 見る側

    func testFirstCountIsOnlyRemembered() {
        var watch = MotionWatch()
        XCTAssertFalse(watch.update(count: 5), "つなぐ前の動きは知らせない")
    }

    func testIncreasedCountIsNews() {
        var watch = MotionWatch()
        _ = watch.update(count: 5)
        XCTAssertFalse(watch.update(count: 5))
        XCTAssertTrue(watch.update(count: 6))
        XCTAssertFalse(watch.update(count: 6), "同じ知らせは 1 回だけ")
    }

    /// カメラを始め直すと、数は 0 に戻る。
    func testRestartedCameraIsOnlyRemembered() {
        var watch = MotionWatch()
        _ = watch.update(count: 5)
        XCTAssertFalse(watch.update(count: 0))
        XCTAssertTrue(watch.update(count: 1))
    }

    // MARK: - パケット

    func testStatusWithoutMotionsDecodesAsZero() throws {
        let old = #"{"name":"リビング","battery":80,"isCharging":true,"viewers":2,"usesFrontCamera":false,"recorders":1}"#
        var data = Data([5]); data.append(Data(old.utf8))
        guard case .status(let status) = MediaPacket(data) else { return XCTFail() }
        XCTAssertEqual(status.motions, 0)
        XCTAssertNil(status.motionArea)
        XCTAssertEqual(status.recorders, 1)
    }

    func testStatusMotionsSurvivesEncodingAndDecoding() {
        let status = CameraStatus(name: "a", battery: nil, isCharging: false, viewers: 1, usesFrontCamera: false, motions: 7)
        XCTAssertEqual(MediaPacket(MediaPacket.status(status).encoded()), .status(status))
    }
}

/// 見る側が、カメラの状態から動きを拾って通知に回すまで。
@MainActor
final class ViewerSessionMotionTests: XCTestCase {
    private final class Notices {
        var cameras: [String] = []
    }

    private func status(motions: Int) -> MediaPacket {
        .status(CameraStatus(name: "テスト", battery: nil, isCharging: true, viewers: 1, usesFrontCamera: false, motions: motions))
    }

    private func waitUntil(_ description: String, _ condition: () -> Bool) async throws {
        for _ in 0..<500 {
            if condition() { return }
            try await Task.sleep(nanoseconds: 10_000_000)
        }
        XCTFail("待ちきれなかった: \(description)")
    }

    func testNewMotionIsNotifiedOnce() async throws {
        let notices = Notices()
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent("ViewerSessionMotionTests-\(UUID().uuidString)")
        // つながらない宛先で作り、start() しない
        let session = ViewerSession(
            camera: CameraFinder.FoundCamera(name: "テスト", endpoint: .hostPort(host: "127.0.0.1", port: 9)),
            key: Data(count: 32),
            saver: MediaSaver(directory: directory),
            motionNotifier: MotionNotifier { notices.cameras.append($0) })

        // つないだ時点の回数は、覚えるだけ
        session.receiveForTesting(status(motions: 3))
        try await waitUntil("状態が届く") { session.status?.motions == 3 }
        XCTAssertEqual(notices.cameras, [])
        XCTAssertFalse(session.showsMotion)

        session.receiveForTesting(status(motions: 4))
        session.receiveForTesting(status(motions: 4))  // 2 秒ごとに同じ値が届く
        try await waitUntil("動きが届く") { session.showsMotion }
        XCTAssertEqual(notices.cameras, ["テスト"])

        session.stop()
    }
}
