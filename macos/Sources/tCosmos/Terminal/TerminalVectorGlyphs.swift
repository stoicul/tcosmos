import AppKit
import CoreGraphics
import Foundation

/// Draws Unicode box-drawing, block-element, Powerline, and Braille glyphs with
/// pixel-aligned CoreGraphics geometry so TUI borders and prompts render without seams.
public enum TerminalVectorGlyphs {
    public static func draw(
        scalar: UInt32,
        in rect: CGRect,
        color: NSColor,
        context ctx: CGContext
    ) -> Bool {
        if scalar >= 0x2500 && scalar <= 0x257F {
            return drawBoxDrawing(scalar: scalar, in: rect, color: color, ctx: ctx)
        }
        if scalar >= 0x2580 && scalar <= 0x259F {
            return drawBlockElement(scalar: scalar, in: rect, color: color, ctx: ctx)
        }
        if scalar >= 0xE0B0 && scalar <= 0xE0B7 {
            return drawPowerline(scalar: scalar, in: rect, color: color, ctx: ctx)
        }
        if scalar >= 0x2800 && scalar <= 0x28FF {
            return drawBraille(scalar: scalar, in: rect, color: color, ctx: ctx)
        }
        return false
    }

    // MARK: - Box Drawing (U+2500..U+257F)

    private struct BoxArms {
        let left: UInt8   // 0=none, 1=light, 2=heavy, 3=double
        let right: UInt8
        let up: UInt8
        let down: UInt8
    }

