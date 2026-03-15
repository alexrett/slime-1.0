import CoreGraphics
import Foundation
import QuartzCore

enum SlimeEmotion {
    case idle
    case happy
    case excited
    case jumping
    case falling
    case landed
    case sad
    case sleepy
    case climbing
    case grabbing
    case exhausted  // stamina < 10, frozen/sleeping
}

class SlimeState {
    var emotion: SlimeEmotion = .idle
    var emotionTimer: Double = 0
    var idleTime: Double = 0

    // ── Stamina ──
    var stamina: CGFloat = 100        // 0..100
    var visualStamina: CGFloat = 100  // smoothed for rendering transitions
    var isExhausted: Bool { stamina < 10 }
    var cursorOnSlimeTimer: Double = 0 // how long cursor has been hovering over slime

    // Color tiers: >80 blue, >50 green, >25 orange, <=25 red
    var slimeColor: SlimeColor {
        if stamina > 80 { return .blue }
        if stamina > 50 { return .green }
        if stamina > 25 { return .orange }
        return .red
    }

    enum SlimeColor { case blue, green, orange, red }

    // Distance tracking for stamina drain
    var lastPosition: CGPoint = .zero
    var screenPerimeter: CGFloat = 1  // set from screen bounds

    // Squash/stretch
    var squashX: CGFloat = 1.0
    var squashY: CGFloat = 1.0
    var squashVelocity: CGFloat = 0.0
    var wobblePhase: Double = 0

    let springK: CGFloat = 17.5
    let springDamp: CGFloat = 3.6

    private var prevVelocityY: CGFloat = 0
    private var prevOnSurface: Bool = false
    private var sadTimer: Double = 0
    private var hoverPulseTimer: Double = 0
    private var tapComboTimer: Double = 0
    private var tapComboCount: Int = 0
    private var rageTimer: Double = 0
    private var calmHighStaminaTimer: Double = 0
    private(set) var napIntent: Bool = false

    var isRaging: Bool { rageTimer > 0 }
    var wantsNap: Bool { napIntent && !isExhausted && !isRaging }

    func registerTapOnSlime() {
        if tapComboTimer <= 0 {
            tapComboCount = 0
        }
        tapComboTimer = 1.6
        tapComboCount += 1
        emotion = .excited
        emotionTimer = 0.14
        napIntent = false
        calmHighStaminaTimer = 0

        if tapComboCount >= 5 {
            rageTimer = 10.0
            tapComboCount = 0
            tapComboTimer = 0
        }
    }

