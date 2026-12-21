import CoreVideo
import Foundation

/// 映像に動きがあるかを、前の絵との差で見る（docs/spec.md の6章）。
///
/// 絵を粗いマス目の明るさにしてから比べる。細かい雑音はマスの中でならされる。
/// 撮影用のキューの上で使う。
struct MotionDetector {
    static let columns = 16
    static let rows = 12
    /// 1 マスの中で、縦横それぞれこの数だけ点を拾って平均する
    private static let samples = 4
    /// 明るさ（0〜255）がこれより大きく変わったマスを「変わった」と数える
    private static let cellThreshold = 20
    /// 変わったマスがこの数以上なら動き。1〜2 マスの小さな変化（虫、映り込み）は拾わない
    private static let minimumChangedCells = 4

    private var previous: [UInt8]?
    /// 最後に渡した絵で動いていた場所。動いていなければ nil。絵の大きさは入っていない。
    private(set) var area: MotionArea?

    /// 前の絵を忘れる。カメラの前後や向きが変わったときに呼ぶ（別の絵と比べないため）。
    mutating func reset() {
        previous = nil
        area = nil
    }

    /// 新しい絵を渡す。前の絵から動いていたら true。
    mutating func feed(_ grid: [UInt8]) -> Bool {
        defer { previous = grid }
        area = nil
        guard let previous, previous.count == grid.count, grid.count == Self.columns * Self.rows else { return false }

        // 明かりがついた・露出が変わったときは、全体が同じだけ変わる。その分は引いてから比べる。
        var total = 0
        for index in grid.indices {
            total += Int(grid[index]) - Int(previous[index])
        }
        let shift = total / grid.count

        // 変わったマスを数えながら、それらを囲む範囲も覚える
        var changed = 0
        var (minColumn, maxColumn, minRow, maxRow) = (Self.columns, -1, Self.rows, -1)
        for index in grid.indices where abs(Int(grid[index]) - Int(previous[index]) - shift) > Self.cellThreshold {
            changed += 1
            let (row, column) = (index / Self.columns, index % Self.columns)
            minColumn = min(minColumn, column); maxColumn = max(maxColumn, column)
            minRow = min(minRow, row); maxRow = max(maxRow, row)
        }
        guard changed >= Self.minimumChangedCells else { return false }
        area = MotionArea(
            x: minColumn * 1000 / Self.columns, y: minRow * 1000 / Self.rows,
            width: (maxColumn - minColumn + 1) * 1000 / Self.columns,
            height: (maxRow - minRow + 1) * 1000 / Self.rows)
        return true
    }

    /// 1 コマを、マス目ごとの明るさにする。読めない形式なら nil。
    static func grid(from pixelBuffer: CVPixelBuffer) -> [UInt8]? {
        // 実機のカメラは輝度と色が別の面（輝度だけ読む）。シミュレータのテスト画像は BGRA（緑を明るさの代わりにする）。
        let step: Int
        let offset: Int
        let isPlanar: Bool
        switch CVPixelBufferGetPixelFormatType(pixelBuffer) {
        case kCVPixelFormatType_420YpCbCr8BiPlanarVideoRange, kCVPixelFormatType_420YpCbCr8BiPlanarFullRange:
            (step, offset, isPlanar) = (1, 0, true)
        case kCVPixelFormatType_32BGRA:
            (step, offset, isPlanar) = (4, 1, false)
        default:
            return nil
        }

        CVPixelBufferLockBaseAddress(pixelBuffer, .readOnly)
        defer { CVPixelBufferUnlockBaseAddress(pixelBuffer, .readOnly) }
        let width = isPlanar ? CVPixelBufferGetWidthOfPlane(pixelBuffer, 0) : CVPixelBufferGetWidth(pixelBuffer)
        let height = isPlanar ? CVPixelBufferGetHeightOfPlane(pixelBuffer, 0) : CVPixelBufferGetHeight(pixelBuffer)
        let bytesPerRow = isPlanar
            ? CVPixelBufferGetBytesPerRowOfPlane(pixelBuffer, 0) : CVPixelBufferGetBytesPerRow(pixelBuffer)
        let address = isPlanar
            ? CVPixelBufferGetBaseAddressOfPlane(pixelBuffer, 0) : CVPixelBufferGetBaseAddress(pixelBuffer)
        guard let address, width >= columns * samples, height >= rows * samples else { return nil }
        let bytes = address.assumingMemoryBound(to: UInt8.self)

        var grid = [UInt8](repeating: 0, count: columns * rows)
        let pointsAcross = columns * samples
        let pointsDown = rows * samples
        for row in 0..<rows {
            for column in 0..<columns {
                var sum = 0
                for j in 0..<samples {
                    let y = ((row * samples + j) * 2 + 1) * height / (pointsDown * 2)
                    for i in 0..<samples {
                        let x = ((column * samples + i) * 2 + 1) * width / (pointsAcross * 2)
                        sum += Int(bytes[y * bytesPerRow + x * step + offset])
                    }
                }
                grid[row * columns + column] = UInt8(sum / (samples * samples))
            }
        }
        return grid
    }
}

