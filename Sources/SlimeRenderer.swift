import AppKit
import CoreGraphics

struct SlimeRenderer {
    let baseWidth: CGFloat = 60
    let baseHeight: CGFloat = 64

    private struct Palette {
        let top: CGColor
        let bottom: CGColor
        let stroke: CGColor
        let inner: CGColor
        let blush: CGColor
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
        wobblePhase: Double
    ) {
        context.saveGState()
        context.translateBy(x: position.x, y: position.y)
        context.rotate(by: rotation)
        context.scaleBy(x: squashX, y: squashY)

        let _ = slimeColor
        let palette = palette(forStamina: stamina)
        let pulse = 1 + CGFloat(sin(wobblePhase * 1.7)) * 0.018
        context.scaleBy(x: pulse, y: 1 / pulse)

        drawShadow(context: context, wobblePhase: wobblePhase, emotion: emotion)

        let bodyPath = buildBlobPath(
            width: baseWidth,
            height: baseHeight,
            wobble: wobblePhase,
            emotion: emotion,
            stamina: stamina
        )

        fillBody(context: context, path: bodyPath, palette: palette)
        drawInnerGel(context: context, wobblePhase: wobblePhase, palette: palette)
        drawHighlights(context: context, wobblePhase: wobblePhase)
        drawDrips(context: context, emotion: emotion, stamina: stamina, wobblePhase: wobblePhase, palette: palette)

        if stamina < 25 {
            drawLowStaminaPulse(context: context, path: bodyPath, intensity: (25 - stamina) / 25)
        }

        drawFace(
            context: context,
            emotion: emotion,
            mousePos: mousePos,
            position: position,
            squashX: squashX,
            squashY: squashY,
            wobblePhase: wobblePhase,
            palette: palette
        )

        if emotion == .exhausted || emotion == .sleepy {
            drawSleepGlyphs(context: context, wobblePhase: wobblePhase)
        }

        context.restoreGState()
    }

    private func palette(forStamina stamina: CGFloat) -> Palette {
        let red = Palette(
            top: CGColor(red: 0.98, green: 0.49, blue: 0.48, alpha: 1),
            bottom: CGColor(red: 0.87, green: 0.24, blue: 0.3, alpha: 1),
            stroke: CGColor(red: 0.44, green: 0.11, blue: 0.17, alpha: 0.93),
            inner: CGColor(red: 1.0, green: 0.8, blue: 0.82, alpha: 0.2),
            blush: CGColor(red: 1.0, green: 0.7, blue: 0.74, alpha: 0.32)
        )
        let orange = Palette(
            top: CGColor(red: 1.0, green: 0.78, blue: 0.42, alpha: 1),
            bottom: CGColor(red: 0.93, green: 0.58, blue: 0.27, alpha: 1),
            stroke: CGColor(red: 0.49, green: 0.25, blue: 0.12, alpha: 0.92),
            inner: CGColor(red: 1.0, green: 0.92, blue: 0.7, alpha: 0.23),
            blush: CGColor(red: 1.0, green: 0.66, blue: 0.71, alpha: 0.4)
        )
        let green = Palette(
            top: CGColor(red: 0.55, green: 0.9, blue: 0.62, alpha: 1),
            bottom: CGColor(red: 0.31, green: 0.75, blue: 0.44, alpha: 1),
            stroke: CGColor(red: 0.15, green: 0.37, blue: 0.2, alpha: 0.92),
            inner: CGColor(red: 0.88, green: 1.0, blue: 0.9, alpha: 0.24),
            blush: CGColor(red: 1.0, green: 0.76, blue: 0.8, alpha: 0.45)
        )
        let blue = Palette(
            top: CGColor(red: 0.57, green: 0.83, blue: 1.0, alpha: 1),
            bottom: CGColor(red: 0.35, green: 0.67, blue: 0.95, alpha: 1),
            stroke: CGColor(red: 0.14, green: 0.25, blue: 0.44, alpha: 0.92),
            inner: CGColor(red: 0.86, green: 0.95, blue: 1.0, alpha: 0.27),
            blush: CGColor(red: 1.0, green: 0.75, blue: 0.82, alpha: 0.52)
        )

        let s = clamp(stamina, 0, 100)
        if s <= 25 {
            return mixPalette(red, orange, t: s / 25)
        }
        if s <= 50 {
            return mixPalette(orange, green, t: (s - 25) / 25)
        }
        if s <= 80 {
            return mixPalette(green, blue, t: (s - 50) / 30)
        }
        return blue
    }

