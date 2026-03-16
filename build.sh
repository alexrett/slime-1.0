#!/bin/bash
set -euo pipefail

# Load signing config from .env.local (not committed to repo)
[ -f .env.local ] && source .env.local

# ── Config ────────────────────────────────────────────────
APP_NAME="NyanSlime"
BUNDLE_ID="com.malikov.nyanslime"
DISPLAY_NAME="Nyan Slime"
MIN_OS="13.0"
LSUIELEMENT="true"
EXTRA_BUNDLES=""
# ── Signing identity (loaded from .env.local, required for sign/notarize) ─
IDENTITY="${IDENTITY:-}"
NOTARY_PROFILE="${NOTARY_PROFILE:-notarytool}"
# ───────────────────────────────────────────────────────────

APP="${APP_NAME}.app"
DMG="${APP_NAME}.dmg"
BINARY=".build/apple/Products/Release/${APP_NAME}"

step() { echo ""; echo "── $1"; }

SELF="$(cd "$(dirname "$0")" && pwd)/$(basename "$0")"

case "${1:-release}" in

build)
    step "Building universal binary"
    swift build -c release --arch arm64 --arch x86_64
    ;;

app)
    bash "${SELF}" build
    step "Creating ${APP}"
    rm -rf "${APP}"
    mkdir -p "${APP}/Contents/MacOS" "${APP}/Contents/Resources"
    cp "${BINARY}" "${APP}/Contents/MacOS/"
    [ -f AppIcon.icns ] && cp AppIcon.icns "${APP}/Contents/Resources/"

    for bundle in ${EXTRA_BUNDLES}; do
        src=".build/apple/Products/Release/${bundle}"
        [ -d "${src}" ] && cp -R "${src}" "${APP}/Contents/Resources/"
    done

    cat > "${APP}/Contents/Info.plist" << PLIST
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
    <key>CFBundleExecutable</key><string>${APP_NAME}</string>
    <key>CFBundleIdentifier</key><string>${BUNDLE_ID}</string>
    <key>CFBundleName</key><string>${DISPLAY_NAME}</string>
    <key>CFBundlePackageType</key><string>APPL</string>
    <key>CFBundleShortVersionString</key><string>0.1.0</string>
    <key>CFBundleIconFile</key><string>AppIcon</string>
    <key>LSUIElement</key><${LSUIELEMENT}/>
    <key>LSMinimumSystemVersion</key><string>${MIN_OS}</string>
    <key>NSHighResolutionCapable</key><true/>
    <key>NSHumanReadableCopyright</key><string>© 2026 Aleksei Malikov. MIT License.</string>
</dict>
</plist>
PLIST

    cat > "${APP}/Contents/Resources/Credits.html" << 'CREDITS'
<!DOCTYPE html>
<html>
<head>
<style>
body { font-family: -apple-system, sans-serif; font-size: 11px; color: #999; text-align: center; }
a { color: #4a9eff; text-decoration: none; }
a:hover { text-decoration: underline; }
</style>
</head>
<body>
<p>Made by <a href="https://malikov.tech">Aleksei Malikov</a></p>
<p>
<a href="https://github.com/alexrett/nyanslime">GitHub</a>
</p>
</body>
</html>
CREDITS

    echo "✓ ${APP} created"
    ;;

sign)
    [ -z "${IDENTITY}" ] && echo "Error: Set IDENTITY in .env.local" && exit 1
    bash "${SELF}" app
    step "Signing ${APP}"
    find "${APP}/Contents/Resources" -name "*.bundle" -exec \
        codesign --force --options runtime --timestamp --sign "${IDENTITY}" {} \;
    codesign --force --options runtime --timestamp \
        --sign "${IDENTITY}" "${APP}"
    codesign --verify --verbose=2 "${APP}"
    echo "✓ Signed"
    ;;

notarize)
    bash "${SELF}" sign
    step "Notarizing"
    ditto -c -k --keepParent "${APP}" "/tmp/${APP_NAME}.zip"
    xcrun notarytool submit "/tmp/${APP_NAME}.zip" \
        --keychain-profile "${NOTARY_PROFILE}" --wait
    xcrun stapler staple "${APP}"
    rm "/tmp/${APP_NAME}.zip"
    echo "✓ Notarized & stapled"
    ;;

