import AppKit
import CoreGraphics

struct SlimeRenderer {
    let baseWidth: CGFloat = 72
    let baseHeight: CGFloat = 64

    private struct Palette {
        let top: CGColor
        let mid: CGColor
        let bottom: CGColor
        let stroke: CGColor
        let cheek: CGColor
        let mouthFill: CGColor
        let tongue: CGColor
    }

    private enum Face {
        case happy
        case neutral
        case sad
        case surprised
        case wink
        case sleepy
    }

    func draw(
        in context: CGContext,
        at position: CGPoint,
        squashX: CGFloat,
        squashY: CGFloat,
        rotation: CGFloat,
        emotion: SlimeEmotion,
        slimeColor: SlimeState.SlimeColor,
        stamina: CGFloat,
        mousePos: CGPoint,
        wobblePhase: Double,
        moveSpeed: CGFloat = 0
    ) {
        let _ = slimeColor
        let _ = mousePos

        context.saveGState()
        context.translateBy(x: position.x, y: position.y)
        context.rotate(by: rotation)
        context.scaleBy(x: squashX, y: squashY)

        // Walking bounce — hop up/down and squish rhythmically when crawling.
        let onSurface = (emotion != .jumping && emotion != .falling)
        let crawlIntensity = onSurface ? min(moveSpeed / 40.0, 1.0) : 0
        let stepFreq = 3.8  // hops per second
        let stepPhase = wobblePhase * stepFreq
        // Use abs(sin) for a bouncy hop feel (always goes up, snaps back down).
        let hop = CGFloat(abs(sin(stepPhase))) * 5.0 * crawlIntensity
        let squishCycle = CGFloat(sin(stepPhase * 2.0))  // double freq for squish
        let stepSquashX = 1.0 + squishCycle * 0.06 * crawlIntensity
        let stepSquashY = 1.0 - squishCycle * 0.06 * crawlIntensity
        context.translateBy(x: 0, y: hop)
        context.scaleBy(x: stepSquashX, y: stepSquashY)

        let palette = palette(forStamina: stamina)
        let breath = 1 + CGFloat(sin(wobblePhase * 1.35)) * 0.006
        context.scaleBy(x: breath, y: 1 / breath)

        drawShadow(context: context, phase: wobblePhase)
        let body = buildBodyPath(phase: wobblePhase, emotion: emotion)
        fillBody(context: context, path: body, palette: palette)
        drawHighlight(context: context)

        drawFace(context: context, face: face(for: emotion), palette: palette)

        if emotion == .sleepy || emotion == .exhausted {
            drawSleepMarks(context: context, phase: wobblePhase)
        }

        context.restoreGState()
    }

    private func face(for emotion: SlimeEmotion) -> Face {
        switch emotion {
        case .happy, .grabbing:
            return .happy
        case .excited:
            return .wink
        case .sad:
            return .sad
        case .jumping, .falling, .landed:
            return .surprised
        case .sleepy, .exhausted:
            return .sleepy
        default:
            return .neutral
        }
    }

    // MARK: Body

    private func drawShadow(context: CGContext, phase: Double) {
        let shift = CGFloat(sin(phase * 1.7)) * 1.0
        context.saveGState()
        context.setFillColor(CGColor(red: 0.03, green: 0.03, blue: 0.05, alpha: 0.2))
        context.fillEllipse(in: CGRect(x: -baseWidth * 0.42 + shift, y: -baseHeight * 0.52, width: baseWidth * 0.84, height: baseHeight * 0.16))
        context.restoreGState()
    }