    private static func drawBoxDrawing(scalar: UInt32, in rect: CGRect, color: NSColor, ctx: CGContext) -> Bool {
        let x0 = rect.minX
        let x1 = rect.maxX
        let y0 = rect.minY
        let y1 = rect.maxY
        let cx = rect.midX
        let cy = rect.midY
        let lightW = max(1.0, round(min(rect.width, rect.height) * 0.10))
        let heavyW = max(2.0, lightW * 2.0)

        ctx.saveGState()
        defer { ctx.restoreGState() }
        ctx.setStrokeColor(color.cgColor)
        ctx.setFillColor(color.cgColor)
        ctx.setLineCap(.butt)

        // Rounded corners
        switch scalar {
        case 0x256D: // ╭
            let path = CGMutablePath()
            path.move(to: CGPoint(x: x1, y: cy))
            path.addArc(tangent1End: CGPoint(x: cx, y: cy), tangent2End: CGPoint(x: cx, y: y1), radius: min(rect.width, rect.height) * 0.45)
            path.addLine(to: CGPoint(x: cx, y: y1))
            ctx.setLineWidth(lightW)
            ctx.addPath(path)
            ctx.strokePath()
            return true
        case 0x256E: // ╮
            let path = CGMutablePath()
            path.move(to: CGPoint(x: x0, y: cy))
            path.addArc(tangent1End: CGPoint(x: cx, y: cy), tangent2End: CGPoint(x: cx, y: y1), radius: min(rect.width, rect.height) * 0.45)
            path.addLine(to: CGPoint(x: cx, y: y1))
            ctx.setLineWidth(lightW)
            ctx.addPath(path)
            ctx.strokePath()
            return true
        case 0x256F: // ╯
            let path = CGMutablePath()
            path.move(to: CGPoint(x: x0, y: cy))
            path.addArc(tangent1End: CGPoint(x: cx, y: cy), tangent2End: CGPoint(x: cx, y: y0), radius: min(rect.width, rect.height) * 0.45)
            path.addLine(to: CGPoint(x: cx, y: y0))
            ctx.setLineWidth(lightW)
            ctx.addPath(path)
            ctx.strokePath()
            return true
        case 0x2570: // ╰
            let path = CGMutablePath()
            path.move(to: CGPoint(x: x1, y: cy))
            path.addArc(tangent1End: CGPoint(x: cx, y: cy), tangent2End: CGPoint(x: cx, y: y0), radius: min(rect.width, rect.height) * 0.45)
            path.addLine(to: CGPoint(x: cx, y: y0))
            ctx.setLineWidth(lightW)
            ctx.addPath(path)
            ctx.strokePath()
            return true
        case 0x2571: // ╱
            ctx.setLineWidth(lightW)
            ctx.move(to: CGPoint(x: x1, y: y0))
            ctx.addLine(to: CGPoint(x: x0, y: y1))
            ctx.strokePath()
            return true
        case 0x2572: // ╲
            ctx.setLineWidth(lightW)
            ctx.move(to: CGPoint(x: x0, y: y0))
            ctx.addLine(to: CGPoint(x: x1, y: y1))
            ctx.strokePath()
            return true
        case 0x2573: // ╳
            ctx.setLineWidth(lightW)
            ctx.move(to: CGPoint(x: x1, y: y0))
            ctx.addLine(to: CGPoint(x: x0, y: y1))
            ctx.move(to: CGPoint(x: x0, y: y0))
            ctx.addLine(to: CGPoint(x: x1, y: y1))
            ctx.strokePath()
            return true
        case 0x2504, 0x2505, 0x2508, 0x2509, 0x254C, 0x254D: // horizontal dashed
            let isHeavy = (scalar == 0x2505 || scalar == 0x2509 || scalar == 0x254D)
            let segments = (scalar == 0x254C || scalar == 0x254D) ? 2 : (scalar == 0x2508 || scalar == 0x2509) ? 4 : 3
            let segW = rect.width / CGFloat(segments * 2)
            let w = isHeavy ? heavyW : lightW
            for i in 0..<segments {
                let sx = x0 + CGFloat(i * 2) * segW + segW * 0.35
                ctx.fill(CGRect(x: sx, y: cy - w * 0.5, width: segW * 1.3, height: w))
            }
            return true
        case 0x2506, 0x2507, 0x250A, 0x250B, 0x254E, 0x254F: // vertical dashed
            let isHeavy = (scalar == 0x2507 || scalar == 0x250B || scalar == 0x254F)
            let segments = (scalar == 0x254E || scalar == 0x254F) ? 2 : (scalar == 0x250A || scalar == 0x250B) ? 4 : 3
            let segH = rect.height / CGFloat(segments * 2)
            let w = isHeavy ? heavyW : lightW
            for i in 0..<segments {
                let sy = y0 + CGFloat(i * 2) * segH + segH * 0.35
                ctx.fill(CGRect(x: cx - w * 0.5, y: sy, width: w, height: segH * 1.3))
            }
            return true
        default:
            break
        }

        guard let arms = boxArms(for: scalar) else { return false }

        let dOffset = max(1.5, lightW * 1.35)
        let drawArm: (CGFloat, CGFloat, CGFloat, CGFloat, UInt8, Bool) -> Void = { sx, sy, ex, ey, kind, isHoriz in
            guard kind > 0 else { return }
            if kind == 3 {
                ctx.setLineWidth(lightW)
                if isHoriz {
                    ctx.move(to: CGPoint(x: sx, y: sy - dOffset))
                    ctx.addLine(to: CGPoint(x: ex, y: ey - dOffset))
                    ctx.move(to: CGPoint(x: sx, y: sy + dOffset))
                    ctx.addLine(to: CGPoint(x: ex, y: ey + dOffset))
                } else {
                    ctx.move(to: CGPoint(x: sx - dOffset, y: sy))
                    ctx.addLine(to: CGPoint(x: ex - dOffset, y: ey))
                    ctx.move(to: CGPoint(x: sx + dOffset, y: sy))
                    ctx.addLine(to: CGPoint(x: ex + dOffset, y: ey))
                }
                ctx.strokePath()
            } else {
                let w = kind == 2 ? heavyW : lightW
                ctx.setLineWidth(w)
                ctx.move(to: CGPoint(x: sx, y: sy))
                ctx.addLine(to: CGPoint(x: ex, y: ey))
                ctx.strokePath()
            }
        }

        let maxHorizW = max(arms.left, arms.right) == 2 ? heavyW : lightW
        let maxVertW = max(arms.up, arms.down) == 2 ? heavyW : lightW
        let capH = (arms.up > 0 || arms.down > 0) ? maxVertW * 0.5 : 0
        let capV = (arms.left > 0 || arms.right > 0) ? maxHorizW * 0.5 : 0

        if arms.left > 0 {
            drawArm(x0, cy, cx + (arms.right == 0 ? capH : 0), cy, arms.left, true)
        }
        if arms.right > 0 {
            drawArm(cx - (arms.left == 0 ? capH : 0), cy, x1, cy, arms.right, true)
        }
        if arms.up > 0 {
            drawArm(cx, y0, cx, cy + (arms.down == 0 ? capV : 0), arms.up, false)
        }
        if arms.down > 0 {
            drawArm(cx, cy - (arms.up == 0 ? capV : 0), cx, y1, arms.down, false)
        }

        return true
    }

