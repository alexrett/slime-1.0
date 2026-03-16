import CoreGraphics
import Foundation

enum Surface { case none, floor, ceiling, wallLeft, wallRight }
enum RouteStrategy: CaseIterable { case direct, leftWall, rightWall, ceilingDrop }

class SlimePhysics {
    var position: CGPoint
    var velocity: CGPoint = .zero
    var surface: Surface = .none
    var onSurface: Bool { surface != .none }

    // Rotation angle for rendering (radians, 0 = normal upright)
    var rotation: CGFloat = 0
    var targetRotation: CGFloat = 0

    let gravity: CGFloat = -1650
    let maxFallSpeed: CGFloat = -980
    let crawlSpeed: CGFloat = 62
    let slimeR: CGFloat = 28

    // Grab cursor
    var grabbedCursor: Bool = false
    var grabTimer: Double = 0

    // Tracking
    var fellFromPlatform: Bool = false
    var wasOnSurface: Bool = false
    var landingSpeed: CGFloat = 0
    private(set) var isNapping: Bool = false
    private(set) var isNappingAtCorner: Bool = false

    // Strategy: the slime plans a route to the cursor
    // It only jumps when it has climbed ABOVE the cursor
    var huntPhase: HuntPhase = .crawlToward
    private(set) var activeStrategy: RouteStrategy = .direct
    private var preferredWall: Surface = .wallLeft
    private var strategyCooldown: Double = 0
    private var strategyPenalty: [RouteStrategy: CGFloat] = [
        .direct: 0, .leftWall: 0, .rightWall: 0, .ceilingDrop: 0
    ]
    private var lastPounceStrategy: RouteStrategy?
    private var pounceFlightTime: Double = 0
    private var speedMultiplier: CGFloat = 1.0
    private var jumpMultiplier: CGFloat = 1.0
    private var isRagingNow: Bool = false

    enum HuntPhase {
        case crawlToward    // crawl along surfaces toward the cursor's X
        case climbUp        // climb a wall to get above cursor
        case pounce         // jump off wall/ceiling toward cursor
        case falling        // in the air after pounce
    }

    init(screenBounds: CGRect) {
        position = CGPoint(x: screenBounds.midX, y: screenBounds.minY + slimeR + 8)
    }

