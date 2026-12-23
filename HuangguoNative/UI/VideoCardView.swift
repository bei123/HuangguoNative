import SwiftUI

struct VideoPosterCard: View {
	let item: VideoCard
	/// 显式固定宽；不传且 `flexible == false` 时用 size-class 横滑宽（compact 120 / regular 140）
	var width: CGFloat? = nil
	/// 网格：占满列宽
	var flexible: Bool = false
	@Environment(\.hgPosterStripWidth) private var stripWidth

	private var resolvedWidth: CGFloat? {
		if flexible { return nil }
		return width ?? stripWidth
	}

	var body: some View {
		let w = resolvedWidth
		return VStack(alignment: .leading, spacing: 0) {
			coverWithOverlays(cornerRadius: 10)
				.frame(maxWidth: .infinity)
				.aspectRatio(3.0 / 4.0, contentMode: .fit)
				.frame(width: w, height: w.map { $0 * 4.0 / 3.0 })
			Text(item.title)
				.font(.subheadline.weight(.medium))
				.foregroundStyle(HGTheme.textPrimary)
				.lineLimit(2)
				.multilineTextAlignment(.leading)
				.frame(width: w, height: titleBlockHeight, alignment: .topLeading)
				.frame(maxWidth: w == nil ? .infinity : nil, alignment: .topLeading)
				.padding(.top, 8)
			// 固定一行副标题占位，避免「有的有集数、有的没有」把横滑卡片挤乱
			Text(epSubtitle.isEmpty ? " " : epSubtitle)
				.font(.caption)
				.foregroundStyle(HGTheme.textSecondary)
				.lineLimit(1)
				.frame(width: w, height: subBlockHeight, alignment: .leading)
				.frame(maxWidth: w == nil ? .infinity : nil, alignment: .leading)
				.opacity(epSubtitle.isEmpty ? 0 : 1)
				.padding(.top, 3)
		}
		.frame(width: w, alignment: .topLeading)
	}

	/// 对齐 Android：`N集全` / `更新至N集`
	private var epSubtitle: String {
		guard item.episodeCount > 0 else { return "" }
		return item.isFinished ? "\(item.episodeCount)集全" : "更新至\(item.episodeCount)集"
	}

	private var titleBlockHeight: CGFloat {
		UIFont.preferredFont(forTextStyle: .subheadline).lineHeight * 2
	}

	private var subBlockHeight: CGFloat {
		UIFont.preferredFont(forTextStyle: .caption1).lineHeight
	}

	@ViewBuilder
	private func coverWithOverlays(cornerRadius: CGFloat) -> some View {
		HGCoverImage(url: item.cover, cornerRadius: cornerRadius, contentMode: .fill, previewWidth: resolvedWidth ?? 140)
			.overlay(alignment: .topLeading) {
				if !item.badge.isEmpty {
					Text(item.badge)
						.font(.caption2.weight(.semibold))
						.foregroundStyle(.white)
						.padding(.horizontal, 6)
						.padding(.vertical, 2)
						.background(Color(red: 196 / 255, green: 74 / 255, blue: 58 / 255).opacity(0.92), in: RoundedRectangle(cornerRadius: 4, style: .continuous))
						.padding(6)
				}
			}
			// 评分左下；安卓 card-score 在右下，这里按此前约定放左下
			.overlay(alignment: .bottomLeading) {
				if item.score > 0 {
					Text(String(format: "%.1f", item.score))
						.font(.caption.weight(.bold))
						.foregroundStyle(Color(red: 232 / 255, green: 194 / 255, blue: 122 / 255))
						.padding(.horizontal, 6)
						.padding(.vertical, 2)
						.background(Color.black.opacity(0.7), in: RoundedRectangle(cornerRadius: 4, style: .continuous))
						.padding(6)
				}
			}
	}
}

struct VideoRowCard: View {
	let item: VideoCard

	private var epSubtitle: String {
		guard item.episodeCount > 0 else { return "" }
		return item.isFinished ? "\(item.episodeCount)集全" : "更新至\(item.episodeCount)集"
	}

	var body: some View {
		HStack(spacing: 12) {
			HGCoverImage(url: item.cover, cornerRadius: 8, contentMode: .fill, previewWidth: 84)
				.frame(width: 84, height: 112)
				.overlay(alignment: .bottomLeading) {
					if item.score > 0 {
						Text(String(format: "%.1f", item.score))
							.font(.caption2.weight(.bold))
							.foregroundStyle(Color(red: 232 / 255, green: 194 / 255, blue: 122 / 255))
							.padding(.horizontal, 5)
							.padding(.vertical, 2)
							.background(Color.black.opacity(0.7), in: RoundedRectangle(cornerRadius: 4, style: .continuous))
							.padding(5)
					}
				}
			VStack(alignment: .leading, spacing: 6) {
				Text(item.title)
					.font(.body.weight(.semibold))
					.foregroundStyle(HGTheme.textPrimary)
					.lineLimit(2)
				if !epSubtitle.isEmpty {
					Text(epSubtitle)
						.font(.caption)
						.foregroundStyle(HGTheme.textSecondary)
				}
				if !item.desc.isEmpty {
					Text(item.desc)
						.font(.caption)
						.foregroundStyle(HGTheme.textMuted)
						.lineLimit(2)
				}
			}
			Spacer(minLength: 0)
		}
		.padding(.vertical, 6)
		.contentShape(Rectangle())
	}
}

struct SectionHeader: View {
	let title: String
	var actionTitle: String? = nil
	var action: (() -> Void)? = nil
	@Environment(\.hgPageInset) private var pageInset

	var body: some View {
		HStack {
			Text(title)
				.font(.title3.weight(.bold))
				.foregroundStyle(HGTheme.textPrimary)
			Spacer()
			if let actionTitle, let action {
				Button(actionTitle, action: action)
					.font(.subheadline.weight(.medium))
					.foregroundStyle(HGTheme.accent)
					.frame(minHeight: 44)
					.padding(.horizontal, 4)
					.contentShape(Rectangle())
					.accessibilityLabel(actionTitle)
			}
		}
		.padding(.horizontal, pageInset)
		.padding(.top, 18)
		.padding(.bottom, 10)
	}
}

struct StateBox: View {
	let text: String
	var actionTitle: String = "点击重试"
	var action: (() -> Void)?

	var body: some View {
		VStack(spacing: 12) {
			Text(text)
				.font(.body)
				.foregroundStyle(HGTheme.textSecondary)
				.multilineTextAlignment(.center)
			if let action {
				Button(actionTitle, action: action)
					.font(.subheadline.weight(.semibold))
					.foregroundStyle(HGTheme.accent)
					.frame(minHeight: 44)
			}
		}
		.frame(maxWidth: .infinity)
		.padding(32)
	}
}