    private func mixPalette(_ a: Palette, _ b: Palette, t: CGFloat) -> Palette {
        let tt = clamp(t, 0, 1)
        return Palette(
            top: lerpColor(a.top, b.top, tt),
            bottom: lerpColor(a.bottom, b.bottom, tt),
            stroke: lerpColor(a.stroke, b.stroke, tt),
            inner: lerpColor(a.inner, b.inner, tt),
            blush: lerpColor(a.blush, b.blush, tt)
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
              let components = converted.components, components.count >= 4 else {
            return (0, 0, 0, 1)
        }
        return (components[0], components[1], components[2], components[3])
    }

    private func drawShadow(context: CGContext, wobblePhase: Double, emotion: SlimeEmotion) {
        let w = baseWidth
        let h = baseHeight
        let squeeze = emotion == .landed ? 1.1 : 1.0
        let wobble = CGFloat(sin(wobblePhase * 1.9)) * 1.8

        context.saveGState()
        context.setAlpha(0.2)
        context.setFillColor(CGColor(red: 0.06, green: 0.09, blue: 0.16, alpha: 1))
        let shadowRect = CGRect(
            x: -w * 0.5 * squeeze + wobble,
            y: -h * 0.62,
            width: w * squeeze,
            height: h * 0.2
        )
        context.fillEllipse(in: shadowRect)
        context.restoreGState()
    }

    private func fillBody(context: CGContext, path: CGPath, palette: Palette) {
        context.saveGState()
        context.addPath(path)
        context.clip()

        if let gradient = CGGradient(
            colorsSpace: CGColorSpaceCreateDeviceRGB(),
            colors: [palette.top, palette.bottom] as CFArray,
            locations: [0.0, 1.0]
        ) {
            context.drawLinearGradient(
                gradient,
                start: CGPoint(x: 0, y: baseHeight * 0.7),
                end: CGPoint(x: 0, y: -baseHeight * 0.72),
                options: []
            )
        }

        context.restoreGState()

        context.saveGState()
        context.addPath(path)
        context.setStrokeColor(palette.stroke)
        context.setLineWidth(2.8)
        context.setLineJoin(.round)
        context.setLineCap(.round)
        context.strokePath()
        context.restoreGState()
    }

    private func drawInnerGel(context: CGContext, wobblePhase: Double, palette: Palette) {
        let wobbleX = CGFloat(sin(wobblePhase * 1.3)) * 1.2
        let innerPath = buildBlobPath(
            width: baseWidth * 0.78,
            height: baseHeight * 0.72,
            wobble: wobblePhase * 0.8,
            emotion: .idle,
            stamina: 100
        )

        context.saveGState()
        context.translateBy(x: wobbleX, y: baseHeight * 0.04)
        context.addPath(innerPath)
        context.setFillColor(palette.inner)
        context.fillPath()
        context.restoreGState()
    }

    private func drawHighlights(context: CGContext, wobblePhase: Double) {
        let shift = CGFloat(sin(wobblePhase * 2.2)) * 0.7

        context.saveGState()
        context.setFillColor(CGColor(red: 1, green: 1, blue: 1, alpha: 0.76))
        context.fillEllipse(in: CGRect(x: -baseWidth * 0.3 + shift, y: baseHeight * 0.14, width: baseWidth * 0.24, height: baseHeight * 0.19))
        context.setFillColor(CGColor(red: 1, green: 1, blue: 1, alpha: 0.52))
        context.fillEllipse(in: CGRect(x: -baseWidth * 0.17 + shift, y: baseHeight * 0.03, width: baseWidth * 0.12, height: baseHeight * 0.09))
        context.restoreGState()
    }

    private func drawDrips(
        context: CGContext,
        emotion: SlimeEmotion,
        stamina: CGFloat,
        wobblePhase: Double,
        palette: Palette
    ) {
        let shouldDraw = emotion == .falling || emotion == .grabbing || stamina < 18
        guard shouldDraw else { return }

        let dripSwing = CGFloat(sin(wobblePhase * 5.4))
        let dripLen: CGFloat = emotion == .falling ? 9 : 7
        let y = -baseHeight * 0.52

        context.saveGState()
        context.setFillColor(palette.bottom)

        let left = CGRect(x: -baseWidth * 0.26 + dripSwing * 0.9, y: y - dripLen, width: 6, height: dripLen)
        let center = CGRect(x: -2 + dripSwing * -0.6, y: y - dripLen * 0.75, width: 4.8, height: dripLen * 0.75)
        let right = CGRect(x: baseWidth * 0.2 + dripSwing * 0.8, y: y - dripLen * 0.85, width: 5.4, height: dripLen * 0.85)

        context.fillEllipse(in: left)
        context.fillEllipse(in: center)
        context.fillEllipse(in: right)
        context.restoreGState()
    }

    private func drawLowStaminaPulse(context: CGContext, path: CGPath, intensity: CGFloat) {
        context.saveGState()
        context.addPath(path)
        context.setLineWidth(2.3)
        context.setStrokeColor(CGColor(red: 1.0, green: 0.26, blue: 0.32, alpha: 0.25 + intensity * 0.45))
        context.strokePath()
        context.restoreGState()
    }

    private func buildBlobPath(
        width: CGFloat,
        height: CGFloat,
        wobble: Double,
        emotion: SlimeEmotion,
        stamina: CGFloat
    ) -> CGPath {
        let path = CGMutablePath()

        let wobbleX = CGFloat(sin(wobble * 2.0)) * width * 0.017
        let wobbleY = CGFloat(cos(wobble * 1.7)) * height * 0.01

        let left = -width * 0.5
        let right = width * 0.5
        let bottom = -height * 0.5
        let top = height * 0.54

        let flatten: CGFloat
        switch emotion {
        case .landed:
            flatten = 0.05
        case .jumping:
            flatten = -0.024
        case .falling:
            flatten = -0.015
        case .exhausted:
            flatten = 0.07
        default:
            flatten = stamina < 15 ? 0.04 : 0
        }

        let bottomY = bottom - height * flatten
        let topY = top - wobbleY

        path.move(to: CGPoint(x: left + width * 0.16 + wobbleX, y: bottomY))

        path.addCurve(
            to: CGPoint(x: right - width * 0.16 - wobbleX, y: bottomY),
            control1: CGPoint(x: left + width * 0.36, y: bottomY - height * 0.06),
            control2: CGPoint(x: right - width * 0.36, y: bottomY - height * 0.06)
        )

        path.addCurve(
            to: CGPoint(x: right + width * 0.01 + wobbleX, y: topY * 0.08),
            control1: CGPoint(x: right + width * 0.05, y: bottomY + height * 0.24),
            control2: CGPoint(x: right + width * 0.03, y: -height * 0.02)
        )

        path.addCurve(
            to: CGPoint(x: left - width * 0.01 - wobbleX, y: topY * 0.08),
            control1: CGPoint(x: right * 0.48, y: topY * 1.12),
            control2: CGPoint(x: left * 0.48, y: topY * 1.12)
        )

        path.addCurve(
            to: CGPoint(x: left + width * 0.16 + wobbleX, y: bottomY),
            control1: CGPoint(x: left - width * 0.03, y: -height * 0.02),
            control2: CGPoint(x: left - width * 0.05, y: bottomY + height * 0.24)
        )

        path.closeSubpath()
        return path
    }

    private func drawFace(
        context: CGContext,
        emotion: SlimeEmotion,
        mousePos: CGPoint,
        position: CGPoint,
        squashX: CGFloat,
        squashY: CGFloat,
        wobblePhase: Double,
        palette: Palette
    ) {
        let eyeY: CGFloat = baseHeight * 0.09
        let eyeSpacing: CGFloat = baseWidth * 0.19
        let baseEyeR: CGFloat = 6.4

        let dxRaw = (mousePos.x - position.x) / max(0.01, squashX)
        let dyRaw = (mousePos.y - position.y) / max(0.01, squashY)
        let dist = sqrt(dxRaw * dxRaw + dyRaw * dyRaw)
        let maxPupilOffset: CGFloat = 2.2
        let pupilDX: CGFloat = dist > 1 ? (dxRaw / dist) * maxPupilOffset : 0
        let pupilDY: CGFloat = dist > 1 ? (dyRaw / dist) * maxPupilOffset : 0

        let leftEyePos = CGPoint(x: -eyeSpacing, y: eyeY)
        let rightEyePos = CGPoint(x: eyeSpacing, y: eyeY)

        switch emotion {
        case .sleepy, .exhausted:
            drawSleepyEye(context: context, at: leftEyePos, radius: baseEyeR)
            drawSleepyEye(context: context, at: rightEyePos, radius: baseEyeR)
        default:
            let wide = emotion == .excited || emotion == .grabbing
            drawEye(context: context, at: leftEyePos, radius: baseEyeR, pupilDX: pupilDX, pupilDY: pupilDY, wide: wide)
            drawEye(context: context, at: rightEyePos, radius: baseEyeR, pupilDX: pupilDX, pupilDY: pupilDY, wide: wide)

            if emotion == .sad {
                drawSadBrow(context: context, eyePos: leftEyePos, dir: -1)
                drawSadBrow(context: context, eyePos: rightEyePos, dir: 1)
            }
        }

        if emotion == .happy || emotion == .excited || emotion == .grabbing {
            drawBlush(context: context, palette: palette, wobblePhase: wobblePhase)
        }

        let mouthY: CGFloat = -baseHeight * 0.15
        drawMouth(context: context, emotion: emotion, mouthY: mouthY)
    }

    private func drawEye(
        context: CGContext,
        at pos: CGPoint,
        radius: CGFloat,
        pupilDX: CGFloat,
        pupilDY: CGFloat,
        wide: Bool
    ) {
        let r = wide ? radius * 1.12 : radius

        context.saveGState()
        context.setFillColor(CGColor(red: 0.08, green: 0.08, blue: 0.14, alpha: 1))
        context.fillEllipse(in: CGRect(x: pos.x - r, y: pos.y - r, width: r * 2, height: r * 2))

        let pr: CGFloat = wide ? 2.3 : 2.0
        context.setFillColor(CGColor(red: 1, green: 1, blue: 1, alpha: 0.95))
        context.fillEllipse(in: CGRect(x: pos.x + pupilDX - pr * 0.5, y: pos.y + pupilDY + pr * 0.2, width: pr, height: pr))
        context.restoreGState()
    }

    private func drawSleepyEye(context: CGContext, at pos: CGPoint, radius: CGFloat) {
        context.saveGState()
        context.setStrokeColor(CGColor(red: 0.12, green: 0.15, blue: 0.24, alpha: 0.96))
        context.setLineWidth(2.4)
        context.setLineCap(.round)

        let path = CGMutablePath()
        path.move(to: CGPoint(x: pos.x - radius * 0.95, y: pos.y + 0.2))
        path.addCurve(
            to: CGPoint(x: pos.x + radius * 0.95, y: pos.y + 0.2),
            control1: CGPoint(x: pos.x - radius * 0.35, y: pos.y - radius * 0.7),
            control2: CGPoint(x: pos.x + radius * 0.35, y: pos.y - radius * 0.7)
        )
        context.addPath(path)
        context.strokePath()
        context.restoreGState()
    }

    private func drawSadBrow(context: CGContext, eyePos: CGPoint, dir: CGFloat) {
        context.saveGState()
        context.setStrokeColor(CGColor(red: 0.12, green: 0.14, blue: 0.25, alpha: 0.8))
        context.setLineWidth(1.7)
        context.setLineCap(.round)

        let browPath = CGMutablePath()
        browPath.move(to: CGPoint(x: eyePos.x - 4.5, y: eyePos.y + 8.5 + dir * 1.1))
        browPath.addLine(to: CGPoint(x: eyePos.x + 4.5, y: eyePos.y + 7.1 - dir * 1.1))
        context.addPath(browPath)
        context.strokePath()
        context.restoreGState()
    }

    private func drawBlush(context: CGContext, palette: Palette, wobblePhase: Double) {
        let wobble = CGFloat(sin(wobblePhase * 2.5)) * 0.3

        context.saveGState()
        context.setFillColor(palette.blush)
        context.fillEllipse(in: CGRect(x: -baseWidth * 0.36, y: -baseHeight * 0.1 + wobble, width: baseWidth * 0.14, height: baseHeight * 0.1))
        context.fillEllipse(in: CGRect(x: baseWidth * 0.22, y: -baseHeight * 0.1 - wobble, width: baseWidth * 0.14, height: baseHeight * 0.1))
        context.restoreGState()
    }

    private func drawMouth(context: CGContext, emotion: SlimeEmotion, mouthY: CGFloat) {
        context.saveGState()
        context.setStrokeColor(CGColor(red: 0.12, green: 0.15, blue: 0.23, alpha: 0.95))
        context.setLineWidth(2.0)
        context.setLineCap(.round)

        let w: CGFloat = baseWidth * 0.17

        switch emotion {
        case .happy, .grabbing:
            let smile = CGMutablePath()
            smile.move(to: CGPoint(x: -w, y: mouthY))
            smile.addCurve(
                to: CGPoint(x: w, y: mouthY),
                control1: CGPoint(x: -w * 0.45, y: mouthY - baseHeight * 0.13),
                control2: CGPoint(x: w * 0.45, y: mouthY - baseHeight * 0.13)
            )
            context.addPath(smile)
            context.strokePath()

        case .excited:
            context.setFillColor(CGColor(red: 0.16, green: 0.11, blue: 0.2, alpha: 0.96))
            let openMouth = CGRect(x: -w * 0.45, y: mouthY - 5.4, width: w * 0.9, height: 9)
            context.fillEllipse(in: openMouth)

        case .sad:
            let frown = CGMutablePath()
            frown.move(to: CGPoint(x: -w, y: mouthY - baseHeight * 0.08))
            frown.addCurve(
                to: CGPoint(x: w, y: mouthY - baseHeight * 0.08),
                control1: CGPoint(x: -w * 0.45, y: mouthY + baseHeight * 0.07),
                control2: CGPoint(x: w * 0.45, y: mouthY + baseHeight * 0.07)
            )
            context.addPath(frown)
            context.strokePath()

        case .jumping, .falling, .landed, .climbing:
            context.setFillColor(CGColor(red: 0.14, green: 0.12, blue: 0.2, alpha: 0.93))
            context.fillEllipse(in: CGRect(x: -3.8, y: mouthY - 3.5, width: 7.6, height: 7))

        case .sleepy, .exhausted:
            let sleepy = CGMutablePath()
            sleepy.move(to: CGPoint(x: -w * 0.62, y: mouthY + 0.6))
            sleepy.addLine(to: CGPoint(x: w * 0.62, y: mouthY - 0.4))
            context.addPath(sleepy)
            context.strokePath()

        default:
            let neutral = CGMutablePath()
            neutral.move(to: CGPoint(x: -w * 0.58, y: mouthY))
            neutral.addLine(to: CGPoint(x: w * 0.58, y: mouthY))
            context.addPath(neutral)
            context.strokePath()
        }

        context.restoreGState()
    }

    private func drawSleepGlyphs(context: CGContext, wobblePhase: Double) {
        let drift = CGFloat(sin(wobblePhase * 1.4)) * 2.4

        context.saveGState()
        context.setStrokeColor(CGColor(red: 0.25, green: 0.3, blue: 0.46, alpha: 0.7))
        context.setLineWidth(2)
        context.setLineCap(.round)

        drawGlyphZ(context: context, origin: CGPoint(x: baseWidth * 0.26 + drift, y: baseHeight * 0.28))
        drawGlyphZ(context: context, origin: CGPoint(x: baseWidth * 0.36 + drift * 1.1, y: baseHeight * 0.42))
        context.restoreGState()
    }

    private func drawGlyphZ(context: CGContext, origin: CGPoint) {
        let size: CGFloat = 7.5
        let zPath = CGMutablePath()
        zPath.move(to: CGPoint(x: origin.x - size * 0.5, y: origin.y + size * 0.46))
        zPath.addLine(to: CGPoint(x: origin.x + size * 0.52, y: origin.y + size * 0.46))
        zPath.addLine(to: CGPoint(x: origin.x - size * 0.44, y: origin.y - size * 0.42))
        zPath.addLine(to: CGPoint(x: origin.x + size * 0.54, y: origin.y - size * 0.42))
        context.addPath(zPath)
        context.strokePath()
    }

    private func clamp(_ v: CGFloat, _ lo: CGFloat, _ hi: CGFloat) -> CGFloat {
        max(lo, min(hi, v))
    }
}