    func update(
        dt: Double,
        screenBounds: CGRect,
        platforms: [CGRect],
        mousePos: CGPoint,
        isExhausted: Bool = false,
        isRaging: Bool = false,
        wantsNap: Bool = false
    ) {
        let dtF = CGFloat(dt)
        let _ = platforms
        wasOnSurface = onSurface
        fellFromPlatform = false
        isRagingNow = isRaging
        speedMultiplier = isRaging ? 1.34 : 1.0
        jumpMultiplier = isRaging ? 1.18 : 1.0
        strategyCooldown = max(0, strategyCooldown - dt)
        decayStrategyPenalty(dt: dt)
        if isRaging {
            strategyCooldown = max(0, strategyCooldown - dt * 1.7)
        }

        // Smooth rotation
        let rotSpeed: CGFloat = 9.0
        rotation += (targetRotation - rotation) * min(1.0, rotSpeed * dtF)

        if isExhausted {
            grabbedCursor = false
            grabTimer = 0
            isNapping = false
            isNappingAtCorner = false

            if onSurface, surface != .floor {
                surface = .none
            }

            // Sleep mode in air: no hunting, no side-attachments; only fall to floor.
            if !onSurface {
                targetRotation = 0
                huntPhase = .falling
                velocity.x *= pow(0.72, dtF * 60)
                velocity.y += gravity * dtF
                velocity.y = max(velocity.y, maxFallSpeed)

                var newPos = CGPoint(
                    x: position.x + velocity.x * dtF,
                    y: position.y + velocity.y * dtF
                )
                newPos.x = clamp(newPos.x, screenBounds.minX + slimeR, screenBounds.maxX - slimeR)

                if newPos.y - slimeR <= screenBounds.minY {
                    newPos.y = screenBounds.minY + slimeR
                    velocity = .zero
                    surface = .floor
                    huntPhase = .crawlToward
                }

                position = newPos
            }
            return
        }

        if wantsNap && !isRaging {
            if handleNap(dt: dtF, screenBounds: screenBounds) {
                return
            }
        } else {
            isNapping = false
            isNappingAtCorner = false
        }

        // ── Grabbed cursor ──
        if grabbedCursor {
            isNapping = false
            isNappingAtCorner = false
            grabTimer -= dt
            targetRotation = 0

            // First phase: cling to cursor, no gravity
            if grabTimer > 1.7 {
                position.x = mousePos.x
                position.y = mousePos.y - slimeR * 0.45
                velocity = .zero
            } else {
                // Then slowly slide down
                velocity.y += gravity * dtF * 0.12
                velocity.y = max(velocity.y, -180)
                position.x = mousePos.x
                position.y += velocity.y * dtF
            }

            let floor = screenBounds.minY + slimeR
            if position.y <= floor {
                position.y = floor
                velocity = .zero
                grabbedCursor = false
                surface = .floor
                landingSpeed = 200
                huntPhase = .crawlToward
            }
            if grabTimer <= 0 {
                grabbedCursor = false
                velocity.y = -70
                huntPhase = .falling
            }
            return
        }

        // ── On a surface: crawl with strategy ──
        if onSurface {
            isNapping = false
            isNappingAtCorner = false
            let dx = mousePos.x - position.x
            let dy = mousePos.y - position.y

            // Decide hunt phase
            updateHuntPhase(dx: dx, dy: dy, mousePos: mousePos, screenBounds: screenBounds)

            switch surface {
            case .floor:
                targetRotation = 0
                handleFloor(dt: dtF, dx: dx, dy: dy, screenBounds: screenBounds)

            case .wallLeft:
                targetRotation = -.pi / 2  // bottom faces left wall
                handleWallLeft(dt: dtF, dx: dx, dy: dy, screenBounds: screenBounds)

            case .wallRight:
                targetRotation = .pi / 2   // bottom faces right wall
                handleWallRight(dt: dtF, dx: dx, dy: dy, screenBounds: screenBounds)

            case .ceiling:
                targetRotation = .pi       // upside down
                handleCeiling(dt: dtF, dx: dx, dy: dy, screenBounds: screenBounds)

            case .none:
                break
            }

            position.x = clamp(position.x, screenBounds.minX + slimeR, screenBounds.maxX - slimeR)
            position.y = clamp(position.y, screenBounds.minY + slimeR, screenBounds.maxY - slimeR)
            return
        }

        // ── In air ──
        isNapping = false
        isNappingAtCorner = false
        targetRotation = 0
        huntPhase = .falling
        if lastPounceStrategy != nil {
            pounceFlightTime += dt
        }
        velocity.y += gravity * dtF
        velocity.y = max(velocity.y, maxFallSpeed)
        velocity.x *= pow(0.9925, dtF * 60)

        // Slight air control
        let dx = mousePos.x - position.x
        let airControlLimit: CGFloat = isRagingNow ? 105 : 75
        velocity.x += clamp(dx * 0.16 * speedMultiplier, -airControlLimit, airControlLimit) * dtF

        var newPos = CGPoint(
            x: position.x + velocity.x * dtF,
            y: position.y + velocity.y * dtF
        )

        // ── Grab cursor mid-air ──
        let dist = hypot(newPos.x - mousePos.x, newPos.y - mousePos.y)
        if dist < slimeR + 14 {
            grabbedCursor = true
            grabTimer = 3.2
            position = CGPoint(x: mousePos.x, y: mousePos.y - slimeR * 0.35)
            velocity = CGPoint(x: 0, y: -40)
            registerPounceResult(success: true, hardLanding: false)
            return
        }

        // ── Collide with screen edges → attach ──
        var impactSpeed: CGFloat = 0
        var attached = false
        if newPos.y - slimeR <= screenBounds.minY {
            landingSpeed = abs(velocity.y)
            impactSpeed = landingSpeed
            newPos.y = screenBounds.minY + slimeR
            velocity = .zero
            surface = .floor
            huntPhase = .crawlToward
            attached = true
        } else if newPos.y + slimeR >= screenBounds.maxY {
            impactSpeed = abs(velocity.y)
            newPos.y = screenBounds.maxY - slimeR
            velocity = .zero
            surface = .ceiling
            attached = true
        } else if newPos.x - slimeR <= screenBounds.minX {
            impactSpeed = abs(velocity.x)
            newPos.x = screenBounds.minX + slimeR
            velocity = .zero
            surface = .wallLeft
            attached = true
        } else if newPos.x + slimeR >= screenBounds.maxX {
            impactSpeed = abs(velocity.x)
            newPos.x = screenBounds.maxX - slimeR
            velocity = .zero
            surface = .wallRight
            attached = true
        }

        if attached, lastPounceStrategy != nil {
            let hardLanding = impactSpeed > 300 || pounceFlightTime > 1.5
            registerPounceResult(success: false, hardLanding: hardLanding)
        }

        position = newPos
    }