    private func buildBodyPath(phase: Double, emotion: SlimeEmotion) -> CGPath {
        let w = baseWidth
        let h = baseHeight
        let drift = CGFloat(sin(phase * 2.0)) * w * 0.004

        let squash: CGFloat
        switch emotion {
        case .landed:
            squash = 3.2
        case .jumping, .falling:
            squash = -1.4
        case .sleepy, .exhausted:
            squash = 1.0
        default:
            squash = 0
        }

        let bottom = -h * 0.40 - squash
        let top = h * 0.52

        // Airborne = rounded bottom, on surface = flat bottom.
        let airborne = (emotion == .jumping || emotion == .falling)
        let path = CGMutablePath()

        // Start at bottom-left corner.
        let bx = w * 0.46
        path.move(to: CGPoint(x: -bx + drift, y: bottom))

        // Bottom edge — flat line when on surface, rounded belly when airborne.
        if airborne {
            // Rounded bottom: curve down through a low midpoint then back up.
            let belly = bottom - h * 0.14
            path.addCurve(
                to: CGPoint(x: drift, y: belly),
                control1: CGPoint(x: -w * 0.30 + drift, y: bottom),
                control2: CGPoint(x: -w * 0.12 + drift, y: belly)
            )
            path.addCurve(
                to: CGPoint(x: bx + drift, y: bottom),
                control1: CGPoint(x: w * 0.12 + drift, y: belly),
                control2: CGPoint(x: w * 0.30 + drift, y: bottom)
            )
        } else {
            // Flat bottom: nearly straight line.
            path.addLine(to: CGPoint(x: bx + drift, y: bottom))
        }

        // Right side — bulges out then curves inward toward top.
        path.addCurve(
            to: CGPoint(x: w * 0.44 + drift, y: h * 0.08),
            control1: CGPoint(x: w * 0.54 + drift, y: bottom + h * 0.18),
            control2: CGPoint(x: w * 0.54 + drift, y: h * -0.06)
        )

        // Right shoulder up to dome.
        path.addCurve(
            to: CGPoint(x: drift, y: top),
            control1: CGPoint(x: w * 0.44 + drift, y: h * 0.30),
            control2: CGPoint(x: w * 0.30 + drift, y: top)
        )

        // Dome top to left shoulder.
        path.addCurve(
            to: CGPoint(x: -w * 0.44 + drift, y: h * 0.08),
            control1: CGPoint(x: -w * 0.30 + drift, y: top),
            control2: CGPoint(x: -w * 0.44 + drift, y: h * 0.30)
        )

        // Left side — curves down and inward toward bottom.
        path.addCurve(
            to: CGPoint(x: -bx + drift, y: bottom),
            control1: CGPoint(x: -w * 0.54 + drift, y: h * -0.06),
            control2: CGPoint(x: -w * 0.54 + drift, y: bottom + h * 0.18)
        )

        path.closeSubpath()
        return path
    }

    private func fillBody(context: CGContext, path: CGPath, palette: Palette) {
        context.saveGState()
        context.addPath(path)
        context.clip()

        if let gradient = CGGradient(
            colorsSpace: CGColorSpaceCreateDeviceRGB(),
            colors: [palette.top, palette.mid, palette.bottom] as CFArray,
            locations: [0.0, 0.55, 1.0]
        ) {
            context.drawLinearGradient(
                gradient,
                start: CGPoint(x: 0, y: baseHeight * 0.52),
                end: CGPoint(x: 0, y: -baseHeight * 0.48),
                options: []
            )
        }

        // Gentle lower shade.
        context.setFillColor(CGColor(red: rgba(palette.bottom).r * 0.9, green: rgba(palette.bottom).g * 0.9, blue: rgba(palette.bottom).b * 0.9, alpha: 0.35))
        let shade = CGMutablePath()
        shade.move(to: CGPoint(x: -baseWidth * 0.36, y: -baseHeight * 0.31))
        shade.addCurve(
            to: CGPoint(x: baseWidth * 0.36, y: -baseHeight * 0.31),
            control1: CGPoint(x: -baseWidth * 0.14, y: -baseHeight * 0.42),
            control2: CGPoint(x: baseWidth * 0.14, y: -baseHeight * 0.42)
        )
        shade.addLine(to: CGPoint(x: baseWidth * 0.36, y: -baseHeight * 0.58))
        shade.addLine(to: CGPoint(x: -baseWidth * 0.36, y: -baseHeight * 0.58))
        shade.closeSubpath()
        context.addPath(shade)
        context.fillPath()

        context.restoreGState()

        context.saveGState()
        context.addPath(path)
        context.setStrokeColor(palette.stroke)
        context.setLineWidth(3.0)
        context.setLineJoin(.round)
        context.setLineCap(.round)
        context.strokePath()
        context.restoreGState()
    }

    private func drawHighlight(context: CGContext) {
        context.saveGState()
        // Large primary gloss spot — upper left.
        context.setFillColor(CGColor(red: 1, green: 1, blue: 1, alpha: 0.90))
        context.saveGState()
        context.translateBy(x: -baseWidth * 0.18, y: baseHeight * 0.22)
        context.rotate(by: 0.3)
        context.fillEllipse(in: CGRect(x: -baseWidth * 0.14, y: -baseHeight * 0.08, width: baseWidth * 0.28, height: baseHeight * 0.16))
        context.restoreGState()
        // Smaller accent gloss below-left of main.
        context.setFillColor(CGColor(red: 1, green: 1, blue: 1, alpha: 0.70))
        context.fillEllipse(in: CGRect(x: -baseWidth * 0.10, y: baseHeight * 0.08, width: baseWidth * 0.12, height: baseHeight * 0.08))
        context.restoreGState()
    }