    private static func boxArms(for s: UInt32) -> BoxArms? {
        switch s {
        case 0x2500: return BoxArms(left: 1, right: 1, up: 0, down: 0) // ─
        case 0x2501: return BoxArms(left: 2, right: 2, up: 0, down: 0) // ━
        case 0x2502: return BoxArms(left: 0, right: 0, up: 1, down: 1) // │
        case 0x2503: return BoxArms(left: 0, right: 0, up: 2, down: 2) // ┃
        case 0x250C: return BoxArms(left: 0, right: 1, up: 0, down: 1) // ┌
        case 0x250D: return BoxArms(left: 0, right: 2, up: 0, down: 1) // ┍
        case 0x250E: return BoxArms(left: 0, right: 1, up: 0, down: 2) // ┎
        case 0x250F: return BoxArms(left: 0, right: 2, up: 0, down: 2) // ┏
        case 0x2510: return BoxArms(left: 1, right: 0, up: 0, down: 1) // ┐
        case 0x2511: return BoxArms(left: 2, right: 0, up: 0, down: 1) // ┑
        case 0x2512: return BoxArms(left: 1, right: 0, up: 0, down: 2) // ┒
        case 0x2513: return BoxArms(left: 2, right: 0, up: 0, down: 2) // ┓
        case 0x2514: return BoxArms(left: 0, right: 1, up: 1, down: 0) // └
        case 0x2515: return BoxArms(left: 0, right: 2, up: 1, down: 0) // ┕
        case 0x2516: return BoxArms(left: 0, right: 1, up: 2, down: 0) // ┖
        case 0x2517: return BoxArms(left: 0, right: 2, up: 2, down: 0) // ┗
        case 0x2518: return BoxArms(left: 1, right: 0, up: 1, down: 0) // ┘
        case 0x2519: return BoxArms(left: 2, right: 0, up: 1, down: 0) // ┙
        case 0x251A: return BoxArms(left: 1, right: 0, up: 2, down: 0) // ┚
        case 0x251B: return BoxArms(left: 2, right: 0, up: 2, down: 0) // ┛
        case 0x251C: return BoxArms(left: 0, right: 1, up: 1, down: 1) // ├
        case 0x251D: return BoxArms(left: 0, right: 2, up: 1, down: 1) // ┝
        case 0x251E: return BoxArms(left: 0, right: 1, up: 2, down: 1) // ┞
        case 0x251F: return BoxArms(left: 0, right: 1, up: 1, down: 2) // ┟
        case 0x2520: return BoxArms(left: 0, right: 1, up: 2, down: 2) // ┠
        case 0x2521: return BoxArms(left: 0, right: 2, up: 2, down: 1) // ┡
        case 0x2522: return BoxArms(left: 0, right: 2, up: 1, down: 2) // ┢
        case 0x2523: return BoxArms(left: 0, right: 2, up: 2, down: 2) // ┣
        case 0x2524: return BoxArms(left: 1, right: 0, up: 1, down: 1) // ┤
        case 0x2525: return BoxArms(left: 2, right: 0, up: 1, down: 1) // ┥
        case 0x2526: return BoxArms(left: 1, right: 0, up: 2, down: 1) // ┦
        case 0x2527: return BoxArms(left: 1, right: 0, up: 1, down: 2) // ┧
        case 0x2528: return BoxArms(left: 1, right: 0, up: 2, down: 2) // ┨
        case 0x2529: return BoxArms(left: 2, right: 0, up: 2, down: 1) // ┩
        case 0x252A: return BoxArms(left: 2, right: 0, up: 1, down: 2) // ┪
        case 0x252B: return BoxArms(left: 2, right: 0, up: 2, down: 2) // ┫
        case 0x252C: return BoxArms(left: 1, right: 1, up: 0, down: 1) // ┬
        case 0x252D: return BoxArms(left: 2, right: 1, up: 0, down: 1) // ┭
        case 0x252E: return BoxArms(left: 1, right: 2, up: 0, down: 1) // ┮
        case 0x252F: return BoxArms(left: 2, right: 2, up: 0, down: 1) // ┯
        case 0x2530: return BoxArms(left: 1, right: 1, up: 0, down: 2) // ┰
        case 0x2531: return BoxArms(left: 2, right: 1, up: 0, down: 2) // ┱
        case 0x2532: return BoxArms(left: 1, right: 2, up: 0, down: 2) // ┲
        case 0x2533: return BoxArms(left: 2, right: 2, up: 0, down: 2) // ┳
        case 0x2534: return BoxArms(left: 1, right: 1, up: 1, down: 0) // ┴
        case 0x2535: return BoxArms(left: 2, right: 1, up: 1, down: 0) // ┵
        case 0x2536: return BoxArms(left: 1, right: 2, up: 1, down: 0) // ┶
        case 0x2537: return BoxArms(left: 2, right: 2, up: 1, down: 0) // ┷
        case 0x2538: return BoxArms(left: 1, right: 1, up: 2, down: 0) // ┸
        case 0x2539: return BoxArms(left: 2, right: 1, up: 2, down: 0) // ┹
        case 0x253A: return BoxArms(left: 1, right: 2, up: 2, down: 0) // ┺
        case 0x253B: return BoxArms(left: 2, right: 2, up: 2, down: 0) // ┻
        case 0x253C: return BoxArms(left: 1, right: 1, up: 1, down: 1) // ┼
        case 0x253D: return BoxArms(left: 2, right: 1, up: 1, down: 1) // ┽
        case 0x253E: return BoxArms(left: 1, right: 2, up: 1, down: 1) // ┾
        case 0x253F: return BoxArms(left: 2, right: 2, up: 1, down: 1) // ┿
        case 0x2540: return BoxArms(left: 1, right: 1, up: 2, down: 1) // ╀
        case 0x2541: return BoxArms(left: 1, right: 1, up: 1, down: 2) // ╁
        case 0x2542: return BoxArms(left: 1, right: 1, up: 2, down: 2) // ╂
        case 0x2543: return BoxArms(left: 2, right: 1, up: 2, down: 1) // ╃
        case 0x2544: return BoxArms(left: 1, right: 2, up: 2, down: 1) // ╄
        case 0x2545: return BoxArms(left: 2, right: 1, up: 1, down: 2) // ╅
        case 0x2546: return BoxArms(left: 1, right: 2, up: 1, down: 2) // ╆
        case 0x2547: return BoxArms(left: 2, right: 2, up: 2, down: 1) // ╇
        case 0x2548: return BoxArms(left: 2, right: 2, up: 1, down: 2) // ╈
        case 0x2549: return BoxArms(left: 2, right: 1, up: 2, down: 2) // ╉
        case 0x254A: return BoxArms(left: 1, right: 2, up: 2, down: 2) // ╊
        case 0x254B: return BoxArms(left: 2, right: 2, up: 2, down: 2) // ╋
        case 0x2550: return BoxArms(left: 3, right: 3, up: 0, down: 0) // ═
        case 0x2551: return BoxArms(left: 0, right: 0, up: 3, down: 3) // ║
        case 0x2552: return BoxArms(left: 0, right: 3, up: 0, down: 1) // ╒
        case 0x2553: return BoxArms(left: 0, right: 1, up: 0, down: 3) // ╓
        case 0x2554: return BoxArms(left: 0, right: 3, up: 0, down: 3) // ╔
        case 0x2555: return BoxArms(left: 3, right: 0, up: 0, down: 1) // ╕
        case 0x2556: return BoxArms(left: 1, right: 0, up: 0, down: 3) // ╖
        case 0x2557: return BoxArms(left: 3, right: 0, up: 0, down: 3) // ╗
        case 0x2558: return BoxArms(left: 0, right: 3, up: 1, down: 0) // ╘
        case 0x2559: return BoxArms(left: 0, right: 1, up: 3, down: 0) // ╙
        case 0x255A: return BoxArms(left: 0, right: 3, up: 3, down: 0) // ╚
        case 0x255B: return BoxArms(left: 3, right: 0, up: 1, down: 0) // ╛
        case 0x255C: return BoxArms(left: 1, right: 0, up: 3, down: 0) // ╜
        case 0x255D: return BoxArms(left: 3, right: 0, up: 3, down: 0) // ╝
        case 0x255E: return BoxArms(left: 0, right: 3, up: 1, down: 1) // ╞
        case 0x255F: return BoxArms(left: 0, right: 1, up: 3, down: 3) // ╟
        case 0x2560: return BoxArms(left: 0, right: 3, up: 3, down: 3) // ╠
        case 0x2561: return BoxArms(left: 3, right: 0, up: 1, down: 1) // ╡
        case 0x2562: return BoxArms(left: 1, right: 0, up: 3, down: 3) // ╢
        case 0x2563: return BoxArms(left: 3, right: 0, up: 3, down: 3) // ╣
        case 0x2564: return BoxArms(left: 3, right: 3, up: 0, down: 1) // ╤
        case 0x2565: return BoxArms(left: 1, right: 1, up: 0, down: 3) // ╥
        case 0x2566: return BoxArms(left: 3, right: 3, up: 0, down: 3) // ╦
        case 0x2567: return BoxArms(left: 3, right: 3, up: 1, down: 0) // ╧
        case 0x2568: return BoxArms(left: 1, right: 1, up: 3, down: 0) // ╨
        case 0x2569: return BoxArms(left: 3, right: 3, up: 3, down: 0) // ╩
        case 0x256A: return BoxArms(left: 3, right: 3, up: 1, down: 1) // ╪
        case 0x256B: return BoxArms(left: 1, right: 1, up: 3, down: 3) // ╫
        case 0x256C: return BoxArms(left: 3, right: 3, up: 3, down: 3) // ╬
        case 0x2574: return BoxArms(left: 1, right: 0, up: 0, down: 0) // ╴
        case 0x2575: return BoxArms(left: 0, right: 0, up: 1, down: 0) // ╵
        case 0x2576: return BoxArms(left: 0, right: 1, up: 0, down: 0) // ╶
        case 0x2577: return BoxArms(left: 0, right: 0, up: 0, down: 1) // ╷
        case 0x2578: return BoxArms(left: 2, right: 0, up: 0, down: 0) // ╸
        case 0x2579: return BoxArms(left: 0, right: 0, up: 2, down: 0) // ╹
        case 0x257A: return BoxArms(left: 0, right: 2, up: 0, down: 0) // ╺
        case 0x257B: return BoxArms(left: 0, right: 0, up: 0, down: 2) // ╻
        case 0x257C: return BoxArms(left: 1, right: 2, up: 0, down: 0) // ╼
        case 0x257D: return BoxArms(left: 0, right: 0, up: 1, down: 2) // ╽
        case 0x257E: return BoxArms(left: 2, right: 1, up: 0, down: 0) // ╾
        case 0x257F: return BoxArms(left: 0, right: 0, up: 2, down: 1) // ╿
        default: return nil
        }
    }

