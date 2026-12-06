import Foundation
import ActivityKit

/// 刷剧 / 连播 Live Activity（主 App 与 Widget Extension 共用）
struct ShortDramaLiveAttributes: ActivityAttributes {
	/// 固定：本场连播所属剧
	var videoId: String

	struct ContentState: Codable, Hashable, Sendable {
		var title: String
		var episode: Int
		var episodeCount: Int
		var progress: Double
		var isPlaying: Bool
		var isBinge: Bool
		/// 解密后的封面缩略图 JPEG（主 App 写入；Widget 直接展示）
		var coverJPEG: Data?

		var episodeLabel: String {
			if episodeCount > 1 {
				return "第 \(episode)/\(episodeCount) 集"
			}
			return "第 \(episode) 集"
		}
	}
}