    // MARK: Face

    private func drawFace(context: CGContext, face: Face, palette: Palette) {
        let eyeY: CGFloat = baseHeight * 0.03
        let eyeGap: CGFloat = baseWidth * 0.17

        switch face {
        case .happy:
            drawDotEye(context: context, at: CGPoint(x: -eyeGap, y: eyeY), radius: 3.9)
            drawDotEye(context: context, at: CGPoint(x: eyeGap, y: eyeY), radius: 3.9)
            drawSmileMouth(context: context, palette: palette)

        case .neutral:
            drawDotEye(context: context, at: CGPoint(x: -eyeGap, y: eyeY), radius: 3.8)
            drawDotEye(context: context, at: CGPoint(x: eyeGap, y: eyeY), radius: 3.8)
            drawFlatMouth(context: context, offsetY: -baseHeight * 0.17)

        case .sad:
            let left = CGPoint(x: -eyeGap, y: eyeY)
            let right = CGPoint(x: eyeGap, y: eyeY)
            drawDotEye(context: context, at: left, radius: 3.8)
            drawDotEye(context: context, at: right, radius: 3.8)
            drawBrow(context: context, at: left, mirrored: false)
            drawBrow(context: context, at: right, mirrored: true)
            drawFrown(context: context)
            drawCheeks(context: context, palette: palette)

        case .surprised:
            let left = CGPoint(x: -eyeGap, y: eyeY)
            let right = CGPoint(x: eyeGap, y: eyeY)
            drawDotEye(context: context, at: left, radius: 3.8)
            drawDotEye(context: context, at: right, radius: 3.8)
            drawBrow(context: context, at: left, mirrored: false)
            drawBrow(context: context, at: right, mirrored: true)
            drawOMouth(context: context, y: -baseHeight * 0.18, w: 9.2, h: 7.6)
            drawCheeks(context: context, palette: palette)

        case .wink:
            drawWinkEye(context: context, at: CGPoint(x: -eyeGap, y: eyeY + 0.1))
            drawDotEye(context: context, at: CGPoint(x: eyeGap, y: eyeY), radius: 3.8)
            drawOMouth(context: context, y: -baseHeight * 0.18, w: 7.0, h: 9.0)
            drawCheeks(context: context, palette: palette)

        case .sleepy:
            drawSleepEye(context: context, at: CGPoint(x: -eyeGap, y: eyeY))
            drawSleepEye(context: context, at: CGPoint(x: eyeGap, y: eyeY))
            drawFlatMouth(context: context, offsetY: -baseHeight * 0.17)
        }
    }

    private func drawDotEye(context: CGContext, at point: CGPoint, radius: CGFloat) {
        context.saveGState()
        context.setFillColor(CGColor(red: 0.11, green: 0.11, blue: 0.17, alpha: 1))
        context.fillEllipse(in: CGRect(x: point.x - radius, y: point.y - radius, width: radius * 2, height: radius * 2))
        context.restoreGState()
    }

    private func drawWinkEye(context: CGContext, at point: CGPoint) {
        context.saveGState()
        context.setStrokeColor(CGColor(red: 0.11, green: 0.11, blue: 0.17, alpha: 1))
        context.setLineWidth(2.2)
        context.setLineCap(.round)
        context.move(to: CGPoint(x: point.x - 3.0, y: point.y + 1.3))
        context.addLine(to: CGPoint(x: point.x + 2.6, y: point.y - 1.6))
        context.strokePath()
        context.restoreGState()
    }

    private func drawSleepEye(context: CGContext, at point: CGPoint) {
        context.saveGState()
        context.setStrokeColor(CGColor(red: 0.11, green: 0.11, blue: 0.17, alpha: 1))
        context.setLineWidth(1.9)
        context.setLineCap(.round)
        let path = CGMutablePath()
        path.move(to: CGPoint(x: point.x - 2.9, y: point.y))
        path.addCurve(
            to: CGPoint(x: point.x + 2.9, y: point.y),
            control1: CGPoint(x: point.x - 1.0, y: point.y - 2.0),
            control2: CGPoint(x: point.x + 1.0, y: point.y - 2.0)
        )
        context.addPath(path)
        context.strokePath()
        context.restoreGState()
    }