    // ── Hunt strategy ──
    private func updateHuntPhase(dx: CGFloat, dy: CGFloat, mousePos: CGPoint, screenBounds: CGRect) {
        if strategyCooldown <= 0, surface == .floor || surface == .ceiling {
            activeStrategy = chooseStrategy(dx: dx, dy: dy, mousePos: mousePos, screenBounds: screenBounds)
            strategyCooldown = isRagingNow ? 0.08 : 0.14
        }

        switch surface {
        case .floor:
            if activeStrategy == .direct && dy < 90 {
                huntPhase = .crawlToward
            } else {
                huntPhase = .climbUp
            }

        case .wallLeft, .wallRight:
            let heightAbove = -dy
            let neededHeight = abs(dx) * 0.42 + (activeStrategy == .ceilingDrop ? 125 : 78)
            if heightAbove > neededHeight {
                huntPhase = .pounce
            } else {
                huntPhase = .climbUp
            }

        case .ceiling:
            if activeStrategy == .ceilingDrop {
                if dy < -65 && abs(dx) < 130 {
                    huntPhase = .pounce
                } else {
                    huntPhase = .crawlToward
                }
            } else if dy < -80 && abs(dx) < 100 {
                huntPhase = .pounce
            } else {
                huntPhase = .crawlToward
            }

        case .none:
            huntPhase = .falling
        }
    }

    private func chooseStrategy(dx: CGFloat, dy: CGFloat, mousePos: CGPoint, screenBounds: CGRect) -> RouteStrategy {
        let width = max(screenBounds.width, 1)
        let height = max(screenBounds.height, 1)
        let leftDistNorm = (position.x - screenBounds.minX) / width
        let rightDistNorm = (screenBounds.maxX - position.x) / width
        let toCeilingNorm = (screenBounds.maxY - position.y) / height
        let mouseIsHigh = dy > 90
        let mouseHighAbsolute = mousePos.y > screenBounds.minY + height * 0.58
        let mouseNearCenter = abs(mousePos.x - screenBounds.midX) < width * 0.2
        let centerDropOpportunity = mouseNearCenter && mousePos.y > screenBounds.minY + height * 0.42

        var score: [RouteStrategy: CGFloat] = [:]
        let penaltyWeight: CGFloat = isRagingNow ? 0.55 : 1.0
        score[.direct] = penalty(for: .direct) * penaltyWeight + abs(dx) / width + (mouseIsHigh ? 2.3 : 0.15)
        score[.leftWall] = penalty(for: .leftWall) * penaltyWeight + leftDistNorm * 1.2 + (mouseIsHigh ? 0.2 : 1.0)
        score[.rightWall] = penalty(for: .rightWall) * penaltyWeight + rightDistNorm * 1.2 + (mouseIsHigh ? 0.2 : 1.0)
        score[.ceilingDrop] = penalty(for: .ceilingDrop) * penaltyWeight + toCeilingNorm * 1.3 + (mouseIsHigh ? 0.4 : 1.6)

        if mouseHighAbsolute || centerDropOpportunity {
            score[.ceilingDrop, default: 0] -= mouseHighAbsolute ? 0.95 : 0.65
            score[.direct, default: 0] += 0.65
            score[.leftWall, default: 0] += 0.22
            score[.rightWall, default: 0] += 0.22
        }

        if isRagingNow {
            score[.direct, default: 0] -= 0.25
            score[.ceilingDrop, default: 0] -= 0.1
        }

        let best = score.min { $0.value < $1.value }?.key ?? .direct

        switch best {
        case .leftWall:
            preferredWall = .wallLeft
        case .rightWall:
            preferredWall = .wallRight
        case .ceilingDrop:
            let leftScore = leftDistNorm + penalty(for: .leftWall) * 0.35
            let rightScore = rightDistNorm + penalty(for: .rightWall) * 0.35
            preferredWall = leftScore <= rightScore ? .wallLeft : .wallRight
        case .direct:
            break
        }

        return best
    }

