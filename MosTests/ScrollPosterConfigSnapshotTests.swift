import XCTest
@testable import Mos_Debug

final class ScrollPosterConfigSnapshotTests: XCTestCase {

    private var savedSim = false
    private var savedDead = 1.0
    private var savedApp: Application?

    override func setUp() {
        super.setUp()
        savedSim = Options.shared.scroll.smoothSimTrackpad
        savedDead = Options.shared.scroll.deadZone
        savedApp = ScrollCore.shared.application
    }

    override func tearDown() {
        Options.shared.scroll.smoothSimTrackpad = savedSim
        Options.shared.scroll.deadZone = savedDead
        ScrollCore.shared.application = savedApp
        super.tearDown()
    }

    /// 快照捕获后改动 live Options 不应影响已捕获的值 (证明快照而非实时读)
    func testConfigSnapshot_capturesValuesNotLiveReads() {
        ScrollCore.shared.application = nil
        Options.shared.scroll.smoothSimTrackpad = true
        Options.shared.scroll.deadZone = 7.0

        ScrollPoster.shared.captureConfigSnapshotForTests()

        // 改 live 值, 快照不应跟随
        Options.shared.scroll.smoothSimTrackpad = false
        Options.shared.scroll.deadZone = 1.0

        let snap = ScrollPoster.shared.configSnapshotForTests
        XCTAssertTrue(snap.simTrackpadEnabled, "simTrackpadEnabled 应为捕获时的 true")
        XCTAssertEqual(snap.deadZone, 7.0, "deadZone 应为捕获时的 7.0")
    }
}

// MARK: - 云游戏/串流客户端整行兼容模式

final class ScrollLineCompatTests: XCTestCase {

    override func tearDown() {
        ScrollPoster.shared.captureConfigSnapshotForTests(lineCompat: false)
        super.tearDown()
    }

    func testMatches_knownStreamingClients() {
        XCTAssertTrue(CloudStreamingApplication.matches(bundleIdentifier: "com.boosteroid.macclient"))
        XCTAssertTrue(CloudStreamingApplication.matches(bundleIdentifier: "com.nvidia.gfnpc.mall"))
        XCTAssertTrue(CloudStreamingApplication.matches(bundleIdentifier: "com.blade.shadow-macos"))
        XCTAssertTrue(CloudStreamingApplication.matches(bundleIdentifier: "com.moonlight-stream.Moonlight"))
    }

    func testMatches_regularAppsAreUnaffected() {
        XCTAssertFalse(CloudStreamingApplication.matches(bundleIdentifier: nil))
        XCTAssertFalse(CloudStreamingApplication.matches(bundleIdentifier: ""))
        XCTAssertFalse(CloudStreamingApplication.matches(bundleIdentifier: "com.apple.Safari"))
        XCTAssertFalse(CloudStreamingApplication.matches(bundleIdentifier: "com.google.Chrome"))
        XCTAssertFalse(CloudStreamingApplication.matches(bundleIdentifier: "com.boosteroid.macclient.helper"))
    }

    /// 一格滚轮被拆成很多小帧时, 投递的总行数应等于 lines * speed, 而不是帧数
    func testAccumulator_manySmallFramesSumToWholeLines() {
        var acc = ScrollLineDeltaAccumulator()
        // 一格: 归一化像素 33.6, 原始 1 行; speed 2.7 -> 缓冲 90.72 像素 -> 2.7 行
        acc.calibrate(pixels: 33.6, lines: 1)
        let total = 33.6 * 2.7
        let frameCount = 60
        var posted: Int64 = 0
        var postedEvents = 0
        for _ in 0..<frameCount {
            let lines = acc.consume((y: total / Double(frameCount), x: 0.0))
            XCTAssertEqual(lines.x, 0)
            if lines.y != 0 {
                XCTAssertEqual(lines.y, 1, "每次只应投递整行, 不应一次跳多行")
                postedEvents += 1
            }
            posted += lines.y
        }
        XCTAssertEqual(posted, 2, "2.7 行应投递 2 整行, 余量保留")
        XCTAssertEqual(postedEvents, 2, "60 帧只应产生 2 个事件, 而不是 60 个")
        XCTAssertEqual(acc.remainder.y, 0.7, accuracy: 1e-9)
    }

    func testAccumulator_negativeDirection() {
        var acc = ScrollLineDeltaAccumulator()
        acc.calibrate(pixels: -10, lines: -1)
        XCTAssertEqual(acc.pixelsPerLine, 10)
        XCTAssertEqual(acc.consume((y: -25, x: 0)).y, -2)
        XCTAssertEqual(acc.remainder.y, -0.5, accuracy: 1e-9)
    }

    /// 反向输入时丢弃旧方向余量, 不应先抵消再前进
    func testAccumulator_directionChangeDropsStaleRemainder() {
        var acc = ScrollLineDeltaAccumulator()
        acc.calibrate(pixels: 10, lines: 1)
        XCTAssertEqual(acc.consume((y: 9, x: 0)).y, 0)
        XCTAssertEqual(acc.consume((y: -10, x: 0)).y, -1, "反向一整行应立即生效")
    }

    func testAccumulator_calibrateIgnoresInvalidInput() {
        var acc = ScrollLineDeltaAccumulator()
        acc.calibrate(pixels: 0, lines: 1)
        acc.calibrate(pixels: .nan, lines: 1)
        XCTAssertEqual(acc.pixelsPerLine, ScrollLineDeltaAccumulator.defaultPixelsPerLine)
        // lines 为 0 (仅像素事件) 时按 1 行处理
        acc.calibrate(pixels: 20, lines: 0)
        XCTAssertEqual(acc.pixelsPerLine, 20)
    }

    func testAccumulator_resetClearsRemainder() {
        var acc = ScrollLineDeltaAccumulator()
        acc.calibrate(pixels: 10, lines: 1)
        _ = acc.consume((y: 5, x: 7))
        acc.reset()
        XCTAssertEqual(acc.remainder.y, 0)
        XCTAssertEqual(acc.remainder.x, 0)
    }

    /// 整行模式必须强制关闭模拟触控板 (串流客户端不理解触控板阶段)
    func testConfigSnapshot_lineCompatForcesSimTrackpadOff() {
        let savedSim = Options.shared.scroll.smoothSimTrackpad
        let savedApp = ScrollCore.shared.application
        defer {
            Options.shared.scroll.smoothSimTrackpad = savedSim
            ScrollCore.shared.application = savedApp
        }
        ScrollCore.shared.application = nil
        Options.shared.scroll.smoothSimTrackpad = true

        ScrollPoster.shared.captureConfigSnapshotForTests(lineCompat: true)
        XCTAssertFalse(ScrollPoster.shared.configSnapshotForTests.simTrackpadEnabled)
        XCTAssertTrue(ScrollPoster.shared.lineCompatSnapshotForTests)

        ScrollPoster.shared.captureConfigSnapshotForTests(lineCompat: false)
        XCTAssertTrue(ScrollPoster.shared.configSnapshotForTests.simTrackpadEnabled, "普通应用保持用户设置")
        XCTAssertFalse(ScrollPoster.shared.lineCompatSnapshotForTests)
    }
}
