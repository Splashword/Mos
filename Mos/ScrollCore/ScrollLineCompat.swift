//
//  ScrollLineCompat.swift
//  Mos
//
//  云游戏 / 串流客户端及整行滚轮应用兼容模式 (GeForce NOW, Shadow, Boosteroid, Moonlight, Parsec, Blender...)
//
//  背景:
//  平滑帧由原始滚轮事件复制而来, 只改写了 PointDelta (像素) 字段, DeltaAxis (行) 与
//  FixedPtDelta 字段仍保留原始的整格数值. 原生 macOS 应用读取像素字段, 表现正常;
//  但串流客户端与部分跨平台应用 (如 Blender) 读取行字段 —— 每个平滑帧都被当成完整一格
//  (过快), 或逐帧截断像素值 (过慢), 或两者混用 (来回跳).
//
//  对策:
//  对这些目标应用, 平滑管线照常运行, 但输入按固定内部单位 (internalUnitsPerLine) 换算为
//  准确的目标行数, 并在累计满整行时才投递事件 (首次半行触发以保证单格即时响应且不因死区
//  丢格). 三个字段 (行 / 定点 / 像素) 保持标准非连续滚轮事件的一致比例 (1 行 = 10 pt),
//  并强制关闭模拟触控板.
//

import Foundation

/// 云游戏 / 串流客户端与需要整行兼容投递的应用识别
enum CloudStreamingApplication {
    /// 精确匹配的 Bundle Identifier
    static let bundleIdentifiers: Set<String> = [
        "com.boosteroid.macclient",          // Boosteroid
        "org.blenderfoundation.blender",     // Blender
        "tv.parsec.www",                     // Parsec
    ]
    /// 前缀匹配 (同一厂商的不同渠道/版本)
    static let bundleIdentifierPrefixes: [String] = [
        "com.nvidia.gfn",                    // NVIDIA GeForce NOW
        "com.blade.shadow",                  // Shadow PC
        "com.moonlight-stream.",             // Moonlight
    ]

    static func matches(bundleIdentifier: String?) -> Bool {
        guard let id = bundleIdentifier, !id.isEmpty else { return false }
        if bundleIdentifiers.contains(id) { return true }
        return bundleIdentifierPrefixes.contains { id.hasPrefix($0) }
    }
}

/// 把平滑后的内部单位帧换算成整行增量.
/// 非线程安全: 由 ScrollPoster 在 stateLock 内访问.
struct ScrollLineDeltaAccumulator {
    /// 整行模式下插值缓冲中每行对应的固定内部单位 (远大于 deadZone=1.0, 避免不同步长/加速下的比例漂移)
    static let internalUnitsPerLine = 40.0
    /// macOS 标准非连续滚轮每行对应的像素点数 (与原始 1 行 CGEvent 一致)
    static let standardPointsPerLine = 10.0

    private struct AxisState {
        var remainder: Double = 0.0
        var direction: Int8 = 0
    }

    private var stateY = AxisState()
    private var stateX = AxisState()

    /// 尚未凑满一行的余量 (单位: 行, 仅用于观测/测试)
    var remainder: (y: Double, x: Double) {
        (y: stateY.remainder, x: stateX.remainder)
    }

    /// 把单次物理滚轮事件换算为带符号的原始行数 (与平滑后的轴方向一致).
    /// 若原始 DeltaAxis 为 0 (纯像素事件), 按 1 行处理.
    static func signedLines(forValue value: Double, rawDelta: Int64) -> Double {
        guard value.isFinite, value != 0.0 else { return 0.0 }
        let lineCount = max(1.0, Double(rawDelta.magnitude))
        return value > 0.0 ? lineCount : -lineCount
    }

    /// 累计一帧内部单位增量, 返回本帧应投递的整行数.
    mutating func consume(_ units: (y: Double, x: Double)) -> (y: Int64, x: Int64) {
        return (
            y: ScrollLineDeltaAccumulator.consume(units.y, into: &stateY),
            x: ScrollLineDeltaAccumulator.consume(units.x, into: &stateX)
        )
    }

    mutating func reset() {
        stateY = AxisState()
        stateX = AxisState()
    }

    private static func consume(_ units: Double, into state: inout AxisState) -> Int64 {
        guard units.isFinite, units != 0.0 else { return 0 }
        let newDirection: Int8 = units > 0.0 ? 1 : -1
        // 首次启动或方向反转时, 预置半行偏置 (0.5):
        // 1. 单格 (speed=1.0) 在插值过半时即触发, 避免指数衰减 + deadZone 在 0.99 行处停下导致吞格
        // 2. 连续多格在 0.5, 1.5, 2.5... 处触发, 等价于最近整数舍入 round(total), 长期无累计误差
        // 3. 反向时立刻丢弃旧方向余量, 避免迟滞
        if state.direction != newDirection {
            state.direction = newDirection
            state.remainder = newDirection > 0 ? 0.5 : -0.5
        }
        state.remainder += units / internalUnitsPerLine
        let whole = state.remainder.rounded(.towardZero)
        state.remainder -= whole
        return Int64(whole)
    }
}
