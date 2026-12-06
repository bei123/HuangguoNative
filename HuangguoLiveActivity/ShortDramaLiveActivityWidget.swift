import ActivityKit
import SwiftUI
import UIKit
import WidgetKit

@main
struct HuangguoLiveActivityBundle: WidgetBundle {
	var body: some Widget {
		ShortDramaLiveActivityWidget()
	}
}

struct ShortDramaLiveActivityWidget: Widget {
	var body: some WidgetConfiguration {
		ActivityConfiguration(for: ShortDramaLiveAttributes.self) { context in
			ShortDramaLiveLockScreenView(state: context.state)
				.widgetURL(openURL(videoId: context.attributes.videoId, ep: context.state.episode, binge: context.state.isBinge))
		} dynamicIsland: { context in
			DynamicIsland {
				DynamicIslandExpandedRegion(.leading) {
					HStack(spacing: 8) {
						LiveCoverThumb(data: context.state.coverJPEG, size: 44, radius: 8)
						VStack(alignment: .leading, spacing: 2) {
							Text(context.state.isBinge ? "连播中" : "播放中")
								.font(.caption2.weight(.semibold))
								.foregroundStyle(.secondary)
							Text(context.state.title)
								.font(.headline)
								.lineLimit(1)
						}
					}
					.padding(.leading, 2)
				}
				DynamicIslandExpandedRegion(.trailing) {
					Image(systemName: context.state.isPlaying ? "play.fill" : "pause.fill")
						.font(.title3)
						.foregroundStyle(Color(red: 0.910, green: 0.761, blue: 0.478))
						.padding(.trailing, 4)
				}
				DynamicIslandExpandedRegion(.bottom) {
					VStack(alignment: .leading, spacing: 8) {
						Text(context.state.episodeLabel)
							.font(.caption.weight(.medium))
							.foregroundStyle(.secondary)
						ProgressView(value: context.state.progress)
							.tint(Color(red: 0.910, green: 0.761, blue: 0.478))
					}
					.padding(.horizontal, 4)
				}
			} compactLeading: {
				LiveCoverThumb(data: context.state.coverJPEG, size: 24, radius: 6)
			} compactTrailing: {
				Text(compactEp(context.state))
					.font(.caption2.weight(.bold))
					.monospacedDigit()
					.foregroundStyle(.secondary)
			} minimal: {
				LiveCoverThumb(data: context.state.coverJPEG, size: 20, radius: 5)
			}
			.widgetURL(openURL(videoId: context.attributes.videoId, ep: context.state.episode, binge: context.state.isBinge))
		}
	}

	private func compactEp(_ state: ShortDramaLiveAttributes.ContentState) -> String {
		if state.episodeCount > 1 {
			return "\(state.episode)/\(state.episodeCount)"
		}
		return "\(state.episode)"
	}

	/// 连播回刷剧；详情回详情页
	private func openURL(videoId: String, ep: Int, binge: Bool) -> URL? {
		var c = URLComponents()
		c.scheme = "huangguo"
		c.host = binge ? "shorts" : "detail"
		c.queryItems = [
			URLQueryItem(name: "id", value: videoId),
			URLQueryItem(name: "ep", value: String(ep)),
		]
		return c.url
	}
}

private struct ShortDramaLiveLockScreenView: View {
	let state: ShortDramaLiveAttributes.ContentState

	var body: some View {
		HStack(spacing: 12) {
			LiveCoverThumb(data: state.coverJPEG, size: 52, radius: 10)

			VStack(alignment: .leading, spacing: 4) {
				HStack {
					Text(state.isBinge ? "连播中" : "播放中")
						.font(.caption2.weight(.semibold))
						.foregroundStyle(.secondary)
					Spacer(minLength: 0)
					Image(systemName: state.isPlaying ? "play.fill" : "pause.fill")
						.font(.caption.weight(.semibold))
						.foregroundStyle(Color(red: 0.910, green: 0.761, blue: 0.478))
				}
				Text(state.title)
					.font(.subheadline.weight(.semibold))
					.lineLimit(1)
				Text(state.episodeLabel)
					.font(.caption)
					.foregroundStyle(.secondary)
				ProgressView(value: state.progress)
					.tint(Color(red: 0.910, green: 0.761, blue: 0.478))
			}
		}
		.padding(14)
		.activityBackgroundTint(Color.black.opacity(0.72))
		.activitySystemActionForegroundColor(.white)
	}
}

/// Live Activity 封面：用主 App 解密后写入的 JPEG
private struct LiveCoverThumb: View {
	let data: Data?
	var size: CGFloat = 44
	var radius: CGFloat = 8

	var body: some View {
		ZStack {
			RoundedRectangle(cornerRadius: radius, style: .continuous)
				.fill(Color.black.opacity(0.35))
			if let data, let ui = UIImage(data: data) {
				Image(uiImage: ui)
					.resizable()
					.aspectRatio(contentMode: .fill)
			} else {
				Image(systemName: "play.square.stack.fill")
					.font(.system(size: max(10, size * 0.42)))
					.foregroundStyle(Color(red: 0.910, green: 0.761, blue: 0.478))
			}
		}
		.frame(width: size, height: size)
		.clipShape(RoundedRectangle(cornerRadius: radius, style: .continuous))
	}
}