    // MARK: - Block Elements (U+2580..U+259F)

    private static func drawBlockElement(scalar: UInt32, in rect: CGRect, color: NSColor, ctx: CGContext) -> Bool {
        let x = rect.minX
        let y = rect.minY
        let w = rect.width
        let h = rect.height
        let hw = w * 0.5
        let hh = h * 0.5

        ctx.saveGState()
        defer { ctx.restoreGState() }
        ctx.setFillColor(color.cgColor)

        switch scalar {
        case 0x2580: // ▀
            ctx.fill(CGRect(x: x, y: y, width: w, height: hh))
        case 0x2581...0x2588: // ▁..█ (1/8 to 8/8 from bottom)
            let frac = CGFloat(scalar - 0x2580) / 8.0
            let bh = h * frac
            ctx.fill(CGRect(x: x, y: y + h - bh, width: w, height: bh))
        case 0x2589...0x258F: // ▉..▏ (7/8 down to 1/8 from left)
            let frac = CGFloat(0x2590 - scalar) / 8.0
            ctx.fill(CGRect(x: x, y: y, width: w * frac, height: h))
        case 0x2590: // ▐
            ctx.fill(CGRect(x: x + hw, y: y, width: hw, height: h))
        case 0x2591: // ░
            ctx.setFillColor(color.withAlphaComponent(0.25).cgColor)
            ctx.fill(rect)
        case 0x2592: // ▒
            ctx.setFillColor(color.withAlphaComponent(0.50).cgColor)
            ctx.fill(rect)
        case 0x2593: // ▓
            ctx.setFillColor(color.withAlphaComponent(0.75).cgColor)
            ctx.fill(rect)
        case 0x2594: // ▔
            ctx.fill(CGRect(x: x, y: y, width: w, height: h / 8.0))
        case 0x2595: // ▕
            let bw = w / 8.0
            ctx.fill(CGRect(x: x + w - bw, y: y, width: bw, height: h))
        case 0x2596...0x259F: // Quadrants
            let qTL = (scalar == 0x2598 || scalar == 0x2599 || scalar == 0x259A || scalar == 0x259B || scalar == 0x259C)
            let qTR = (scalar == 0x259B || scalar == 0x259C || scalar == 0x259D || scalar == 0x259E || scalar == 0x259F)
            let qBL = (scalar == 0x2596 || scalar == 0x2599 || scalar == 0x259B || scalar == 0x259E || scalar == 0x259F)
            let qBR = (scalar == 0x2597 || scalar == 0x2599 || scalar == 0x259A || scalar == 0x259C || scalar == 0x259F)
            if qTL { ctx.fill(CGRect(x: x, y: y, width: hw, height: hh)) }
            if qTR { ctx.fill(CGRect(x: x + hw, y: y, width: hw, height: hh)) }
            if qBL { ctx.fill(CGRect(x: x, y: y + hh, width: hw, height: hh)) }
            if qBR { ctx.fill(CGRect(x: x + hw, y: y + hh, width: hw, height: hh)) }
        default:
            return false
        }
        return true
    }

