import UIKit
import AVFoundation

/// 默认竖屏；播放器全屏时按片源比例放开/强制横屏（对齐安卓 detail setPageStyle landscape）
enum AppOrientation {
	private(set) static var mask: UIInterfaceOrientationMask = .portrait

	@MainActor
	static func lockPortrait() {
		mask = .portrait
		request(.portrait)
	}

	/// - Parameter preferLandscape: 横视频进全屏时主动转到横屏
	@MainActor
	static func enterPlayerFullscreen(preferLandscape: Bool) {
		mask = .allButUpsideDown
		request(preferLandscape ? .landscape : .allButUpsideDown)
	}

	@MainActor
	static func exitPlayerFullscreen() {
		mask = .portrait
		request(.portrait)
	}

	/// 根据当前 AVPlayer 画面比例判断是否横视频；未知时按横屏（详情全屏对齐安卓）
	static func isLandscapeContent(_ player: AVPlayer?) -> Bool {
		guard let item = player?.currentItem else { return true }
		let presented = item.presentationSize
		if presented.width > 1, presented.height > 1 {
			return presented.width >= presented.height
		}
		for track in item.tracks {
			guard let assetTrack = track.assetTrack else { continue }
			let raw = assetTrack.naturalSize
			guard raw.width > 1, raw.height > 1 else { continue }
			let rect = CGRect(origin: .zero, size: raw).applying(assetTrack.preferredTransform)
			return abs(rect.width) >= abs(rect.height)
		}
		return true
	}

	@MainActor
	private static func request(_ orientations: UIInterfaceOrientationMask) {
		let scenes = UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }
		let scene = scenes.first(where: { $0.activationState == .foregroundActive }) ?? scenes.first
		guard let scene else { return }

		if #available(iOS 16.0, *) {
			scene.requestGeometryUpdate(.iOS(interfaceOrientations: orientations)) { _ in }
		}
		for window in scene.windows {
			window.rootViewController?.setNeedsUpdateOfSupportedInterfaceOrientations()
		}
	}
}