    // ── Surface handlers ──

    private func handleFloor(dt: CGFloat, dx: CGFloat, dy: CGFloat, screenBounds: CGRect) {
        let speed = crawlSpeed * speedMultiplier
        if huntPhase == .climbUp {
            let dir: CGFloat = preferredWall == .wallLeft ? -1 : 1
            position.x += dir * speed * dt
        } else {
            if abs(dx) > 5 {
                position.x += (dx > 0 ? 1 : -1) * speed * dt
            }
        }
        position.y = screenBounds.minY + slimeR

        if position.x - slimeR <= screenBounds.minX {
            position.x = screenBounds.minX + slimeR
            surface = .wallLeft
        } else if position.x + slimeR >= screenBounds.maxX {
            position.x = screenBounds.maxX - slimeR
            surface = .wallRight
        }
    }

    private func handleWallLeft(dt: CGFloat, dx: CGFloat, dy: CGFloat, screenBounds: CGRect) {
        let speed = crawlSpeed * speedMultiplier
        position.x = screenBounds.minX + slimeR

        if huntPhase == .pounce {
            doPounce(dx: dx, dy: dy)
            return
        }

        let climbDir: CGFloat
        if huntPhase == .climbUp {
            climbDir = 1
        } else {
            climbDir = dy > 5 ? 1 : (dy < -5 ? -1 : 0)
        }
        position.y += climbDir * speed * dt

        if position.y - slimeR <= screenBounds.minY {
            position.y = screenBounds.minY + slimeR
            surface = .floor
        } else if position.y + slimeR >= screenBounds.maxY {
            position.y = screenBounds.maxY - slimeR
            surface = .ceiling
        }
    }

    private func handleWallRight(dt: CGFloat, dx: CGFloat, dy: CGFloat, screenBounds: CGRect) {
        let speed = crawlSpeed * speedMultiplier
        position.x = screenBounds.maxX - slimeR

        if huntPhase == .pounce {
            doPounce(dx: dx, dy: dy)
            return
        }

        let climbDir: CGFloat
        if huntPhase == .climbUp {
            climbDir = 1
        } else {
            climbDir = dy > 5 ? 1 : (dy < -5 ? -1 : 0)
        }
        position.y += climbDir * speed * dt

        if position.y - slimeR <= screenBounds.minY {
            position.y = screenBounds.minY + slimeR
            surface = .floor
        } else if position.y + slimeR >= screenBounds.maxY {
            position.y = screenBounds.maxY - slimeR
            surface = .ceiling
        }
    }

    private func handleCeiling(dt: CGFloat, dx: CGFloat, dy: CGFloat, screenBounds: CGRect) {
        let speed = crawlSpeed * speedMultiplier
        position.y = screenBounds.maxY - slimeR

        if huntPhase == .pounce {
            doPounce(dx: dx, dy: dy)
            return
        }

        if activeStrategy == .ceilingDrop, abs(dx) < 20 {
            // hold position, wait for a better drop alignment
        } else if activeStrategy == .ceilingDrop {
            let ceilingDir: CGFloat = dx > 0 ? 1 : -1
            position.x += ceilingDir * speed * 0.85 * dt
        } else if abs(dx) > 5 {
            position.x += (dx > 0 ? 1 : -1) * speed * dt
        }

        if position.x - slimeR <= screenBounds.minX {
            position.x = screenBounds.minX + slimeR
            surface = .wallLeft
        } else if position.x + slimeR >= screenBounds.maxX {
            position.x = screenBounds.maxX - slimeR
            surface = .wallRight
        }
    }

