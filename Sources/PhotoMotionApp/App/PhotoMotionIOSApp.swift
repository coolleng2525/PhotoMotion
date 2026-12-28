#if os(iOS)
import BackgroundTasks
import SwiftUI

/// The live model, published by the first foreground scene and used by
/// background-refresh wakes (which may launch the app without a scene).
enum SharedModel {
    static var instance: SlideshowModel?
}

@main
struct PhotoMotionIOSApp: App {
    @UIApplicationDelegateAdaptor(AppDelegate.self) private var appDelegate
    @StateObject private var model = SlideshowModel()

    var body: some Scene {
        WindowGroup {
            ContentViewIOS()
                .environmentObject(model)
        }
    }
}

/// Best-effort background gallery refresh. iOS decides if/when the task
/// actually runs (typically a short wake every so often, definitely not a
/// precise 30-minute timer like macOS) — it triggers the same rotated
/// keyword/page fetch as the foreground loop, then reschedules itself.
final class AppDelegate: NSObject, UIApplicationDelegate {
    static let refreshTaskID = "com.photomotion.galleryrefresh"

    func application(
        _ application: UIApplication,
        didFinishLaunchingWithOptions launchOptions: [UIApplication.LaunchOptionsKey: Any]? = nil
    ) -> Bool {
        BGTaskScheduler.shared.register(forTaskWithIdentifier: Self.refreshTaskID, using: nil) { task in
            Self.handle(task: task)
        }
        Self.schedule()
        return true
    }

    static func schedule() {
        let request = BGAppRefreshTaskRequest(identifier: refreshTaskID)
        request.earliestBeginDate = Date(timeIntervalSinceNow: 30 * 60)
        try? BGTaskScheduler.shared.submit(request)
    }

    static func handle(task: BGTask) {
        schedule()
        let work = MainActor.assumeIsolated {
            Task { @MainActor in
                // Cold wake without a scene: a fresh model restores the last
                // theme from defaults/cache, refreshes (downloading into
                // the shared cache), and is discarded afterwards.
                let model = SharedModel.instance ?? SlideshowModel()
                await model.refreshGalleryNow()
            }
        }
        task.expirationHandler = { work.cancel() }
        Task {
            _ = await work.result
            task.setTaskCompleted(success: true)
        }
    }
}
#endif
