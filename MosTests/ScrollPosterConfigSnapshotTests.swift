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

    func testMatches_knownStreamingAndLineCompatClients() {
        XCTAssertTrue(CloudStreamingApplication.matches(bundleIdentifier: "com.boosteroid.macclient"))
        XCTAssertTrue(CloudStreamingApplication.matches(bundleIdentifier: "com.nvidia.gfnpc.mall"))
        XCTAssertTrue(CloudStreamingApplication.matches(bundleIdentifier: "com.blade.shadow-macos"))
        XCTAssertTrue(CloudStreamingApplication.matches(bundleIdentifier: "com.moonlight-stream.Moonlight"))
        XCTAssertTrue(CloudStreamingApplication.matches(bundleIdentifier: "org.blenderfoundation.blender"))
        XCTAssertTrue(CloudStreamingApplication.matches(bundleIdentifier: "tv.parsec.www"))
    }

    func testMatches_regularAppsAreUnaffected() {
        XCTAssertFalse(CloudStreamingApplication.matches(bundleIdentifier: nil))
        XCTAssertFalse(CloudStreamingApplication.matches(bundleIdentifier: ""))
        XCTAssertFalse(CloudStreamingApplication.matches(bundleIdentifier: "com.apple.Safari"))
        XCTAssertFalse(CloudStreamingApplication.matches(bundleIdentifier: "com.google.Chrome"))
        XCTAssertFalse(CloudStreamingApplication.matches(bundleIdentifier: "com.boosteroid.macclient.helper"))
    }

    func testSignedLines_respectsDirectionAndFallback() {
        XCTAssertEqual(ScrollLineDeltaAccumulator.signedLines(forValue: 40.0, rawDelta: 1), 1.0)
        XCTAssertEqual(ScrollLineDeltaAccumulator.signedLines(forValue: -40.0, rawDelta: -3), -3.0)
        XCTAssertEqual(ScrollLineDeltaAccumulator.signedLines(forValue: -40.0, rawDelta: 2), -2.0)
        XCTAssertEqual(ScrollLineDeltaAccumulator.signedLines(forValue: 15.0, rawDelta: 0), 1.0)
        XCTAssertEqual(ScrollLineDeltaAccumulator.signedLines(forValue: 0.0, rawDelta: 1), 0.0)
        XCTAssertEqual(ScrollLineDeltaAccumulator.signedLines(forValue: .nan, rawDelta: 1), 0.0)
    }

    /// 单格 speed=1.0 在指数插值 + deadZone 下只能走到 ~98%, 仍必须投递完整 1 行 (不能被吞格)
    func testAccumulator_singleNotchAtSpeedOneNotDroppedByDeadZone() {
        var acc = ScrollLineDeltaAccumulator()
        let totalUnits = ScrollLineDeltaAccumulator.internalUnitsPerLine * 0.98
        let frameCount = 40
        var posted: Int64 = 0
        for _ in 0..<frameCount {
            let lines = acc.consume((y: totalUnits / Double(frameCount), x: 0.0))
            XCTAssertEqual(lines.x, 0)
            posted += lines.y
        }
        XCTAssertEqual(posted, 1, "单格即使在 98% 处因死区停止, 也必须发出 1 行")
    }

    /// speed=3.0 在 99.6% 处停止时应准确投递 3 行而非 2 行
    func testAccumulator_threeLinesAtSpeedThreeNotTruncated() {
        var acc = ScrollLineDeltaAccumulator()
        let totalUnits = ScrollLineDeltaAccumulator.internalUnitsPerLine * 2.996
        let frameCount = 60
        var posted: Int64 = 0
        var postedEvents = 0
        for _ in 0..<frameCount {
            let lines = acc.consume((y: totalUnits / Double(frameCount), x: 0.0))
            if lines.y != 0 {
                XCTAssertEqual(lines.y, 1, "每次只应投递整行, 不应一次跳多行")
                postedEvents += 1
            }
            posted += lines.y
        }
        XCTAssertEqual(posted, 3)
        XCTAssertEqual(postedEvents, 3, "60 帧只应产生 3 个事件, 而不是 60 个")
    }

    /// 连续 10 格 (每格 2.7 行) 总计应投递 27 行, 长期无累计误差
    func testAccumulator_longRunNoCumulativeDrift() {
        var acc = ScrollLineDeltaAccumulator()
        let totalUnits = ScrollLineDeltaAccumulator.internalUnitsPerLine * 27.0
        let frameCount = 270
        var posted: Int64 = 0
        for _ in 0..<frameCount {
            posted += acc.consume((y: totalUnits / Double(frameCount), x: 0.0)).y
        }
        XCTAssertEqual(posted, 27)
    }

    func testAccumulator_negativeDirection() {
        var acc = ScrollLineDeltaAccumulator()
        let unit = ScrollLineDeltaAccumulator.internalUnitsPerLine
        XCTAssertEqual(acc.consume((y: -2.0 * unit, x: 0)).y, -2)
        XCTAssertEqual(acc.remainder.y, -0.5, accuracy: 1e-9)
    }

    /// 反向输入时丢弃旧方向余量 (即使旧余量恰好归零), 反向单格应立即生效
    func testAccumulator_directionChangeDropsStaleRemainderIncludingZero() {
        var acc = ScrollLineDeltaAccumulator()
        let unit = ScrollLineDeltaAccumulator.internalUnitsPerLine
        // 0.5 行正好把 remainder 归零 (0.5 + 0.5 = 1.0 -> whole=1, rem=0.0)
        XCTAssertEqual(acc.consume((y: 0.5 * unit, x: 0)).y, 1)
        XCTAssertEqual(acc.remainder.y, 0.0, accuracy: 1e-9)
        // 紧接着反向半行, 必须重新预置 -0.5 并立即触发 -1
        XCTAssertEqual(acc.consume((y: -0.5 * unit, x: 0)).y, -1, "反向时即使旧余量为 0 也应立即触发")
    }

    func testAccumulator_resetClearsRemainderAndDirection() {
        var acc = ScrollLineDeltaAccumulator()
        let unit = ScrollLineDeltaAccumulator.internalUnitsPerLine
        _ = acc.consume((y: 0.25 * unit, x: 0.25 * unit))
        acc.reset()
        XCTAssertEqual(acc.remainder.y, 0)
        XCTAssertEqual(acc.remainder.x, 0)
        // 重置后正向 0.5 行仍应重新预置并触发 1
        XCTAssertEqual(acc.consume((y: 0.5 * unit, x: 0)).y, 1)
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