/// 映像の中の、動いていた場所。変わったマスを囲む四角。
///
/// 位置と大きさは、絵の左上を原点にした千分率（0〜1000）。絵の大きさ（ピクセル）は、
/// 見る側が画面いっぱいに広げた映像の上に重ねるときに、縦横の比を知るために付ける。
struct MotionArea: Codable, Equatable {
    var x: Int
    var y: Int
    var width: Int
    var height: Int
    var pictureWidth = 0
    var pictureHeight = 0

    /// 画面いっぱいに広げた（はみ出す分は切れる）映像の上での、この場所。
    /// 絵の大きさが分からなければ、画面全体を絵として扱う。
    func rect(in screen: CGSize) -> CGRect {
        var shown = CGRect(origin: .zero, size: screen)
        if pictureWidth > 0, pictureHeight > 0, screen.width > 0, screen.height > 0 {
            let scale = max(screen.width / CGFloat(pictureWidth), screen.height / CGFloat(pictureHeight))
            let size = CGSize(width: CGFloat(pictureWidth) * scale, height: CGFloat(pictureHeight) * scale)
            shown = CGRect(x: (screen.width - size.width) / 2, y: (screen.height - size.height) / 2,
                           width: size.width, height: size.height)
        }
        return CGRect(
            x: shown.minX + shown.width * CGFloat(x) / 1000, y: shown.minY + shown.height * CGFloat(y) / 1000,
            width: shown.width * CGFloat(width) / 1000, height: shown.height * CGFloat(height) / 1000)
    }
}

/// 動きを、見る側に知らせる「出来事」にまとめる。
///
/// 動き続けているあいだは 1 回だけ知らせる。静かな時間がしばらく続いたあとの動きが、次の出来事になる。
struct MotionAlarm {
    /// これだけ動きが無かったあとの動きを、新しい出来事として知らせる
    static let quietTime: TimeInterval = 30

    private var lastMotion: TimeInterval?

    /// - Returns: 見る側に知らせる動きなら true
    mutating func update(moved: Bool, at time: TimeInterval) -> Bool {
        guard moved else { return false }
        defer { lastMotion = time }
        guard let lastMotion else { return true }
        return time - lastMotion >= Self.quietTime
    }
}

/// 見る側で、カメラの状態に載ってくる「動きの回数」から、新しい動きを見つける。
struct MotionWatch {
    private var last: Int?

    /// - Returns: 前に見たときより増えていたら true。最初の値と、減った値（カメラを始め直した）は覚えるだけ。
    mutating func update(count: Int) -> Bool {
        defer { last = count }
        guard let last else { return false }
        return count > last
    }
}
