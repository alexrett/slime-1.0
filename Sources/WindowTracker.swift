import CoreGraphics
import Foundation
import AppKit
import QuartzCore

class WindowTracker {
    private var cachedPlatforms: [CGRect] = []
    private var lastUpdate: Double = 0
    private let updateInterval: Double = 0.5
    private var ownWindowID: CGWindowID = 0

    func setOwnWindowID(_ id: CGWindowID) {
        ownWindowID = id
    }

    /// Returns top-edge rects of visible windows as potential platforms (AppKit coords, origin bottom-left)
    func getPlatforms(forScreenHeight screenHeight: CGFloat) -> [CGRect] {
        let now = CACurrentMediaTime()
        if now - lastUpdate < updateInterval {
            return cachedPlatforms
        }
        lastUpdate = now

        guard let windowList = CGWindowListCopyWindowInfo(
            [.optionOnScreenOnly, .excludeDesktopElements],
            kCGNullWindowID
        ) as? [[String: Any]] else {
            return []
        }

        var platforms: [CGRect] = []

        for info in windowList {
            // Skip our own window
            if let wid = info[kCGWindowNumber as String] as? CGWindowID,
               wid == ownWindowID {
                continue
            }

            // Only include normal windows (layer 0)
            guard let layer = info[kCGWindowLayer as String] as? Int,
                  layer == 0 else { continue }

            // Skip minimized or very small windows
            guard let alpha = info[kCGWindowAlpha as String] as? Double,
                  alpha > 0.01 else { continue }

            guard let boundsDict = info[kCGWindowBounds as String] as? [String: CGFloat],
                  let x = boundsDict["X"],
                  let y = boundsDict["Y"],
                  let w = boundsDict["Width"],
                  let h = boundsDict["Height"],
                  w > 80, h > 30 else { continue }

            // CGWindowList uses screen coords with top-left origin
            // Convert to AppKit coords (bottom-left origin)
            let appKitY = screenHeight - y - h
            let rect = CGRect(x: x, y: appKitY, width: w, height: h)

            platforms.append(rect)
        }

        cachedPlatforms = platforms
        return platforms
    }
}
