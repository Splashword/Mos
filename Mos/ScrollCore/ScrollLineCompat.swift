//
//  ScrollLineCompat.swift
//  Mos
//
//  云游戏 / 串流客户端兼容模式 (GeForce NOW, Shadow, Boosteroid, Moonlight...)
//
//  背景:
//  平滑帧由原始滚轮事件复制而来, 只改写了 PointDelta (像素) 字段, DeltaAxis (行) 与
//  FixedPtDelta 字段仍保留原始的整格数值. 原生 macOS 应用读取像素字段, 表现正常;
//  但串流客户端需要把滚动转换成远端 Windows 的滚轮格数, 往往读取行字段 —— 每个平滑帧
//  都被当成完整一格 (过快), 或逐帧截断像素值 (过慢), 或两者混用 (来回跳).
//
//  对策:
//  对这些目标应用, 平滑管线照常运行, 但只在累计满整行时才投递事件, 且三个字段
//  (行 / 定点 / 像素) 完全一致, 并标记为非连续 (普通滚轮) 事件. 这样无论客户端读取
//  哪个字段, 得到的总量都相同, 只是在动画时长内分散投递.
//

import Foundation

/// 云游戏 / 串流客户端识别
enum CloudStreamingApplication {
    /// 精确匹配的 Bundle Identifier
    static let bundleIdentifiers: Set<String> = [
        "com.boosteroid.macclient",          // Boosteroid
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

/// 把平滑后的像素帧换算成整行增量.
/// 非线程安全: 由 ScrollPoster 在 stateLock 内访问.
struct ScrollLineDeltaAccumulator {
    static let defaultPixelsPerLine = 10.0

    /// 每行对应的像素数 (随每次物理滚轮输入校准)
    private(set) var pixelsPerLine = ScrollLineDeltaAccumulator.defaultPixelsPerLine
    /// 尚未凑满一行的余量 (单位: 行)
    private(set) var remainder = (y: 0.0, x: 0.0)

    /// 用一次物理滚轮输入校准换算比例.
    /// - Parameters:
    ///   - pixels: 本次输入送入平滑缓冲的像素量 (已归一化, 未乘速度/加速倍率)
    ///   - lines: 原始事件的整行增量 (DeltaAxis)
    /// 结果: 一格滚轮最终输出 `lines * speed * amplification` 行, 速度滑块即行数倍率.
    mutating func calibrate(pixels: Double, lines: Int64) {
        let magnitude = pixels.magnitude
        guard magnitude.isFinite, magnitude > 0 else { return }
        let lineCount = max(1.0, Double(lines.magnitude))
        pixelsPerLine = magnitude / lineCount
    }

    /// 累计一帧像素增量, 返回本帧应投递的整行数.
    mutating func consume(_ pixels: (y: Double, x: Double)) -> (y: Int64, x: Int64) {
        let ratio = pixelsPerLine
        return (y: ScrollLineDeltaAccumulator.consume(pixels.y, pixelsPerLine: ratio, into: &remainder.y),
                x: ScrollLineDeltaAccumulator.consume(pixels.x, pixelsPerLine: ratio, into: &remainder.x))
    }

    mutating func reset() {
        remainder = (y: 0.0, x: 0.0)
    }

    private static func consume(_ pixels: Double, pixelsPerLine: Double, into rest: inout Double) -> Int64 {
        guard pixels.isFinite, pixels != 0, pixelsPerLine > 0 else { return 0 }
        // 方向反转时丢弃旧方向的余量, 避免先抵消再前进造成的迟滞
        if rest != 0 && (rest > 0) != (pixels > 0) {
            rest = 0
        }
        rest += pixels / pixelsPerLine
        let whole = rest.rounded(.towardZero)
        rest -= whole
        return Int64(whole)
    }
}