    private func drawBrow(context: CGContext, at point: CGPoint, mirrored: Bool) {
        let d: CGFloat = mirrored ? 1 : -1
        context.saveGState()
        context.setStrokeColor(CGColor(red: 0.14, green: 0.14, blue: 0.2, alpha: 0.92))
        context.setLineWidth(1.7)
        context.setLineCap(.round)
        context.move(to: CGPoint(x: point.x - 3.0, y: point.y + 5.9 + d))
        context.addLine(to: CGPoint(x: point.x + 3.0, y: point.y + 4.2 - d))
        context.strokePath()
        context.restoreGState()
    }

    private func drawSmileMouth(context: CGContext, palette: Palette) {
        let y = -baseHeight * 0.17
        let w = baseWidth * 0.15

        context.saveGState()
        context.setFillColor(palette.mouthFill)
        context.setStrokeColor(CGColor(red: 0.12, green: 0.11, blue: 0.18, alpha: 1))
        context.setLineWidth(1.8)

        let path = CGMutablePath()
        path.move(to: CGPoint(x: -w, y: y + 2.6))
        path.addCurve(
            to: CGPoint(x: w, y: y + 2.6),
            control1: CGPoint(x: -w * 0.45, y: y - 5.7),
            control2: CGPoint(x: w * 0.45, y: y - 5.7)
        )
        path.addCurve(
            to: CGPoint(x: -w, y: y + 2.6),
            control1: CGPoint(x: w * 0.72, y: y + 5.0),
            control2: CGPoint(x: -w * 0.72, y: y + 5.0)
        )
        path.closeSubpath()

        context.addPath(path)
        context.drawPath(using: .fillStroke)

        context.setFillColor(palette.tongue)
        context.fillEllipse(in: CGRect(x: -3.4, y: y - 3.2, width: 6.8, height: 3.8))

        context.restoreGState()
    }

    private func drawFlatMouth(context: CGContext, offsetY: CGFloat) {
        context.saveGState()
        context.setStrokeColor(CGColor(red: 0.11, green: 0.11, blue: 0.17, alpha: 1))
        context.setLineWidth(1.8)
        context.setLineCap(.round)
        context.move(to: CGPoint(x: -4.2, y: offsetY))
        context.addLine(to: CGPoint(x: 4.2, y: offsetY - 0.2))
        context.strokePath()
        context.restoreGState()
    }

    private func drawFrown(context: CGContext) {
        let y = -baseHeight * 0.17
        let w = baseWidth * 0.14
        context.saveGState()
        context.setStrokeColor(CGColor(red: 0.11, green: 0.11, blue: 0.17, alpha: 1))
        context.setLineWidth(1.9)
        context.setLineCap(.round)
        let path = CGMutablePath()
        path.move(to: CGPoint(x: -w, y: y - 1.8))
        path.addCurve(
            to: CGPoint(x: w, y: y - 1.8),
            control1: CGPoint(x: -w * 0.45, y: y + 4.8),
            control2: CGPoint(x: w * 0.45, y: y + 4.8)
        )
        context.addPath(path)
        context.strokePath()
        context.restoreGState()
    }

    private func drawOMouth(context: CGContext, y: CGFloat, w: CGFloat, h: CGFloat) {
        context.saveGState()
        context.setFillColor(CGColor(red: 0.14, green: 0.13, blue: 0.21, alpha: 1))
        context.fillEllipse(in: CGRect(x: -w * 0.5, y: y - h * 0.5, width: w, height: h))
        context.restoreGState()
    }

    private func drawCheeks(context: CGContext, palette: Palette) {
        context.saveGState()
        context.setFillColor(palette.cheek)
        context.fillEllipse(in: CGRect(x: -baseWidth * 0.33, y: -baseHeight * 0.11, width: baseWidth * 0.11, height: baseHeight * 0.08))
        context.fillEllipse(in: CGRect(x: baseWidth * 0.22, y: -baseHeight * 0.11, width: baseWidth * 0.11, height: baseHeight * 0.08))
        context.restoreGState()
    }

    private func drawSleepMarks(context: CGContext, phase: Double) {
        let shift = CGFloat(sin(phase * 1.3)) * 1.1
        context.saveGState()
        context.setStrokeColor(CGColor(red: 0.2, green: 0.22, blue: 0.32, alpha: 0.78))
        context.setLineWidth(1.8)
        context.setLineCap(.round)

        drawZ(context: context, origin: CGPoint(x: baseWidth * 0.2 + shift, y: baseHeight * 0.3), size: 6)
        drawZ(context: context, origin: CGPoint(x: baseWidth * 0.3 + shift, y: baseHeight * 0.39), size: 5.2)

        context.restoreGState()
    }

