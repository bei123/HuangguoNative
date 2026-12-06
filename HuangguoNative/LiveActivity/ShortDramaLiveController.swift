import Foundation
import ActivityKit
import OSLog
import UIKit

/// 刷剧连播 / 详情播放 Live Activity 控制器（仅主 App）
@MainActor
final class ShortDramaLiveController {
	static let shared = ShortDramaLiveController()

	private static let log = Logger(subsystem: "com.huangguo.native", category: "LiveActivity")

	private var activity: Activity<ShortDramaLiveAttributes>?
	private var lastProgressPush = Date.distantPast
	private let progressMinInterval: TimeInterval = 2.5
	/// 封面必须极小：ContentState 经 base64 后很容易超限导致 request 静默失败
	private let coverThumbSide: CGFloat = 48
	private let coverMaxBytes = 2_400

	private init() {}

	var isActive: Bool { activity != nil }

	/// 开始或切换到某剧播放会话（详情 / 连播共用）
	func start(
		videoId: String,
		title: String,
		episode: Int,
		episodeCount: Int,
		coverURL: String = "",
		progress: Double = 0,
		isPlaying: Bool = true,
		isBinge: Bool = false
	) {
		let auth = ActivityAuthorizationInfo()
		guard auth.areActivitiesEnabled else {
			Self.log.warning("Live Activities disabled in system settings")
			return
		}

		// 先同步用缓存封面立刻拉起，避免等网络导致「没有显示」
		let cachedCover = Self.syncCoverJPEG(url: coverURL, side: coverThumbSide, maxBytes: coverMaxBytes)
		applyStart(
			videoId: videoId,
			title: title,
			episode: episode,
			episodeCount: episodeCount,
			coverJPEG: cachedCover,
			progress: progress,
			isPlaying: isPlaying,
			isBinge: isBinge
		)

		// 后台补一张更清晰的小图（仍严格限体积）
		guard !coverURL.isEmpty else { return }
		Task {
			guard let cover = await Self.makeCoverJPEG(url: coverURL, side: coverThumbSide, maxBytes: coverMaxBytes) else { return }
			guard let activity = self.activity, activity.attributes.videoId == videoId else { return }
			var state = activity.content.state
			state.coverJPEG = cover
			await push(state, force: true)
		}
	}

	func startBinge(
		videoId: String,
		title: String,
		episode: Int,
		episodeCount: Int,
		coverURL: String = "",
		progress: Double = 0,
		isPlaying: Bool = true
	) {
		start(
			videoId: videoId,
			title: title,
			episode: episode,
			episodeCount: episodeCount,
			coverURL: coverURL,
			progress: progress,
			isPlaying: isPlaying,
			isBinge: true
		)
	}

	/// 切集 / 改标题（同剧保留已有封面）
	func updateEpisode(
		title: String,
		episode: Int,
		episodeCount: Int,
		coverURL: String? = nil,
		progress: Double = 0,
		isPlaying: Bool = true,
		isBinge: Bool? = nil
	) {
		guard let activity else { return }
		let binge = isBinge ?? activity.content.state.isBinge
		var cover = activity.content.state.coverJPEG
		if let coverURL, !coverURL.isEmpty {
			cover = Self.syncCoverJPEG(url: coverURL, side: coverThumbSide, maxBytes: coverMaxBytes) ?? cover
		}
		let state = ShortDramaLiveAttributes.ContentState(
			title: title,
			episode: max(1, episode),
			episodeCount: max(1, episodeCount),
			progress: clamp(progress),
			isPlaying: isPlaying,
			isBinge: binge,
			coverJPEG: cover
		)
		Task { await push(state, force: true) }

		if let coverURL, !coverURL.isEmpty {
			let vid = activity.attributes.videoId
			Task {
				guard let better = await Self.makeCoverJPEG(url: coverURL, side: coverThumbSide, maxBytes: coverMaxBytes) else { return }
				guard let activity = self.activity, activity.attributes.videoId == vid else { return }
				var next = activity.content.state
				next.coverJPEG = better
				await push(next, force: true)
			}
		}
	}

	/// 播放进度（节流）；不改封面
	func updatePlayback(progress: Double, isPlaying: Bool) {
		guard let activity else { return }
		let now = Date()
		if now.timeIntervalSince(lastProgressPush) < progressMinInterval, isPlaying {
			return
		}
		lastProgressPush = now
		var state = activity.content.state
		state.progress = clamp(progress)
		state.isPlaying = isPlaying
		Task { await push(state, force: false) }
	}

	func end() {
		endSync()
	}

	/// 仅结束详情页会话，避免误杀刷剧连播的 Live Activity
	func endDetailSession() {
		guard let activity, activity.content.state.isBinge == false else { return }
		endSync()
	}

