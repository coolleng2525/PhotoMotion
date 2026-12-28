#if os(macOS)
import AppKit
import Foundation

/// "系统壁纸" mode: assign the current photo as the real desktop picture via
/// `NSWorkspace.setDesktopImageURL`. Static between changes; the timer still
/// advances the photo, so the desktop picture rotates every interval.
enum SystemWallpaper {
    @discardableResult
    static func setCurrentPhoto(of item: PhotoItem) -> Bool {
        let url: URL?
        if let file = item.url {
            url = file
        } else if let seed = item.demoSeed {
            url = DemoPhotos.writeTempPNG(seed: seed)
        } else {
            return false
        }
        guard let url else { return false }
        let options: [NSWorkspace.DesktopImageOptionKey: Any] = [
            .imageScaling: NSNumber(value: NSImageScaling.scaleProportionallyUpOrDown.rawValue),
            .allowClipping: true,
        ]
        var ok = false
        for screen in NSScreen.screens {
            do {
                try NSWorkspace.shared.setDesktopImageURL(url, for: screen, options: options)
                ok = true
            } catch {
                // Per-screen failure shouldn't stop the other screens.
            }
        }
        return ok
    }
}
#endif