    private func drawZ(context: CGContext, origin: CGPoint, size: CGFloat) {
        let path = CGMutablePath()
        path.move(to: CGPoint(x: origin.x - size * 0.5, y: origin.y + size * 0.4))
        path.addLine(to: CGPoint(x: origin.x + size * 0.5, y: origin.y + size * 0.4))
        path.addLine(to: CGPoint(x: origin.x - size * 0.42, y: origin.y - size * 0.36))
        path.addLine(to: CGPoint(x: origin.x + size * 0.5, y: origin.y - size * 0.36))
        context.addPath(path)
        context.strokePath()
    }

    // MARK: Palette

    private func palette(forStamina stamina: CGFloat) -> Palette {
        let red = makePalette(top: (0.98, 0.43, 0.43), mid: (0.96, 0.32, 0.35), bottom: (0.9, 0.24, 0.3), cheekAlpha: 0.3)
        let orange = makePalette(top: (0.99, 0.79, 0.35), mid: (0.98, 0.7, 0.27), bottom: (0.94, 0.58, 0.24), cheekAlpha: 0.34)
        let green = makePalette(top: (0.5, 0.86, 0.48), mid: (0.42, 0.79, 0.42), bottom: (0.34, 0.71, 0.38), cheekAlpha: 0.35)
        let blue = makePalette(top: (0.39, 0.79, 0.97), mid: (0.31, 0.72, 0.93), bottom: (0.24, 0.62, 0.88), cheekAlpha: 0.42)

        let s = clamp(stamina, 0, 100)
        if s <= 25 { return mixPalette(red, orange, t: s / 25) }
        if s <= 50 { return mixPalette(orange, green, t: (s - 25) / 25) }
        if s <= 80 { return mixPalette(green, blue, t: (s - 50) / 30) }
        return blue
    }

    private func makePalette(
        top: (CGFloat, CGFloat, CGFloat),
        mid: (CGFloat, CGFloat, CGFloat),
        bottom: (CGFloat, CGFloat, CGFloat),
        cheekAlpha: CGFloat
    ) -> Palette {
        Palette(
            top: CGColor(red: top.0, green: top.1, blue: top.2, alpha: 1),
            mid: CGColor(red: mid.0, green: mid.1, blue: mid.2, alpha: 1),
            bottom: CGColor(red: bottom.0, green: bottom.1, blue: bottom.2, alpha: 1),
            stroke: CGColor(red: 0.24, green: 0.22, blue: 0.33, alpha: 0.97),
            cheek: CGColor(red: 1.0, green: 0.75, blue: 0.83, alpha: cheekAlpha),
            mouthFill: CGColor(red: 0.19, green: 0.16, blue: 0.27, alpha: 1),
            tongue: CGColor(red: 0.95, green: 0.43, blue: 0.5, alpha: 0.92)
        )
    }

    private func mixPalette(_ a: Palette, _ b: Palette, t: CGFloat) -> Palette {
        let tt = clamp(t, 0, 1)
        return Palette(
            top: lerpColor(a.top, b.top, tt),
            mid: lerpColor(a.mid, b.mid, tt),
            bottom: lerpColor(a.bottom, b.bottom, tt),
            stroke: lerpColor(a.stroke, b.stroke, tt),
            cheek: lerpColor(a.cheek, b.cheek, tt),
            mouthFill: lerpColor(a.mouthFill, b.mouthFill, tt),
            tongue: lerpColor(a.tongue, b.tongue, tt)
        )
    }

    private func lerpColor(_ a: CGColor, _ b: CGColor, _ t: CGFloat) -> CGColor {
        let av = rgba(a)
        let bv = rgba(b)
        return CGColor(
            red: av.r + (bv.r - av.r) * t,
            green: av.g + (bv.g - av.g) * t,
            blue: av.b + (bv.b - av.b) * t,
            alpha: av.a + (bv.a - av.a) * t
        )
    }

    private func rgba(_ color: CGColor) -> (r: CGFloat, g: CGFloat, b: CGFloat, a: CGFloat) {
        guard let converted = color.converted(to: CGColorSpaceCreateDeviceRGB(), intent: .defaultIntent, options: nil),
              let c = converted.components, c.count >= 4 else {
            return (0, 0, 0, 1)
        }
        return (c[0], c[1], c[2], c[3])
    }

    private func clamp(_ value: CGFloat, _ minValue: CGFloat, _ maxValue: CGFloat) -> CGFloat {
        max(minValue, min(maxValue, value))
    }
}