	private func applyStart(
		videoId: String,
		title: String,
		episode: Int,
		episodeCount: Int,
		coverJPEG: Data?,
		progress: Double,
		isPlaying: Bool,
		isBinge: Bool
	) {
		func makeState(cover: Data?) -> ShortDramaLiveAttributes.ContentState {
			ShortDramaLiveAttributes.ContentState(
				title: title,
				episode: max(1, episode),
				episodeCount: max(1, episodeCount),
				progress: clamp(progress),
				isPlaying: isPlaying,
				isBinge: isBinge,
				coverJPEG: cover
			)
		}

		if let activity, activity.attributes.videoId == videoId {
			Task { await push(makeState(cover: coverJPEG), force: true) }
			return
		}
		endSync()
		let attributes = ShortDramaLiveAttributes(videoId: videoId)

		do {
			activity = try Activity.request(
				attributes: attributes,
				content: .init(state: makeState(cover: coverJPEG), staleDate: nil),
				pushType: nil
			)
			Self.log.info("Live Activity started videoId=\(videoId, privacy: .public) binge=\(isBinge)")
		} catch {
			Self.log.error("Live Activity request failed with cover: \(error.localizedDescription, privacy: .public)")
			// 封面过大时去掉封面再试一次
			do {
				activity = try Activity.request(
					attributes: attributes,
					content: .init(state: makeState(cover: nil), staleDate: nil),
					pushType: nil
				)
				Self.log.info("Live Activity started without cover")
			} catch {
				Self.log.error("Live Activity request failed: \(error.localizedDescription, privacy: .public)")
				activity = nil
			}
		}
	}

	private func endSync() {
		guard let activity else { return }
		self.activity = nil
		lastProgressPush = .distantPast
		let final = activity.content.state
		Task {
			let done = ShortDramaLiveAttributes.ContentState(
				title: final.title,
				episode: final.episode,
				episodeCount: final.episodeCount,
				progress: final.progress,
				isPlaying: false,
				isBinge: final.isBinge,
				coverJPEG: final.coverJPEG
			)
			await activity.end(
				ActivityContent(state: done, staleDate: nil),
				dismissalPolicy: .immediate
			)
		}
	}

	private func push(_ state: ShortDramaLiveAttributes.ContentState, force: Bool) async {
		guard let activity else { return }
		if force { lastProgressPush = Date() }
		await activity.update(ActivityContent(state: state, staleDate: nil))
	}

	private func clamp(_ p: Double) -> Double {
		min(1, max(0, p))
	}

	/// 同步：仅内存/磁盘缓存，不联网
	private static func syncCoverJPEG(url: String, side: CGFloat, maxBytes: Int) -> Data? {
		guard !url.isEmpty else { return nil }
		guard let image = ImageCache.shared.peek(url: url) else { return nil }
		return cappedJPEG(image, side: side, maxBytes: maxBytes)
	}

	private static func makeCoverJPEG(url: String, side: CGFloat, maxBytes: Int) async -> Data? {
		guard !url.isEmpty else { return nil }
		let image = await ImageCache.shared.loadDecrypted(url: url)
		guard let image else { return nil }
		return await Task.detached(priority: .utility) {
			Self.cappedJPEG(image, side: side, maxBytes: maxBytes)
		}.value
	}

	nonisolated private static func cappedJPEG(_ image: UIImage, side: CGFloat, maxBytes: Int) -> Data? {
		let pixel = side * 2
		let size = image.size
		guard size.width > 1, size.height > 1 else {
			return image.jpegData(compressionQuality: 0.55)
		}
		let scale = min(pixel / size.width, pixel / size.height, 1)
		var target = CGSize(width: max(1, floor(size.width * scale)), height: max(1, floor(size.height * scale)))
		let format = UIGraphicsImageRendererFormat.default()
		format.scale = 1
		format.opaque = true

		for quality in [0.55, 0.4, 0.28, 0.18] as [CGFloat] {
			let renderer = UIGraphicsImageRenderer(size: target, format: format)
			let thumb = renderer.image { _ in
				image.draw(in: CGRect(origin: .zero, size: target))
			}
			if let data = thumb.jpegData(compressionQuality: quality), data.count <= maxBytes {
				return data
			}
			// 仍太大就再缩小一边
			target = CGSize(width: max(1, floor(target.width * 0.75)), height: max(1, floor(target.height * 0.75)))
		}
		let renderer = UIGraphicsImageRenderer(size: CGSize(width: 36, height: 36), format: format)
		let tiny = renderer.image { _ in
			image.draw(in: CGRect(x: 0, y: 0, width: 36, height: 36))
		}
		return tiny.jpegData(compressionQuality: 0.2)
	}
}