    func update(dt: Double, physics: SlimePhysics, mousePos: CGPoint, mouseSpeed: CGFloat, isBeingDragged: Bool = false) {
        wobblePhase += dt * 2.5

        if tapComboTimer > 0 { tapComboTimer -= dt }
        if rageTimer > 0 { rageTimer = max(0, rageTimer - dt) }

        let distToMouse = hypot(mousePos.x - physics.position.x, mousePos.y - physics.position.y)
        let slimeRadius = physics.slimeR

        // ── Stamina: drain from movement ──
        // 10 stamina per 20% of screen perimeter traveled
        let moved = hypot(physics.position.x - lastPosition.x, physics.position.y - lastPosition.y)
        lastPosition = physics.position

        if !isBeingDragged {
            let edgeFraction = max(1, screenPerimeter * 0.2)
            let movementDrain = (moved / edgeFraction) * 10
            if movementDrain > 0 {
                stamina = max(0, stamina - movementDrain)
            }
        }

        // ── Stamina: drain from landing (falls hurt) ──
        let justLanded = !prevOnSurface && physics.onSurface && abs(prevVelocityY) > 100
        if justLanded {
            emotionTimer = 0.3
            let impact = clamp((abs(prevVelocityY) - 100) / 700, 0, 1)
            setSquash(1.12 + impact * 0.24)
            let fallDamage = min(abs(prevVelocityY) / 50, 15) // up to 15% stamina loss
            stamina = max(0, stamina - fallDamage)
            if physics.landingSpeed > 400 {
                sadTimer = 1.5
            }
        }

        if physics.fellFromPlatform {
            sadTimer = 1.5
            stamina = max(0, stamina - 8)
            setSquash(1.2)
        }

        let canPrepareNap =
            !isBeingDragged &&
            !isExhausted &&
            !isRaging &&
            !physics.grabbedCursor &&
            stamina > 88 &&
            distToMouse > 220 &&
            mouseSpeed < 115
        if canPrepareNap {
            calmHighStaminaTimer += dt
            if calmHighStaminaTimer > 7.5 {
                napIntent = true
            }
        } else if isBeingDragged || isRaging || physics.grabbedCursor || stamina < 80 || distToMouse < 160 || mouseSpeed > 180 {
            calmHighStaminaTimer = 0
            napIntent = false
        }

        // ── Stamina: gain from grabbing cursor (10/sec) ──
        if physics.grabbedCursor {
            stamina = min(100, stamina + 10 * CGFloat(dt))
        }

        // ── Cursor contact / hover ──
        let hovering = distToMouse < slimeRadius + 6
        if hovering {
            cursorOnSlimeTimer += dt
            hoverPulseTimer += dt
        } else {
            cursorOnSlimeTimer = 0
            hoverPulseTimer = 0
        }

        if isExhausted {
            // Sleep mode: recover only in 1 second pulses (+2 each pulse)
            while hoverPulseTimer >= 1.0 {
                hoverPulseTimer -= 1.0
                stamina = min(100, stamina + 2)
            }
        } else if hovering {
            // Normal mode: gentle regen when cursor touches slime
            stamina = min(100, stamina + 2 * CGFloat(dt))
        }

        // ── Exhausted: stop physics ──
        if isExhausted {
            physics.velocity = .zero
            if !physics.onSurface {
                // Let gravity still work if falling
            } else {
                emotion = .exhausted
                prevOnSurface = physics.onSurface
                prevVelocityY = physics.velocity.y

                // Still do spring physics for visual
                setSquash(1.04)
                updateVisualStamina(dt: dt)
                updateSpring(dt: dt)
                return
            }
        }

        if isBeingDragged {
            napIntent = false
            emotion = isRaging ? .excited : .happy
            setSquash(0.92)
            updateVisualStamina(dt: dt)
            updateSpring(dt: dt)
            return
        }

        prevOnSurface = physics.onSurface
        prevVelocityY = physics.velocity.y
        if sadTimer > 0 { sadTimer -= dt }

        // ── Emotion ──
        if physics.grabbedCursor {
            emotion = .grabbing
        } else if isRaging {
            emotion = .excited
        } else if wantsNap && physics.isNappingAtCorner {
            emotion = .sleepy
        } else if wantsNap && physics.isNapping {
            emotion = .idle
        } else if emotionTimer > 0 {
            emotionTimer -= dt
            emotion = .landed
        } else if sadTimer > 0 {
            emotion = .sad
        } else if !physics.onSurface && physics.velocity.y > 50 {
            emotion = .jumping
        } else if !physics.onSurface && physics.velocity.y < -80 {
            emotion = .falling
        } else if physics.huntPhase == .pounce {
            emotion = .excited
        } else if physics.surface == .wallLeft || physics.surface == .wallRight || physics.surface == .ceiling {
            emotion = .climbing
        } else if distToMouse < 80 && mouseSpeed > 60 {
            emotion = .excited
        } else if distToMouse < slimeRadius + 10 {
            emotion = .happy
        } else if stamina < 18 {
            emotion = .sleepy
        } else if stamina < 30 {
            emotion = .sad
        } else {
            emotion = .idle
        }

        // Stretch on jump
        if !physics.onSurface && abs(physics.velocity.y) > 120 && squashX > 0.9 {
            setSquash(0.8)
        }

        updateVisualStamina(dt: dt)
        updateSpring(dt: dt)
    }

    private func updateSpring(dt: Double) {
        let error = squashX - 1.0
        squashVelocity += (-springK * error - springDamp * squashVelocity) * CGFloat(dt)
        squashX += squashVelocity * CGFloat(dt)
        squashX = max(0.68, min(1.44, squashX))
        squashY = 1.0 / squashX
        squashY = max(0.68, min(1.44, squashY))
    }

    func setSquash(_ x: CGFloat) {
        squashX = x
        squashY = 1.0 / x
    }

    private func updateVisualStamina(dt: Double) {
        let alpha = 1 - exp(-CGFloat(dt) * 7.5)
        visualStamina += (stamina - visualStamina) * alpha
    }

    private func clamp(_ v: CGFloat, _ lo: CGFloat, _ hi: CGFloat) -> CGFloat {
        max(lo, min(hi, v))
    }
}