    // MARK: - Powerline (U+E0B0..U+E0B7)

    private static func drawPowerline(scalar: UInt32, in rect: CGRect, color: NSColor, ctx: CGContext) -> Bool {
        ctx.saveGState()
        defer { ctx.restoreGState() }
        ctx.setFillColor(color.cgColor)
        ctx.setStrokeColor(color.cgColor)
        ctx.setLineWidth(max(1.0, rect.width * 0.12))

        let x0 = rect.minX
        let x1 = rect.maxX
        let y0 = rect.minY
        let y1 = rect.maxY
        let cy = rect.midY

        switch scalar {
        case 0xE0B0: // 
            ctx.move(to: CGPoint(x: x0, y: y0))
            ctx.addLine(to: CGPoint(x: x1, y: cy))
            ctx.addLine(to: CGPoint(x: x0, y: y1))
            ctx.closePath()
            ctx.fillPath()
        case 0xE0B1: // 
            ctx.move(to: CGPoint(x: x0, y: y0))
            ctx.addLine(to: CGPoint(x: x1, y: cy))
            ctx.addLine(to: CGPoint(x: x0, y: y1))
            ctx.strokePath()
        case 0xE0B2: // 
            ctx.move(to: CGPoint(x: x1, y: y0))
            ctx.addLine(to: CGPoint(x: x0, y: cy))
            ctx.addLine(to: CGPoint(x: x1, y: y1))
            ctx.closePath()
            ctx.fillPath()
        case 0xE0B3: // 
            ctx.move(to: CGPoint(x: x1, y: y0))
            ctx.addLine(to: CGPoint(x: x0, y: cy))
            ctx.addLine(to: CGPoint(x: x1, y: y1))
            ctx.strokePath()
        case 0xE0B4: // 
            let path = CGMutablePath()
            path.move(to: CGPoint(x: x0, y: y0))
            path.addQuadCurve(to: CGPoint(x: x0, y: y1), control: CGPoint(x: x1 + rect.width * 0.4, y: cy))
            path.closeSubpath()
            ctx.addPath(path)
            ctx.fillPath()
        case 0xE0B5: // 
            let path = CGMutablePath()
            path.move(to: CGPoint(x: x0, y: y0))
            path.addQuadCurve(to: CGPoint(x: x0, y: y1), control: CGPoint(x: x1 + rect.width * 0.4, y: cy))
            ctx.addPath(path)
            ctx.strokePath()
        case 0xE0B6: // 
            let path = CGMutablePath()
            path.move(to: CGPoint(x: x1, y: y0))
            path.addQuadCurve(to: CGPoint(x: x1, y: y1), control: CGPoint(x: x0 - rect.width * 0.4, y: cy))
            path.closeSubpath()
            ctx.addPath(path)
            ctx.fillPath()
        case 0xE0B7: // 
            let path = CGMutablePath()
            path.move(to: CGPoint(x: x1, y: y0))
            path.addQuadCurve(to: CGPoint(x: x1, y: y1), control: CGPoint(x: x0 - rect.width * 0.4, y: cy))
            ctx.addPath(path)
            ctx.strokePath()
        default:
            return false
        }
        return true
    }

