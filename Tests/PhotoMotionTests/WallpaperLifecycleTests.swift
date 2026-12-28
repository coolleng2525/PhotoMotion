import AppKit
import Foundation
import Testing
@testable import PhotoMotionApp

/// Regression tests for the repeated EXC_BAD_ACCESS crashes in
/// `objc_release` during autorelease-pool drain. Zombie mode pinpointed
/// "release sent to deallocated NSWindow": desktop wallpaper windows torn
/// down with `close()` while releasedWhenClosed was still true sent an
/// extra release on top of the ARC array's release. These tests drive the
/// real controller through enable/disable cycles (the crashing path) —
/// a regression crashes the test process instead of passing silently.
@MainActor
struct WallpaperLifecycleTests {
    private func spinRunLoop(_ seconds: TimeInterval) {
        let end = Date().addingTimeInterval(seconds)
        while Date() < end {
            _ = RunLoop.main.run(mode: .default, before: Date().addingTimeInterval(0.05))
        }
    }

    @Test("enable/disable dynamic wallpaper twice tears down cleanly")
    func enableDisableCycles() {
        guard !NSScreen.screens.isEmpty else { return }
        let suiteName = "PhotoMotionTests-wallpaper-\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: suiteName)!
        defer { defaults.removePersistentDomain(forName: suiteName) }
        let model = SlideshowModel(defaults: defaults)
        model.useDemoPhotos()

        let controller = DesktopWallpaperController()
        for _ in 0..<2 {
            controller.setEnabled(true, model: model)
            #expect(controller.isEnabled)
            spinRunLoop(0.6)
            controller.setEnabled(false, model: model)
            #expect(!controller.isEnabled)
            spinRunLoop(1.0) // flush the deferred close tick
        }
    }

    @Test("rebuild while enabled replaces windows without crashing")
    func rebuildWhileEnabled() {
        guard !NSScreen.screens.isEmpty else { return }
        let suiteName = "PhotoMotionTests-rebuild-\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: suiteName)!
        defer { defaults.removePersistentDomain(forName: suiteName) }
        let model = SlideshowModel(defaults: defaults)
        model.useDemoPhotos()

        let controller = DesktopWallpaperController()
        controller.setEnabled(true, model: model)
        spinRunLoop(0.4)
        controller.rebuild()
        spinRunLoop(1.0)
        controller.setEnabled(false, model: model)
        spinRunLoop(1.0)
        #expect(!controller.isEnabled)
    }
}
