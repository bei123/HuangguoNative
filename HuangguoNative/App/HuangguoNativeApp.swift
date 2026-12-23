import SwiftUI
import UIKit

@main
struct HuangguoNativeApp: App {
	@UIApplicationDelegateAdaptor(AppDelegate.self) private var appDelegate

	init() {
		AudioSession.activatePlayback()
		// Duo / 可伸缩：日常不锁死竖屏
		Task { @MainActor in AppOrientation.unlockBrowsing() }
		// 启动即测速选线，并同步当前线路的封面图床
		Task {
			await EndpointRouter.shared.ensureReady()
			await CoverCDN.refresh()
		}
		CoverDiskCache.scheduleCleanup()
	}

	var body: some Scene {
		WindowGroup {
			RootTabView()
				.onOpenURL { url in
					AppDeepLink.shared.handle(url: url)
				}
		}
	}
}

/// 全局方向：默认竖屏，全屏播放时由 AppOrientation 临时放开
final class AppDelegate: NSObject, UIApplicationDelegate {
	func application(
		_ application: UIApplication,
		supportedInterfaceOrientationsFor window: UIWindow?
	) -> UIInterfaceOrientationMask {
		AppOrientation.mask
	}
}