    // MARK: - Braille (U+2800..U+28FF)

    private static func drawBraille(scalar: UInt32, in rect: CGRect, color: NSColor, ctx: CGContext) -> Bool {
        let bits = scalar - 0x2800
        if bits == 0 { return true }

        ctx.saveGState()
        defer { ctx.restoreGState() }
        ctx.setFillColor(color.cgColor)

        // Standard Braille dot bit mapping:
        // col 0: bits 0 (r0), 1 (r1), 2 (r2), 6 (r3)
        // col 1: bits 3 (r0), 4 (r1), 5 (r2), 7 (r3)
        let dotBits: [(bit: UInt32, col: Int, row: Int)] = [
            (0x01, 0, 0), (0x02, 0, 1), (0x04, 0, 2), (0x40, 0, 3),
            (0x08, 1, 0), (0x10, 1, 1), (0x20, 1, 2), (0x80, 1, 3),
        ]

        let colStep = rect.width * 0.5
        let rowStep = rect.height * 0.25
        let dotR = max(0.85, min(colStep, rowStep) * 0.34)

        for entry in dotBits where (bits & entry.bit) != 0 {
            let cx = rect.minX + (CGFloat(entry.col) + 0.5) * colStep
            let cy = rect.minY + (CGFloat(entry.row) + 0.5) * rowStep
            let dotRect = CGRect(x: cx - dotR, y: cy - dotR, width: dotR * 2, height: dotR * 2)
            ctx.fillEllipse(in: dotRect)
        }
        return true
    }
}
