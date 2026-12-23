import Foundation

/// 详情页集内进度：云端 history 只记 ep，秒数落本地（对齐 Android `common/playback/progress.uts`）
/// 旧键没有账号信息，无法安全归属。只读写当前账号或游客的新键。
enum PlayProgressStore {
	private static let prefix = "hg_play_v2_"
	private static let minSaveSec: Double = 5
	private static let nearEndRatio: Double = 0.92

	static func owner() -> String {
		if !SessionStore.shared.isLoggedIn { return "guest" }
		let id = SessionStore.shared.user.id
		return id > 0 ? "u\(id)" : ""
	}

	private static func key(videoId: String, ep: Int) -> String? {
		let who = owner()
		guard !who.isEmpty else { return nil }
		return "\(prefix)\(who)_\(videoId)_\(ep)"
	}

	static func load(videoId: String, ep: Int) -> Double {
		guard !videoId.isEmpty, ep > 0, let k = key(videoId: videoId, ep: ep) else { return 0 }
		let raw = UserDefaults.standard.double(forKey: k)
		if raw < minSaveSec { return 0 }
		return raw
	}

	static func save(videoId: String, ep: Int, sec: Double, duration: Double) {
		guard !videoId.isEmpty, ep > 0, let k = key(videoId: videoId, ep: ep) else { return }
		guard sec >= minSaveSec else { return }
		// 快看完就清掉，下次从头播
		if duration > 0, sec >= duration * nearEndRatio {
			clear(videoId: videoId, ep: ep)
			return
		}
		UserDefaults.standard.set(floor(sec), forKey: k)
	}

	static func clear(videoId: String, ep: Int) {
		guard !videoId.isEmpty, ep > 0, let k = key(videoId: videoId, ep: ep) else { return }
		UserDefaults.standard.removeObject(forKey: k)
	}
}
