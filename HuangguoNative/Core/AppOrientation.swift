import UIKit
import AVFoundation

/// Duo / 可伸缩：日常放开方向（布局跟容器走）；全屏再按片源偏好横屏
enum AppOrientation {
	/// 默认允许除倒立外的方向，避免折叠机被锁死竖屏
	private(set) static var mask: UIInterfaceOrientationMask = .allButUpsideDown

	@MainActor
	static func unlockBrowsing() {
		mask = .allButUpsideDown
		request(.allButUpsideDown)
	}

	/// - Parameter preferLandscape: 横视频进全屏时主动转到横屏
	@MainActor
	static func enterPlayerFullscreen(preferLandscape: Bool) {
		mask = .allButUpsideDown
		request(preferLandscape ? .landscape : .allButUpsideDown)
	}

	@MainActor
	static func exitPlayerFullscreen() {
		// 退出全屏不强制竖屏，半折 / 内屏横持可保持当前姿势
		unlockBrowsing()
	}

	/// 根据当前 AVPlayer 画面比例判断是否横视频；未知时按横屏（详情全屏对齐安卓）
	/// 只用 `presentationSize`，避免弃用的 `naturalSize` / `preferredTransform`
	static func isLandscapeContent(_ player: AVPlayer?) -> Bool {
		guard let item = player?.currentItem else { return true }
		let presented = item.presentationSize
		guard presented.width > 1, presented.height > 1 else { return true }
		return presented.width >= presented.height
	}

	@MainActor
	private static func request(_ orientations: UIInterfaceOrientationMask) {
		let scenes = UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }
		let scene = scenes.first(where: { $0.activationState == .foregroundActive }) ?? scenes.first
		guard let scene else { return }

		scene.requestGeometryUpdate(.iOS(interfaceOrientations: orientations)) { _ in }
		for window in scene.windows {
			window.rootViewController?.setNeedsUpdateOfSupportedInterfaceOrientations()
		}
	}
}
