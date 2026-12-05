import SwiftUI
import UIKit

@main
struct HuangguoNativeApp: App {
	@UIApplicationDelegateAdaptor(AppDelegate.self) private var appDelegate

	init() {
		AudioSession.activatePlayback()
		// Duo / 可伸缩：日常不锁死竖屏
		Task { @MainActor in AppOrientation.unlockBrowsing() }
		// 启动即并行测速备用域名，后续 Edge 请求走最快线路
		Task { await EndpointRouter.shared.ensureReady() }
	}

	var body: some Scene {
		WindowGroup {
			RootTabView()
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
