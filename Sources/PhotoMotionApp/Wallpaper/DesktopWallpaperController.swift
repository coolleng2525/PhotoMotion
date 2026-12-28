#if os(macOS)
import AppKit
import SwiftUI

/// Dynamic-wallpaper mode: one borderless, click-through window per screen
/// parked at the desktop window level — above the system wallpaper image,
/// below desktop icons — hosting the same slideshow. This is what makes the
/// wallpaper *move* (Ken Burns + cross-fade), unlike a static
/// `setDesktopImageURL` assignment.
@MainActor
final class DesktopWallpaperController: ObservableObject {
    @Published private(set) var isEnabled = false
    private var windows: [NSWindow] = []
    private var model: SlideshowModel?
    private var screenObserver: NSObjectProtocol?
    private var pendingRebuild: DispatchWorkItem?

    func setEnabled(_ enabled: Bool, model: SlideshowModel) {
        self.model = model
        isEnabled = enabled
        if enabled {
            rebuild()
            if screenObserver == nil {
                screenObserver = NotificationCenter.default.addObserver(
                    forName: NSApplication.didChangeScreenParametersNotification,
                    object: nil, queue: .main
                ) { [weak self] _ in
                    Task { @MainActor [weak self] in self?.scheduleRebuildDebounced() }
                }
            }
        } else {
            tearDown()
            if let screenObserver {
                NotificationCenter.default.removeObserver(screenObserver)
                self.screenObserver = nil
            }
        }
    }

    func rebuild() {
        guard isEnabled || model != nil, let model else { return }
        tearDown()
        guard isEnabled else { return }
        for screen in NSScreen.screens {
            let window = NSWindow(
                contentRect: screen.frame,
                styleMask: .borderless,
                backing: .buffered,
                defer: false
            )
            // Just below desktop icons, safely above the static wallpaper
            // picture window ("墙纸", two levels under the raw desktop level)
            // and the Dock's desktop window: at the raw desktop level this
            // window can end up buried behind the static picture.
            window.level = NSWindow.Level(rawValue: Int(CGWindowLevelForKey(.desktopIconWindow)) - 1)
            // We own these windows through the `windows` array (ARC). With
            // the default releasedWhenClosed=true, close() sends an extra
            // release and our array's release then hits a deallocated
            // window (zombie-confirmed EXC_BAD_ACCESS in objc_release).
            window.isReleasedWhenClosed = false
            window.collectionBehavior = [.canJoinAllSpaces, .stationary, .ignoresCycle]
            window.backgroundColor = .black
            window.isOpaque = true
            window.hasShadow = false
            window.ignoresMouseEvents = true
            window.setFrame(screen.frame, display: true)
            let hosting = NSHostingView(rootView: SlideshowView(model: model, inWallpaper: true))
            hosting.frame = NSRect(origin: .zero, size: screen.frame.size)
            hosting.autoresizingMask = [.width, .height]
            window.contentView = hosting
            window.orderFrontRegardless()
            windows.append(window)
        }
    }

    /// Screen-parameter changes arrive during AppKit transitions (e.g.
    /// fullscreen Space switches). Rebuilding desktop windows synchronously
    /// inside that notification corrupts window lifetimes, so coalesce
    /// rebuilds to 0.75s after the last change.
    private func scheduleRebuildDebounced() {
        pendingRebuild?.cancel()
        let work = DispatchWorkItem { [weak self] in
            guard let self else { return }
            MainActor.assumeIsolated { self.rebuild() }
        }
        pendingRebuild = work
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.75, execute: work)
    }

    private func tearDown() {
        pendingRebuild?.cancel()
        pendingRebuild = nil
        let closing = windows
        windows = []
        for window in closing {
            window.orderOut(nil)
            window.contentView = nil
        }
        // Close on the next runloop tick, after the hosting views have
        // detached, never synchronously inside a notification/transition.
        DispatchQueue.main.async {
            for window in closing {
                window.close()
            }
        }
    }
}
#endif