dmg)
    bash "${SELF}" notarize
    step "Creating ${DMG}"
    rm -f "${DMG}"
    STAGING="$(mktemp -d)"
    cp -R "${APP}" "${STAGING}/"
    ln -s /Applications "${STAGING}/Applications"
    hdiutil create -volname "${DISPLAY_NAME}" -srcfolder "${STAGING}" -ov -format UDZO "${DMG}"
    rm -rf "${STAGING}"
    echo "✓ ${DMG} ready"
    ;;

release)
    bash "${SELF}" dmg
    step "Done"
    echo "Upload ${DMG} to GitHub Releases"
    echo "  gh release create vX.Y.Z ${DMG} --title '${DISPLAY_NAME} vX.Y.Z'"
    ;;

icon)
    step "Generating AppIcon.icns"
    ICONSET="$(mktemp -d)/AppIcon.iconset"
    mkdir -p "${ICONSET}"

    # Generate slime icon using Swift script
    swift - "${ICONSET}" << 'ICONSCRIPT'
import AppKit
import CoreGraphics

let iconsetPath = CommandLine.arguments[1]

func renderSlimeIcon(size: Int) -> NSImage {
    let s = CGFloat(size)
    let img = NSImage(size: NSSize(width: s, height: s))
    img.lockFocus()
    guard let ctx = NSGraphicsContext.current?.cgContext else {
        img.unlockFocus()
        return img
    }

    // Background: rounded rect with gradient
    let bgPath = CGPath(roundedRect: CGRect(x: s*0.06, y: s*0.06, width: s*0.88, height: s*0.88),
                        cornerWidth: s*0.22, cornerHeight: s*0.22, transform: nil)
    ctx.addPath(bgPath)
    ctx.clip()

    if let grad = CGGradient(colorsSpace: CGColorSpaceCreateDeviceRGB(),
                             colors: [CGColor(red: 0.18, green: 0.20, blue: 0.32, alpha: 1),
                                      CGColor(red: 0.12, green: 0.14, blue: 0.24, alpha: 1)] as CFArray,
                             locations: [0, 1]) {
        ctx.drawLinearGradient(grad, start: CGPoint(x: 0, y: s), end: CGPoint(x: 0, y: 0), options: [])
    }
    ctx.resetClip()

    // Slime body
    let cx = s * 0.5
    let cy = s * 0.38
    let w = s * 0.36
    let h = s * 0.30

    // Shadow
    ctx.setFillColor(CGColor(red: 0, green: 0, blue: 0, alpha: 0.2))
    ctx.fillEllipse(in: CGRect(x: cx - w*0.85, y: cy - h*0.9, width: w*1.7, height: h*0.35))

    // Body blob
    let body = CGMutablePath()
    let bottom = cy - h * 0.5
    let top = cy + h * 0.85
    body.move(to: CGPoint(x: cx - w, y: bottom + 2))
    body.addCurve(to: CGPoint(x: cx + w, y: bottom + 2),
                  control1: CGPoint(x: cx - w * 0.3, y: bottom - h * 0.15),
                  control2: CGPoint(x: cx + w * 0.3, y: bottom - h * 0.15))
    body.addCurve(to: CGPoint(x: cx - w, y: bottom + 2),
                  control1: CGPoint(x: cx + w * 1.15, y: top),
                  control2: CGPoint(x: cx - w * 1.15, y: top))
    body.closeSubpath()

    // Fill with gradient
    ctx.saveGState()
    ctx.addPath(body)
    ctx.clip()
    if let slimeGrad = CGGradient(colorsSpace: CGColorSpaceCreateDeviceRGB(),
                                   colors: [CGColor(red: 0.42, green: 0.80, blue: 0.98, alpha: 1),
                                            CGColor(red: 0.30, green: 0.62, blue: 0.90, alpha: 1)] as CFArray,
                                   locations: [0, 1]) {
        ctx.drawLinearGradient(slimeGrad, start: CGPoint(x: 0, y: top), end: CGPoint(x: 0, y: bottom), options: [])
    }
    ctx.restoreGState()

    // Stroke
    ctx.setStrokeColor(CGColor(red: 0.20, green: 0.22, blue: 0.36, alpha: 0.9))
    ctx.setLineWidth(s * 0.02)
    ctx.addPath(body)
    ctx.strokePath()

    // Highlight
    ctx.setFillColor(CGColor(red: 1, green: 1, blue: 1, alpha: 0.75))
    ctx.fillEllipse(in: CGRect(x: cx - w*0.55, y: cy + h*0.25, width: w*0.45, height: h*0.3))
    ctx.setFillColor(CGColor(red: 1, green: 1, blue: 1, alpha: 0.45))
    ctx.fillEllipse(in: CGRect(x: cx - w*0.3, y: cy + h*0.1, width: w*0.2, height: h*0.15))

    // Eyes
    let eyeR = s * 0.032
    let eyeY = cy + h * 0.12
    let eyeGap = w * 0.35
    ctx.setFillColor(CGColor(red: 0.10, green: 0.10, blue: 0.16, alpha: 1))
    ctx.fillEllipse(in: CGRect(x: cx - eyeGap - eyeR, y: eyeY - eyeR, width: eyeR*2, height: eyeR*2))
    ctx.fillEllipse(in: CGRect(x: cx + eyeGap - eyeR, y: eyeY - eyeR, width: eyeR*2, height: eyeR*2))

    // Smile
    ctx.setStrokeColor(CGColor(red: 0.10, green: 0.10, blue: 0.16, alpha: 1))
    ctx.setLineWidth(s * 0.018)
    ctx.setLineCap(.round)
    let smileW = w * 0.28
    let smileY = cy - h * 0.05
    ctx.move(to: CGPoint(x: cx - smileW, y: smileY))
    ctx.addCurve(to: CGPoint(x: cx + smileW, y: smileY),
                 control1: CGPoint(x: cx - smileW*0.3, y: smileY - h*0.2),
                 control2: CGPoint(x: cx + smileW*0.3, y: smileY - h*0.2))
    ctx.strokePath()

    img.unlockFocus()
    return img
}

