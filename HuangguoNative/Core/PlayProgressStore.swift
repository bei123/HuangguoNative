import Foundation

/// 详情页集内进度：云端 history 只记 ep，秒数落本地（对齐 Android `common/playback/progress.uts`）
enum PlayProgressStore {
	private static let prefix = "hg_play_pos_"
	private static let minSaveSec: Double = 5
	private static let nearEndRatio: Double = 0.92

	private static func key(videoId: String, ep: Int) -> String {
		"\(prefix)\(videoId)_\(ep)"
	}

	static func load(videoId: String, ep: Int) -> Double {
		guard !videoId.isEmpty, ep > 0 else { return 0 }
		let raw = UserDefaults.standard.double(forKey: key(videoId: videoId, ep: ep))
		if raw < minSaveSec { return 0 }
		return raw
	}

	static func save(videoId: String, ep: Int, sec: Double, duration: Double) {
		guard !videoId.isEmpty, ep > 0 else { return }
		guard sec >= minSaveSec else { return }
		// 快看完就清掉，下次从头播
		if duration > 0, sec >= duration * nearEndRatio {
			clear(videoId: videoId, ep: ep)
			return
		}
		UserDefaults.standard.set(floor(sec), forKey: key(videoId: videoId, ep: ep))
	}

	static func clear(videoId: String, ep: Int) {
		guard !videoId.isEmpty, ep > 0 else { return }
		UserDefaults.standard.removeObject(forKey: key(videoId: videoId, ep: ep))
	}
}
