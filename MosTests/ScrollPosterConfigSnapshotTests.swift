import XCTest
@testable import Mos_Debug

final class ScrollPosterConfigSnapshotTests: XCTestCase {

    private var savedSim = false
    private var savedDead = 1.0
    private var savedNormalizeTiming = false
    private var savedApp: Application?

    override func setUp() {
        super.setUp()
        savedSim = Options.shared.scroll.smoothSimTrackpad
        savedDead = Options.shared.scroll.deadZone
        savedNormalizeTiming = Options.shared.scrollNormalizeTiming
        savedApp = ScrollCore.shared.application
    }

    override func tearDown() {
        Options.shared.scroll.smoothSimTrackpad = savedSim
        Options.shared.scroll.deadZone = savedDead
        Options.shared.scrollNormalizeTiming = savedNormalizeTiming
        ScrollCore.shared.application = savedApp
        super.tearDown()
    }

    /// 快照捕获后改动 live Options 不应影响已捕获的值 (证明快照而非实时读)
    func testConfigSnapshot_capturesValuesNotLiveReads() {
        ScrollCore.shared.application = nil
        Options.shared.scroll.smoothSimTrackpad = true
        Options.shared.scroll.deadZone = 7.0
        Options.shared.scrollNormalizeTiming = true

        ScrollPoster.shared.captureConfigSnapshotForTests()

        // 改 live 值, 快照不应跟随
        Options.shared.scroll.smoothSimTrackpad = false
        Options.shared.scroll.deadZone = 1.0
        Options.shared.scrollNormalizeTiming = false

        let snap = ScrollPoster.shared.configSnapshotForTests
        XCTAssertTrue(snap.simTrackpadEnabled, "simTrackpadEnabled 应为捕获时的 true")
        XCTAssertEqual(snap.deadZone, 7.0, "deadZone 应为捕获时的 7.0")
        XCTAssertTrue(snap.normalizesTiming)
    }
}

// MARK: - 云游戏/串流客户端与整行应用兼容模式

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
        XCTAssertTrue(CloudStreamingApplication.matches(bundleIdentifier: "com.riotgames.LeagueofLegends.GameClient"))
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
        XCTAssertEqual(posted, 1)
    }

    func testAccumulator_threeLinesAtSpeedThreeNotTruncated() {
        var acc = ScrollLineDeltaAccumulator()
        let totalUnits = ScrollLineDeltaAccumulator.internalUnitsPerLine * 2.996
        let frameCount = 60
        var posted: Int64 = 0
        var postedEvents = 0
        for _ in 0..<frameCount {
            let lines = acc.consume((y: totalUnits / Double(frameCount), x: 0.0))
            if lines.y != 0 {
                XCTAssertEqual(lines.y, 1)
                postedEvents += 1
            }
            posted += lines.y
        }
        XCTAssertEqual(posted, 3)
        XCTAssertEqual(postedEvents, 3)
    }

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

    func testAccumulator_directionChangeDropsStaleRemainderIncludingZero() {
        var acc = ScrollLineDeltaAccumulator()
        let unit = ScrollLineDeltaAccumulator.internalUnitsPerLine
        XCTAssertEqual(acc.consume((y: 0.5 * unit, x: 0)).y, 1)
        XCTAssertEqual(acc.remainder.y, 0.0, accuracy: 1e-9)
        XCTAssertEqual(acc.consume((y: -0.5 * unit, x: 0)).y, -1)
    }

    func testAccumulator_resetClearsRemainderAndDirection() {
        var acc = ScrollLineDeltaAccumulator()
        let unit = ScrollLineDeltaAccumulator.internalUnitsPerLine
        _ = acc.consume((y: 0.25 * unit, x: 0.25 * unit))
        acc.reset()
        XCTAssertEqual(acc.remainder.y, 0)
        XCTAssertEqual(acc.remainder.x, 0)
        XCTAssertEqual(acc.consume((y: 0.5 * unit, x: 0)).y, 1)
    }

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
        XCTAssertTrue(ScrollPoster.shared.configSnapshotForTests.simTrackpadEnabled)
        XCTAssertFalse(ScrollPoster.shared.lineCompatSnapshotForTests)
    }
}