let sizes = [16, 32, 64, 128, 256, 512, 1024]
for size in sizes {
    let img = renderSlimeIcon(size: size)
    guard let tiff = img.tiffRepresentation,
          let rep = NSBitmapImageRep(data: tiff),
          let png = rep.representation(using: .png, properties: [:]) else { continue }
    let name = size <= 512 ? "icon_\(size)x\(size).png" : "icon_512x512@2x.png"
    try! png.write(to: URL(fileURLWithPath: "\(iconsetPath)/\(name)"))
    // @2x variants
    if size <= 512, let s2 = sizes.first(where: { $0 == size * 2 }) {
        // handled by the larger size iteration
    }
    if size == 32 {
        let img16at2x = renderSlimeIcon(size: 32)
        guard let t = img16at2x.tiffRepresentation, let r = NSBitmapImageRep(data: t),
              let p = r.representation(using: .png, properties: [:]) else { continue }
        try! p.write(to: URL(fileURLWithPath: "\(iconsetPath)/icon_16x16@2x.png"))
    }
    if size == 64 {
        let img32at2x = renderSlimeIcon(size: 64)
        guard let t = img32at2x.tiffRepresentation, let r = NSBitmapImageRep(data: t),
              let p = r.representation(using: .png, properties: [:]) else { continue }
        try! p.write(to: URL(fileURLWithPath: "\(iconsetPath)/icon_32x32@2x.png"))
    }
    if size == 256 {
        let img128at2x = renderSlimeIcon(size: 256)
        guard let t = img128at2x.tiffRepresentation, let r = NSBitmapImageRep(data: t),
              let p = r.representation(using: .png, properties: [:]) else { continue }
        try! p.write(to: URL(fileURLWithPath: "\(iconsetPath)/icon_128x128@2x.png"))
    }
    if size == 512 {
        let img256at2x = renderSlimeIcon(size: 512)
        guard let t = img256at2x.tiffRepresentation, let r = NSBitmapImageRep(data: t),
              let p = r.representation(using: .png, properties: [:]) else { continue }
        try! p.write(to: URL(fileURLWithPath: "\(iconsetPath)/icon_256x256@2x.png"))
    }
}
ICONSCRIPT

    iconutil -c icns "${ICONSET}" -o AppIcon.icns
    rm -rf "$(dirname "${ICONSET}")"
    echo "✓ AppIcon.icns generated"
    ;;

*)
    echo "Usage: $0 {build|app|sign|notarize|dmg|release|icon|clean}"
    exit 1
    ;;
esac
