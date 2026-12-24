import SwiftUI

public struct AmbientEffectOverlay: View {
    public let effect: AmbientEffect
    public let intensity: Double
    public var activityLevel: Double = 0.0
    public var isCommandRunning: Bool = false
    public var isPaused: Bool = false

    public init(
        effect: AmbientEffect,
        intensity: Double,
        activityLevel: Double = 0.0,
        isCommandRunning: Bool = false,
        isPaused: Bool = false
    ) {
        self.effect = effect
        self.intensity = intensity
        self.activityLevel = activityLevel
        self.isCommandRunning = isCommandRunning
        self.isPaused = isPaused
    }

    public var body: some View {
        switch effect {
        case .none:
            EmptyView()
        case .snowfall:
            SnowfallCanvasView(
                intensity: min(1.0, max(0.15, intensity)),
                activityLevel: min(1.0, max(0.0, activityLevel)),
                isCommandRunning: isCommandRunning,
                isPaused: isPaused
            )
            .allowsHitTesting(false)
        }
    }
}

public enum SnowDriftModel {
    /// Advances normalized snowdrift accumulation (`0.0...1.0`), growing while idle
    /// and melting back down during typing, output bursts, or running commands.
    public static func stepAccumulation(
        current: Double,
        activityLevel: Double,
        isCommandRunning: Bool,
        dt: Double
    ) -> Double {
        let clampedDt = min(0.25, max(0.0, dt))
        let drive = min(1.0, max(activityLevel, isCommandRunning ? 0.35 : 0.0))
        if drive > 0.03 {
            let meltRate = 0.14 + 0.45 * drive
            return max(0.0, current - clampedDt * meltRate)
        } else {
            let idleGrowthRate = 0.055
            return min(1.0, current + clampedDt * idleGrowthRate)
        }
    }
}

private final class SnowDriftState: ObservableObject {
    var accumulation: Double = 0.0
    var lastFrameTime: TimeInterval?
}

private struct SnowfallCanvasView: View {
    let intensity: Double
    let activityLevel: Double
    let isCommandRunning: Bool
    let isPaused: Bool

    @StateObject private var driftState = SnowDriftState()

    private struct FlakeSpec {
        let baseX: Double
        let baseY: Double
        let radius: Double
        let speedY: Double
        let swayAmp: Double
        let swayFreq: Double
        let phase: Double
        let baseAlpha: Double
    }

    private static let flakes: [FlakeSpec] = {
        var list: [FlakeSpec] = []
        list.reserveCapacity(72)
        for i in 0..<72 {
            // Deterministic quasi-random distribution across depth layers
            let s1 = Double((i * 73 + 19) % 997) / 997.0
            let s2 = Double((i * 193 + 41) % 991) / 991.0
            let s3 = Double((i * 313 + 7) % 983) / 983.0
            let s4 = Double((i * 439 + 53) % 977) / 977.0
            let depth = 0.35 + 0.65 * s3
            list.append(
                FlakeSpec(
                    baseX: s1,
                    baseY: s2,
                    radius: 1.0 + 1.8 * depth,
                    speedY: 16.0 + 34.0 * depth,
                    swayAmp: 6.0 + 14.0 * s4,
                    swayFreq: 0.45 + 0.75 * s3,
                    phase: s4 * .pi * 2.0,
                    baseAlpha: 0.16 + 0.36 * depth
                )
            )
        }
        return list
    }()

    var body: some View {
        TimelineView(.animation(minimumInterval: 1.0 / 30.0, paused: isPaused)) { context in
            let now = context.date.timeIntervalSinceReferenceDate
            let activeCount = max(14, min(Self.flakes.count, Int(round(Double(Self.flakes.count) * intensity))))
            let alphaScale = 0.55 + 0.45 * intensity

            Canvas { ctx, size in
                guard size.width > 8, size.height > 8 else { return }
                let dt = driftState.lastFrameTime.map { now - $0 } ?? 0.033
                driftState.lastFrameTime = now
                driftState.accumulation = SnowDriftModel.stepAccumulation(
                    current: driftState.accumulation,
                    activityLevel: activityLevel,
                    isCommandRunning: isCommandRunning,
                    dt: dt
                )

                let h = Double(size.height) + 12.0
                let w = Double(size.width)

                for idx in 0..<activeCount {
                    let f = Self.flakes[idx]
                    let yRaw = (f.baseY * h + now * f.speedY).truncatingRemainder(dividingBy: h)
                    let y = yRaw - 6.0
                    let sway = sin(now * f.swayFreq + f.phase) * f.swayAmp
                    var x = (f.baseX * w + sway).truncatingRemainder(dividingBy: w)
                    if x < 0 { x += w }

                    let rect = CGRect(
                        x: x - f.radius,
                        y: y - f.radius,
                        width: f.radius * 2.0,
                        height: f.radius * 2.0
                    )
                    ctx.fill(
                        Path(ellipseIn: rect),
                        with: .color(Color.white.opacity(f.baseAlpha * alphaScale))
                    )
                }

                // Draw bottom snowdrift proportional to accumulated terminal activity
                let accum = driftState.accumulation
                if accum > 0.01 {
                    let maxDriftH = (8.0 + 10.0 * intensity) * accum
                    let baseY = Double(size.height)
                    let stepX = max(8.0, w / 42.0)

                    // Back soft ridge
                    var backPath = Path()
                    backPath.move(to: CGPoint(x: 0, y: baseY))
                    var px = 0.0
                    while px <= w + stepX {
                        let clampedX = min(w, px)
                        let wave = 0.65
                            + 0.22 * sin(clampedX * 0.017 + 0.6)
                            + 0.13 * cos(clampedX * 0.043 + 1.4)
                        let y = baseY - maxDriftH * 1.15 * wave
                        backPath.addLine(to: CGPoint(x: clampedX, y: y))
                        px += stepX
                    }
                    backPath.addLine(to: CGPoint(x: w, y: baseY))
                    backPath.closeSubpath()
                    ctx.fill(
                        backPath,
                        with: .color(Color.white.opacity(0.14 * alphaScale * min(1.0, accum * 1.4)))
                    )

                    // Front snowbank with subtle gradient so bottom text remains legible
                    var frontPath = Path()
                    frontPath.move(to: CGPoint(x: 0, y: baseY))
                    px = 0.0
                    while px <= w + stepX {
                        let clampedX = min(w, px)
                        let wave = 0.60
                            + 0.24 * sin(clampedX * 0.023 + 2.1)
                            + 0.16 * cos(clampedX * 0.051 + 0.3)
                        let y = baseY - maxDriftH * wave
                        frontPath.addLine(to: CGPoint(x: clampedX, y: y))
                        px += stepX
                    }
                    frontPath.addLine(to: CGPoint(x: w, y: baseY))
                    frontPath.closeSubpath()
                    ctx.fill(
                        frontPath,
                        with: .linearGradient(
                            Gradient(colors: [
                                Color.white.opacity(0.34 * alphaScale),
                                Color.white.opacity(0.15 * alphaScale),
                            ]),
                            startPoint: CGPoint(x: 0, y: baseY - maxDriftH),
                            endPoint: CGPoint(x: 0, y: baseY)
                        )
                    )
                }
            }
        }
    }
}