    private func handleNap(dt: CGFloat, screenBounds: CGRect) -> Bool {
        isNapping = true
        grabbedCursor = false
        grabTimer = 0
        targetRotation = 0

        let floorY = screenBounds.minY + slimeR
        let leftX = screenBounds.minX + slimeR
        let rightX = screenBounds.maxX - slimeR
        let napSpeed: CGFloat = crawlSpeed * 0.72

        if !onSurface {
            isNappingAtCorner = false
            huntPhase = .falling
            velocity.x *= pow(0.84, dt * 60)
            velocity.y += gravity * dt
            velocity.y = max(velocity.y, maxFallSpeed)

            var newPos = CGPoint(
                x: position.x + velocity.x * dt,
                y: position.y + velocity.y * dt
            )
            newPos.x = clamp(newPos.x, leftX, rightX)
            if newPos.y - slimeR <= screenBounds.minY {
                newPos.y = floorY
                velocity = .zero
                surface = .floor
            }
            position = newPos
            return true
        }

        switch surface {
        case .floor:
            let targetX: CGFloat = position.x < screenBounds.midX ? leftX : rightX
            let dx = targetX - position.x
            if abs(dx) > 1.5 {
                position.x += (dx > 0 ? 1 : -1) * napSpeed * dt
                isNappingAtCorner = false
            } else {
                position.x = targetX
                isNappingAtCorner = true
            }
            position.y = floorY
            velocity = .zero
            huntPhase = .crawlToward
            return true

        case .wallLeft:
            isNappingAtCorner = false
            position.x = leftX
            position.y -= napSpeed * dt
            if position.y <= floorY {
                position.y = floorY
                surface = .floor
            }
            velocity = .zero
            return true

        case .wallRight:
            isNappingAtCorner = false
            position.x = rightX
            position.y -= napSpeed * dt
            if position.y <= floorY {
                position.y = floorY
                surface = .floor
            }
            velocity = .zero
            return true

        case .ceiling:
            isNappingAtCorner = false
            let towardRight = position.x >= screenBounds.midX
            position.x += (towardRight ? 1 : -1) * napSpeed * dt
            if position.x <= leftX {
                position.x = leftX
                surface = .wallLeft
            } else if position.x >= rightX {
                position.x = rightX
                surface = .wallRight
            }
            velocity = .zero
            return true

        case .none:
            return false
        }
    }

    // ── Pounce: ballistic jump toward cursor ──
    private func doPounce(dx: CGFloat, dy: CGFloat) {
        surface = .none
        huntPhase = .falling
        lastPounceStrategy = activeStrategy
        pounceFlightTime = 0

        let fallDist = max(abs(dy), 20)
        let fallTime = max(0.25, sqrt(2.0 * fallDist / abs(gravity)))

        let xCap: CGFloat = isRagingNow ? 820 : 700
        velocity.x = clamp((dx / fallTime) * jumpMultiplier, -xCap, xCap)

        if activeStrategy == .ceilingDrop {
            velocity.y = -130 * jumpMultiplier
            velocity.x *= 0.85
        } else if dy < 0 {
            velocity.y = 90 * jumpMultiplier
        } else {
            let yCap: CGFloat = isRagingNow ? 920 : 820
            velocity.y = min(sqrt(abs(dy) * abs(gravity) * 0.72) * jumpMultiplier, yCap)
        }
    }

    private func registerPounceResult(success: Bool, hardLanding: Bool) {
        guard let strategy = lastPounceStrategy else { return }

        if success {
            strategyPenalty[strategy, default: 0] = max(0, strategyPenalty[strategy, default: 0] * 0.45 - 0.15)
        } else {
            let addPenalty: CGFloat = hardLanding ? 1.9 : 1.2
            strategyPenalty[strategy, default: 0] = min(6.5, strategyPenalty[strategy, default: 0] + addPenalty)
            for candidate in RouteStrategy.allCases where candidate != strategy {
                strategyPenalty[candidate, default: 0] = max(0, strategyPenalty[candidate, default: 0] - 0.08)
            }
        }

        lastPounceStrategy = nil
        pounceFlightTime = 0
        strategyCooldown = 0
    }

    private func decayStrategyPenalty(dt: Double) {
        let decay = pow(0.86, CGFloat(dt))
        for strategy in RouteStrategy.allCases {
            strategyPenalty[strategy, default: 0] *= decay
        }
    }

    private func penalty(for strategy: RouteStrategy) -> CGFloat {
        strategyPenalty[strategy, default: 0]
    }

    private func clamp(_ v: CGFloat, _ lo: CGFloat, _ hi: CGFloat) -> CGFloat {
        max(lo, min(hi, v))
    }
}
