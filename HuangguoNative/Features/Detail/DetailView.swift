import SwiftUI
import AVKit
import UIKit

struct DetailView: View {
	let videoId: String
	/// 历史续看集数；0 表示首个可播集
	var preferEp: Int = 0

	@State private var detail: VideoDetail?
	@State private var loading = true
	@State private var errorText = ""
	@State private var currentEp = 1
	@State private var playURL: URL?
	@State private var hevcURL: URL?
	@State private var useHEVC = false
	@State private var expiresAt = 0
	@State private var playTip = "准备播放…"
	@State private var playLoading = false
	@State private var player: AVPlayer?
	@State private var descExpanded = false
	@State private var liked = false
	@State private var collected = false
	@State private var myScore = 0
	@State private var showRate = false
	@State private var pendingScore = 5
	/// 0 简介 / 1 选集 / 2 评论（对齐安卓，默认选集）
	@State private var bodyTab = 1
	@State private var comments: [CommentItem] = []
	@State private var commentText = ""
	@State private var commentsPage = 1
	@State private var commentsPages = 1
	@State private var commentsTotal = 0
	@State private var commentsLoading = false
	@State private var commentsLoadingMore = false
	@State private var related: [VideoCard] = []
	@State private var toast = ""
	@State private var acting = false
	@State private var needLogin = false
	@State private var toastTask: Task<Void, Never>?
	@State private var speedBoosting = false
	@State private var holdSpeed: Float = 2.0
	/// 用引用类型同步标记全屏，避免 @State 更新晚于 onDisappear 误杀播放器
	@State private var fullscreenGate = FullscreenGate()
	@State private var loadedVideoId: String?
	/// 换集 / 重入时丢弃过期的 play() 结果，避免旧任务把状态改乱
	@State private var playGeneration = 0
	/// 进度观察与节流保存（对齐 Android 约 4s）
	@State private var progressObserver: Any?
	@State private var endObserver: NSObjectProtocol?
	@State private var progressSaveGate = ProgressSaveGate()
	@Environment(\.scenePhase) private var scenePhase
	@Environment(\.horizontalSizeClass) private var horizontalSizeClass
	@Environment(\.hgPageInset) private var pageInset
	@State private var episodeGridWidth: CGFloat = 0

	var body: some View {
		GeometryReader { geo in
			detailLayout(in: geo)
		}
		.background(HGTheme.bg.ignoresSafeArea())
		.hgSizeClassLayout()
		.safeAreaPadding(.bottom, 8)
		.overlay(alignment: .bottom) {
			if !toast.isEmpty {
				Text(toast)
					.font(.subheadline.weight(.medium))
					.foregroundStyle(HGTheme.textPrimary)
					.padding(.horizontal, pageInset)
					.padding(.vertical, 12)
					.background(HGTheme.surface.opacity(0.96), in: Capsule())
					.padding(.bottom, 12)
					.transition(.move(edge: .bottom).combined(with: .opacity))
					.accessibilityLabel(toast)
			}
		}
		.animation(.snappy, value: toast)
		.animation(.snappy, value: bodyTab)
		.navigationTitle("详情")
		.navigationBarTitleDisplayMode(.inline)
		.toolbarBackground(.ultraThinMaterial, for: .navigationBar)
		.alert("需要登录", isPresented: $needLogin) {
			Button("知道了", role: .cancel) {}
		} message: {
			Text("点赞、收藏和评分需要先登录。请到「我的」页登录后再试。")
		}
		.task(id: videoId) { await load(force: false) }
		.onChange(of: scenePhase) { _, phase in
			if phase != .active {
				persistProgress(force: true)
			}
		}
		.onDisappear {
			// 系统全屏会拆掉内联播放器并触发 onDisappear：只暂停，绝不销毁，否则退出全屏进度归零
			guard !fullscreenGate.isFullscreen else { return }
			persistProgress(force: true)
			player?.pause()
			toastTask?.cancel()
			speedBoosting = false
			// 延迟结束：全屏切入时 isFullscreen 可能尚未置位，避免刚拉起的 Live Activity 被立刻杀掉
			Task { @MainActor in
				try? await Task.sleep(nanoseconds: 450_000_000)
				guard !fullscreenGate.isFullscreen else { return }
				ShortDramaLiveController.shared.endDetailSession()
			}
		}
	}

	/// HIG Split views / Arrangement：内屏用系统 ArrangementView（自动避折缝）；外屏保持上下叠放。
	@ViewBuilder
	private func detailLayout(in geo: GeometryProxy) -> some View {
		let wide = HGLayout.detailUsesSplit(
			horizontal: horizontalSizeClass,
			width: geo.size.width,
			height: geo.size.height
		)
		#if !HG_NO_LIQUID_GLASS
		if #available(iOS 27.1, *), wide {
			ArrangementView {
				playerChrome
					.frame(maxWidth: .infinity, maxHeight: .infinity)
			} secondary: {
				detailBodyColumn
					.frame(maxWidth: .infinity, maxHeight: .infinity)
			}
			.arrangementViewStyle(.split)
		} else {
			detailLayoutFallback(wide: wide, geo: geo)
		}
		#else
		detailLayoutFallback(wide: wide, geo: geo)
		#endif
	}

	/// CI / 旧 SDK：不用 ArrangementView，宽屏左右、窄屏上下
	@ViewBuilder
	private func detailLayoutFallback(wide: Bool, geo: GeometryProxy) -> some View {
		if wide {
			let fold = HGLayout.activeDivisionWidth(in: geo)
			let usable = max(geo.size.width - fold, 1)
			let playerW = min(usable * 0.52, 640)
			let playerH = HGLayout.detailPlayerHeight(width: playerW, containerHeight: geo.size.height, split: true)
			HStack(spacing: fold > 0 ? fold : 0) {
				playerChrome
					.frame(width: playerW, height: min(playerH, geo.size.height))
				detailBodyColumn
					.frame(maxWidth: .infinity, maxHeight: .infinity)
			}
		} else {
			let playerH = HGLayout.detailPlayerHeight(width: geo.size.width, containerHeight: geo.size.height, split: false)
			VStack(spacing: 0) {
				playerChrome
					.frame(width: geo.size.width, height: playerH)
				detailBodyColumn
			}
		}
	}

	@ViewBuilder
	private var detailBodyColumn: some View {
		VStack(spacing: 0) {
			if let detail {
				headerStrip(detail)
				bodyPanel(detail)
			} else if loading {
				ScrollView { SkeletonDetailInfo() }
			} else if !errorText.isEmpty {
				StateBox(text: errorText) { Task { await load(force: true) } }
			} else {
				Spacer(minLength: 0)
			}
		}
	}

	// MARK: - Player（全屏交给系统控件；自定义只做集数提示与长按倍速）

	private var playerChrome: some View {
		GeometryReader { geo in
			let edge = HGLayout.asymmetricInsets(
				base: 12,
				safeLeading: geo.safeAreaInsets.leading,
				safeTrailing: geo.safeAreaInsets.trailing
			)
			let topPad = 8 + HGLayout.occlusionTopInset(in: geo)
			ZStack {
				Color.black
				if let player {
					HGPlayerContainer(
						player: player,
						holdSpeed: holdSpeed,
						onHoldSpeedChanged: { boosting in
							speedBoosting = boosting
						},
						onFullscreenChanged: { fullscreen in
							fullscreenGate.isFullscreen = fullscreen
						}
					)
				} else if let detail {
					HGCoverImage(url: detail.cover, cornerRadius: 0, contentMode: .fill)
						.overlay {
							LinearGradient(
								colors: [.clear, .black.opacity(0.55)],
								startPoint: .center,
								endPoint: .bottom
							)
						}
						.overlay {
							VStack(spacing: 10) {
								if playLoading {
									ProgressView().tint(HGTheme.accent)
								} else {
									Image(systemName: "play.circle.fill")
										.font(.largeTitle)
										.imageScale(.large)
										.symbolRenderingMode(.hierarchical)
										.foregroundStyle(.white)
								}
								Text(playTip)
									.font(.caption.weight(.medium))
									.foregroundStyle(.white.opacity(0.9))
									.padding(.horizontal, 12)
									.padding(.vertical, 6)
									.background(.black.opacity(0.4), in: Capsule())
							}
						}
				} else {
					ProgressView().tint(HGTheme.accent)
				}

				VStack {
					HStack(spacing: 8) {
						Spacer(minLength: 0)
						Text("第 \(currentEp) 集")
							.font(.caption.weight(.semibold))
							.foregroundStyle(.white)
							.padding(.horizontal, 10)
							.padding(.vertical, 6)
							.background(.black.opacity(0.45), in: Capsule())

						if player != nil {
							Menu {
								ForEach([1.5, 2.0, 2.5, 3.0], id: \.self) { speed in
									Button {
										holdSpeed = Float(speed)
										flashToast("长按倍速：\(String(format: "%.1f", speed))x")
									} label: {
										Label("\(String(format: "%.1f", speed))x", systemImage: "gauge.with.dots.needle.67percent")
									}
								}
							} label: {
								Image(systemName: "gauge.with.dots.needle.67percent")
									.font(.body.weight(.semibold))
									.foregroundStyle(.white)
									.frame(width: 44, height: 44)
									.background(.black.opacity(0.45), in: Circle())
							}
							.accessibilityLabel("设置长按倍速")
						}
					}
					.padding(.leading, edge.leading)
					.padding(.trailing, edge.trailing)
					.padding(.top, topPad)

					Spacer(minLength: 0)
						.allowsHitTesting(false)

					if speedBoosting {
						Text("\(String(format: "%.1f", holdSpeed))x 倍速播放中 · 松手恢复")
							.font(.subheadline.weight(.bold))
							.foregroundStyle(.black)
							.padding(.horizontal, 14)
							.padding(.vertical, 8)
							.background(HGTheme.accent, in: Capsule())
							.padding(.bottom, 12 + geo.safeAreaInsets.bottom)
							.transition(.scale.combined(with: .opacity))
							.allowsHitTesting(false)
					}
				}
				.animation(.snappy, value: speedBoosting)
			}
		}
		.frame(maxWidth: .infinity, maxHeight: .infinity)
		.background(Color.black)
		.clipped()
	}

	// MARK: - Header / Tabs（对齐安卓 header-strip + body-tabs）

	private var commentTabLabel: String {
		commentsTotal > 0 ? "评论 \(commentsTotal)" : "评论"
	}

	private func headerStrip(_ d: VideoDetail) -> some View {
		VStack(alignment: .leading, spacing: 0) {
			Text(d.title)
				.font(.headline.weight(.bold))
				.foregroundStyle(HGTheme.textPrimary)
				.lineLimit(1)

			HStack(spacing: 8) {
				headerAct(title: liked ? "已赞" : "点赞", on: liked) {
					Task { await toggleLike() }
				}
				headerAct(title: collected ? "已藏" : "收藏", on: collected) {
					Task { await toggleCollect() }
				}
				headerAct(
					title: myScore > 0 ? "\(myScore)星" : "评分",
					on: showRate || myScore > 0
				) {
					guard requireLogin() else { return }
					withAnimation(.snappy) {
						if !showRate {
							pendingScore = myScore > 0 ? myScore : 5
						}
						showRate.toggle()
					}
				}
			}
			.padding(.top, 10)
			.disabled(acting)
			.opacity(acting ? 0.7 : 1)

			if showRate {
				ratePanel
					.padding(.top, 10)
					.transition(.opacity.combined(with: .move(edge: .top)))
			}

			HStack(spacing: 0) {
				bodyTabButton(title: "简介", sub: nil, index: 0)
				bodyTabButton(title: "选集", sub: "\(currentEp)", index: 1)
				bodyTabButton(title: commentTabLabel, sub: nil, index: 2)
			}
			.padding(.top, 4)
		}
		.padding(.horizontal, pageInset)
		.padding(.top, 12)
		.background(HGTheme.bg)
		.overlay(alignment: .bottom) {
			Rectangle()
				.fill(HGTheme.glassStroke)
				.frame(height: 1)
		}
	}

	private func headerAct(title: String, on: Bool, action: @escaping () -> Void) -> some View {
		Button(action: action) {
			Text(title)
				.font(.caption.weight(.bold))
				.foregroundStyle(on ? HGTheme.accent : HGTheme.textSecondary)
				.frame(maxWidth: .infinity, minHeight: 40)
				.background(
					RoundedRectangle(cornerRadius: 10, style: .continuous)
						.fill(on ? HGTheme.accent.opacity(0.14) : HGTheme.surface)
				)
				.overlay(
					RoundedRectangle(cornerRadius: 10, style: .continuous)
						.strokeBorder(on ? HGTheme.accent.opacity(0.85) : HGTheme.glassStroke, lineWidth: 1)
				)
				.contentShape(Rectangle())
		}
		.buttonStyle(.plain)
		.accessibilityLabel(title)
	}

	private func bodyTabButton(title: String, sub: String?, index: Int) -> some View {
		let on = bodyTab == index
		return Button {
			switchBodyTab(index)
		} label: {
			HStack(spacing: 6) {
				Text(title)
					.font(.subheadline.weight(.bold))
					.foregroundStyle(on ? HGTheme.accent : HGTheme.textSecondary)
				if let sub {
					Text(sub)
						.font(.caption)
						.foregroundStyle(on ? HGTheme.accent : HGTheme.textMuted)
				}
			}
			.frame(maxWidth: .infinity, minHeight: 40)
			.overlay(alignment: .bottom) {
				Rectangle()
					.fill(on ? HGTheme.accent : Color.clear)
					.frame(height: 2)
			}
			.contentShape(Rectangle())
		}
		.buttonStyle(.plain)
		.accessibilityLabel(title)
		.accessibilityAddTraits(on ? .isSelected : [])
	}

	private func switchBodyTab(_ tab: Int) {
		guard bodyTab != tab else { return }
		withAnimation(.snappy) { bodyTab = tab }
		if tab == 2 {
			Task { await loadComments() }
		}
	}

	private var ratePanel: some View {
		VStack(alignment: .leading, spacing: 12) {
			Text("轻点选择评分")
				.font(.caption)
				.foregroundStyle(HGTheme.textMuted)
			HStack {
				ForEach(1...5, id: \.self) { s in
					Button {
						pendingScore = s
					} label: {
						Image(systemName: s <= pendingScore ? "star.fill" : "star")
							.font(.title2)
							.foregroundStyle(s <= pendingScore ? HGTheme.accent : HGTheme.textMuted)
							.frame(maxWidth: .infinity, minHeight: 44)
							.contentShape(Rectangle())
					}
					.buttonStyle(.plain)
					.accessibilityLabel("\(s) 星")
				}
			}
			HStack {
				Spacer(minLength: 0)
				Button("取消") {
					withAnimation(.snappy) { showRate = false }
				}
				.font(.subheadline)
				.foregroundStyle(HGTheme.textMuted)
				.padding(.trailing, 8)
				Button {
					Task { await rate(pendingScore) }
				} label: {
					Text("提交")
						.font(.subheadline.weight(.bold))
						.foregroundStyle(.black)
						.padding(.horizontal, 18)
						.frame(height: 34)
						.background(HGTheme.accent, in: RoundedRectangle(cornerRadius: 8, style: .continuous))
				}
				.buttonStyle(.plain)
				.disabled(acting)
			}
		}
		.padding(14)
		.background(
			RoundedRectangle(cornerRadius: 12, style: .continuous)
				.fill(HGTheme.surface)
		)
		.overlay(
			RoundedRectangle(cornerRadius: 12, style: .continuous)
				.strokeBorder(HGTheme.glassStroke, lineWidth: 1)
		)
	}

	@ViewBuilder
	private func bodyPanel(_ d: VideoDetail) -> some View {
		if bodyTab == 2 {
			VStack(spacing: 0) {
				ScrollView {
					commentsList
						.padding(.bottom, 12)
				}
				commentInputRow
			}
			.frame(maxWidth: .infinity, maxHeight: .infinity)
		} else {
			ScrollView {
				Group {
					if bodyTab == 0 {
						introPanel(d)
					} else {
						episodeBlock(d)
					}
				}
				.padding(.bottom, 32)
			}
			.frame(maxWidth: .infinity, maxHeight: .infinity)
		}
	}

	// MARK: - Intro

	private func introPanel(_ d: VideoDetail) -> some View {
		VStack(alignment: .leading, spacing: 0) {
			VStack(alignment: .leading, spacing: 6) {
				Text("评分 \(d.score > 0 ? String(format: "%.1f", d.score) : "-") · \(d.isFinished ? "已完结" : "连载中") · \(d.episodeCount)集")
					.font(.caption)
					.foregroundStyle(HGTheme.textSecondary)
				Text("热度 \(formatCount(d.hot)) · 点赞 \(formatCount(d.like)) · 收藏 \(formatCount(d.collect))")
					.font(.caption)
					.foregroundStyle(HGTheme.textSecondary)
				if d.authorId > 0 || !d.authorName.isEmpty {
					NavigationLink(value: AppRoute.author(d.authorId)) {
						Text("作者 \(d.authorName.isEmpty ? "未知" : d.authorName) ›")
							.font(.caption.weight(.semibold))
							.foregroundStyle(HGTheme.accent)
							.padding(.top, 2)
					}
					.buttonStyle(.plain)
					.disabled(d.authorId <= 0)
				}
			}
			.padding(.horizontal, pageInset)
			.padding(.top, 12)

			if !d.tags.isEmpty {
				DetailTagWrap(tags: Array(d.tags.prefix(12)))
					.padding(.horizontal, pageInset)
					.padding(.top, 12)
			}

			if hevcURL != nil {
				Toggle("优先 HEVC 线路", isOn: $useHEVC)
					.tint(HGTheme.accent)
					.font(.caption)
					.foregroundStyle(HGTheme.textSecondary)
					.padding(.horizontal, pageInset)
					.padding(.top, 12)
					.onChange(of: useHEVC) { _, _ in
						Task { await replayCurrent() }
					}
			}

			if !d.description.isEmpty {
				VStack(alignment: .leading, spacing: 6) {
					Text(d.description)
						.font(.subheadline)
						.foregroundStyle(HGTheme.textSecondary)
						.lineSpacing(3)
						.lineLimit(descExpanded ? nil : 6)
						.fixedSize(horizontal: false, vertical: true)
					if d.description.count > 60 {
						Button(descExpanded ? "收起" : "展开简介") {
							withAnimation(.snappy) { descExpanded.toggle() }
						}
						.font(.caption.weight(.semibold))
						.foregroundStyle(HGTheme.accent)
						.frame(minHeight: 32, alignment: .leading)
					}
				}
				.padding(.horizontal, pageInset)
				.padding(.top, 12)
			}

			if !related.isEmpty {
				VStack(alignment: .leading, spacing: 10) {
					Text("相关推荐")
						.font(.headline)
						.foregroundStyle(HGTheme.textPrimary)
						.padding(.horizontal, pageInset)
					relatedStrip
				}
				.padding(.top, 16)
			}
		}
	}

	// MARK: - Episodes

	private func episodeBlock(_ d: VideoDetail) -> some View {
		VStack(alignment: .leading, spacing: 12) {
			HStack(alignment: .bottom) {
				Text("选集")
					.font(.headline)
					.foregroundStyle(HGTheme.textPrimary)
				Spacer()
				Text("第 \(currentEp) 集")
					.font(.subheadline.weight(.semibold))
					.foregroundStyle(HGTheme.accent)
			}
			.padding(.horizontal, pageInset)
			.padding(.top, 12)

			// Duo：宽屏偶数列，窄屏 adaptive（避免 GeometryReader 在 ScrollView 里撑高）
			LazyVGrid(
				columns: episodeColumns(forWidth: episodeGridWidth),
				spacing: 8
			) {
				ForEach(d.episodes) { ep in
					let selected = currentEp == ep.epNum
					Button {
						Task {
							persistProgress(force: true)
							await play(ep: ep.epNum, locked: ep.locked)
						}
					} label: {
						Text(ep.locked ? "锁\(ep.epNum)" : "\(ep.epNum)")
							.font(ep.locked ? .caption2.weight(.semibold) : .subheadline.weight(selected ? .bold : .regular))
							.foregroundStyle(
								ep.locked
									? HGTheme.textMuted
									: (selected ? Color.black.opacity(0.85) : HGTheme.textPrimary)
							)
							.frame(maxWidth: .infinity)
							.frame(height: 40)
							.background(
								RoundedRectangle(cornerRadius: 8, style: .continuous)
									.fill(
										ep.locked
											? HGTheme.surface.opacity(0.55)
											: (selected ? HGTheme.accent : HGTheme.surface)
									)
							)
							.overlay(
								RoundedRectangle(cornerRadius: 8, style: .continuous)
									.strokeBorder(ep.locked ? HGTheme.glassStroke : Color.clear, lineWidth: 1)
							)
							.contentShape(Rectangle())
					}
					.buttonStyle(.plain)
					.disabled(ep.locked)
					.accessibilityLabel(ep.locked ? "第\(ep.epNum)集已锁定" : "第\(ep.epNum)集")
				}
			}
			.padding(.horizontal, pageInset)
			.onGeometryChange(for: CGFloat.self, of: { $0.size.width }) { _, w in
				if abs(w - episodeGridWidth) > 0.5 { episodeGridWidth = w }
			}
		}
	}

	private func episodeColumns(forWidth width: CGFloat) -> [GridItem] {
		let usable = max(width - pageInset * 2, 1)
		if horizontalSizeClass == .regular || usable >= 520 {
			return HGLayout.episodeColumns(width: usable)
		}
		return HGLayout.adaptiveEpisodeGrid
	}

	// MARK: - Comments / Related

	private var commentsList: some View {
		VStack(alignment: .leading, spacing: 0) {
			Text("第 \(currentEp) 集评论")
				.font(.caption)
				.foregroundStyle(HGTheme.textMuted)
				.padding(.horizontal, pageInset)
				.padding(.top, 12)
				.padding(.bottom, 4)

			if commentsLoading && comments.isEmpty {
				ProgressView()
					.tint(HGTheme.accent)
					.frame(maxWidth: .infinity)
					.padding(.vertical, 28)
			} else if comments.isEmpty {
				Text("本集暂无评论")
					.font(.subheadline)
					.foregroundStyle(HGTheme.textMuted)
					.frame(maxWidth: .infinity)
					.padding(.vertical, 28)
			} else {
				LazyVStack(alignment: .leading, spacing: 0) {
					ForEach(Array(comments.enumerated()), id: \.element.id) { index, c in
						VStack(alignment: .leading, spacing: 6) {
							Text(c.userName.isEmpty ? "用户" : c.userName)
								.font(.caption.weight(.semibold))
								.foregroundStyle(HGTheme.accent)
							Text(c.text)
								.font(.subheadline)
								.foregroundStyle(HGTheme.textPrimary)
								.fixedSize(horizontal: false, vertical: true)
							Text(c.createdAt)
								.font(.caption2)
								.foregroundStyle(HGTheme.textMuted)
						}
						.padding(.horizontal, pageInset)
						.padding(.vertical, 12)
						.onAppear {
							if index >= comments.count - 3 {
								Task { await loadMoreComments() }
							}
						}
						if index < comments.count - 1 {
							Divider().background(HGTheme.glassStroke).padding(.leading, pageInset)
						}
					}
					if commentsLoadingMore {
						ProgressView()
							.tint(HGTheme.accent)
							.frame(maxWidth: .infinity)
							.padding(.vertical, 12)
					} else if commentsPage >= commentsPages, !comments.isEmpty {
						Text("没有更多了")
							.font(.caption)
							.foregroundStyle(HGTheme.textMuted)
							.frame(maxWidth: .infinity)
							.padding(.vertical, 12)
					}
				}
			}
		}
	}

	private var commentInputRow: some View {
		HStack(spacing: 10) {
			TextField("说点什么…", text: $commentText)
				.padding(.horizontal, 12)
				.padding(.vertical, 10)
				.background(HGTheme.surface, in: RoundedRectangle(cornerRadius: 10, style: .continuous))
				.foregroundStyle(HGTheme.textPrimary)
			Button {
				Task { await sendComment() }
			} label: {
				Text("发送")
					.font(.subheadline.weight(.bold))
					.foregroundStyle(.black)
					.padding(.horizontal, 14)
					.frame(height: 40)
					.background(HGTheme.accent, in: RoundedRectangle(cornerRadius: 10, style: .continuous))
			}
			.buttonStyle(.plain)
		}
		.padding(.horizontal, pageInset)
		.padding(.top, 8)
		.padding(.bottom, 10)
		.background(HGTheme.bg)
		.overlay(alignment: .top) {
			Rectangle()
				.fill(HGTheme.glassStroke)
				.frame(height: 1)
		}
	}

	private var relatedStrip: some View {
		ScrollView(.horizontal, showsIndicators: false) {
			HStack(alignment: .top, spacing: 12) {
				ForEach(related) { item in
					NavigationLink(value: AppRoute.detail(item.id, preferEp: 0)) {
						VideoPosterCard(item: item)
					}
					.buttonStyle(.plain)
				}
			}
			.padding(.horizontal, pageInset)
		}
	}


	// MARK: - Helpers / Data

	private func formatCount(_ n: Int) -> String {
		if n >= 100_000_000 { return String(format: "%.1f亿", Double(n) / 100_000_000) }
		if n >= 10_000 { return String(format: "%.1f万", Double(n) / 10_000) }
		return "\(n)"
	}

	private func resolveStartEp(in d: VideoDetail) -> Int? {
		if preferEp > 0,
		   let hit = d.episodes.first(where: { $0.epNum == preferEp && !$0.locked }) {
			return hit.epNum
		}
		return d.episodes.first(where: { !$0.locked })?.epNum
	}

	private func load(force: Bool) async {
		// 全屏进出会让 .task 重入；已有详情则跳过重拉。若还没播起来，补一次自动播。
		if !force, loadedVideoId == videoId, detail != nil {
			if player == nil, !playLoading, let ep = detail.flatMap({ resolveStartEp(in: $0) }) {
				await play(ep: ep, locked: false)
			}
			return
		}
		loading = true
		errorText = ""
		do {
			let d = try await APIService.shared.fetchVideoDetail(id: videoId)
			detail = d
			loadedVideoId = videoId
			let vid = Int(d.id) ?? -1
			liked = d.liked || SessionStore.shared.user.likeVideoIds.contains(vid)
			collected = d.collected || SessionStore.shared.user.favoriteVideoIds.contains(vid)
			loading = false

			// 先自动播，不要被 visit / 评分 / 相关推荐拖住（否则会一直停在「准备播放…」）
			if player == nil {
				if let ep = resolveStartEp(in: d) {
					await play(ep: ep, locked: false)
				} else if d.episodes.isEmpty {
					playTip = "暂无分集"
				} else {
					playTip = "暂无可播分集"
				}
			}

			Task { await APIService.shared.visitVideo(id: videoId) }
			if SessionStore.shared.isLoggedIn {
				Task {
					if let my = try? await APIService.shared.fetchMyRating(videoId: videoId, ep: 1), my > 0 {
						myScore = my
					}
				}
			}
			related = ((try? await APIService.shared.fetchRelated(videoId: videoId)) ?? []).uniquedPreservingOrder()
		} catch {
			errorText = error.localizedDescription
			loading = false
		}
	}

	private func play(ep: Int, locked: Bool) async {
		if locked {
			playTip = "该集暂不可播"
			return
		}
		playGeneration += 1
		let gen = playGeneration
		playLoading = true
		currentEp = ep
		playTip = "获取播放地址…"
		defer {
			if gen == playGeneration {
				playLoading = false
			}
		}
		do {
			let info = try await APIService.shared.fetchPlayback(videoId: videoId, ep: ep)
			guard gen == playGeneration else { return }
			guard let url = URL(string: info.url), !info.url.isEmpty else {
				playTip = "播放地址无效"
				return
			}
			playURL = url
			expiresAt = info.expiresAt
			hevcURL = URL(string: info.hevcURL)
			await AudioSession.activatePlaybackAsync()
			guard gen == playGeneration else { return }

			let resumeAt = PlayProgressStore.load(videoId: videoId, ep: ep)

			// 主线路失败时自动换备选（HEVC ↔ H.264）
			var candidates: [URL] = []
			if useHEVC, let h = hevcURL { candidates.append(h) }
			candidates.append(url)
			if let h = hevcURL, !candidates.contains(h) { candidates.append(h) }

			var started = false
			for (idx, chosen) in candidates.enumerated() {
				guard gen == playGeneration else { return }
				playTip = idx == 0 ? "缓冲中…" : "换线重试…"
				let p = makeConfiguredPlayer(url: chosen)
				detachProgressObservers()
				player?.pause()
				player = p
				let ready = await waitForPlayerItemReady(p.currentItem, timeout: 18)
				guard gen == playGeneration else { return }
				if ready {
					if resumeAt >= 5 {
						await seekPlayer(p, to: resumeAt)
						guard gen == playGeneration else { return }
					}
					attachProgressObservers(to: p, ep: ep)
					p.play()
					playTip = ""
					started = true
					break
				}
				p.pause()
			}

			if started {
				await APIService.shared.syncHistory(videoId: videoId, ep: ep)
				let title = detail?.title ?? "短剧"
				let total = max(detail?.episodeCount ?? 1, detail?.episodes.count ?? 1, 1)
				let resume = PlayProgressStore.load(videoId: videoId, ep: ep)
				var ratio = 0.0
				if let item = player?.currentItem {
					let d = item.duration.seconds
					if d.isFinite, d > 0, resume > 0 {
						ratio = min(1, resume / d)
					}
				}
				ShortDramaLiveController.shared.start(
					videoId: videoId,
					title: title,
					episode: ep,
					episodeCount: total,
					coverURL: detail?.cover ?? "",
					progress: ratio,
					isPlaying: true,
					isBinge: false
				)
			} else {
				detachProgressObservers()
				player = nil
				playTip = "加载超时，点选集重试"
			}
		} catch {
			guard gen == playGeneration else { return }
			playTip = "播放失败，点选集重试"
			playURL = nil
		}
	}

	private func makeConfiguredPlayer(url: URL) -> AVPlayer {
		let headers: [String: String] = [
			"Referer": EndpointRouter.referer,
			"User-Agent": "HuangguoNative/1.0",
		]
		let asset = AVURLAsset(url: url, options: ["AVURLAssetHTTPHeaderFieldsKey": headers])
		let item = AVPlayerItem(asset: asset)
		item.preferredForwardBufferDuration = 4
		let p = AVPlayer(playerItem: item)
		p.automaticallyWaitsToMinimizeStalling = true
		p.isMuted = false
		p.volume = 1
		return p
	}

	private func seekPlayer(_ player: AVPlayer, to seconds: Double) async {
		let t = CMTime(seconds: seconds, preferredTimescale: 600)
		guard t.isValid, !t.isIndefinite else { return }
		await withCheckedContinuation { (cont: CheckedContinuation<Void, Never>) in
			player.seek(to: t, toleranceBefore: .zero, toleranceAfter: .zero) { _ in
				cont.resume()
			}
		}
	}

	private func detachProgressObservers() {
		if let progressObserver {
			player?.removeTimeObserver(progressObserver)
			self.progressObserver = nil
		}
		if let endObserver {
			NotificationCenter.default.removeObserver(endObserver)
			self.endObserver = nil
		}
	}

	private func attachProgressObservers(to player: AVPlayer, ep: Int) {
		detachProgressObservers()
		let vid = videoId
		let gate = progressSaveGate
		let interval = CMTime(seconds: 1, preferredTimescale: 600)
		progressObserver = player.addPeriodicTimeObserver(forInterval: interval, queue: .main) { [weak player] time in
			guard let player else { return }
			let sec = time.seconds
			guard sec.isFinite, sec >= 0 else { return }
			var duration: Double = 0
			if let item = player.currentItem {
				let d = item.duration.seconds
				if d.isFinite, d > 0 { duration = d }
			}
			if duration > 0 {
				let ratio = min(1, max(0, sec / duration))
				Task { @MainActor in
					ShortDramaLiveController.shared.updatePlayback(
						progress: ratio,
						isPlaying: player.rate > 0.05
					)
				}
			}
			guard gate.allow(force: false) else { return }
			PlayProgressStore.save(videoId: vid, ep: ep, sec: sec, duration: duration)
		}
		endObserver = NotificationCenter.default.addObserver(
			forName: .AVPlayerItemDidPlayToEndTime,
			object: player.currentItem,
			queue: .main
		) { _ in
			PlayProgressStore.clear(videoId: vid, ep: ep)
			Task { @MainActor in
				ShortDramaLiveController.shared.updatePlayback(progress: 1, isPlaying: false)
			}
		}
	}

	private func persistProgress(force: Bool) {
		guard let player else { return }
		let sec = player.currentTime().seconds
		guard sec.isFinite, sec >= 0 else { return }
		guard progressSaveGate.allow(force: force) else { return }
		var duration: Double = 0
		if let item = player.currentItem {
			let d = item.duration.seconds
			if d.isFinite, d > 0 { duration = d }
		}
		PlayProgressStore.save(videoId: videoId, ep: currentEp, sec: sec, duration: duration)
	}

	/// 等 HLS 真正 ready / failed，避免 create 后立刻 play 却一直卡住
	private func waitForPlayerItemReady(_ item: AVPlayerItem?, timeout: TimeInterval) async -> Bool {
		guard let item else { return false }
		if item.status == .readyToPlay { return true }
		if item.status == .failed { return false }

		return await withCheckedContinuation { continuation in
			final class Box: @unchecked Sendable {
				var obs: NSKeyValueObservation?
				var done = false
				let lock = NSLock()
				func finish(_ ok: Bool, _ cont: CheckedContinuation<Bool, Never>) {
					lock.lock()
					defer { lock.unlock() }
					guard !done else { return }
					done = true
					obs?.invalidate()
					obs = nil
					cont.resume(returning: ok)
				}
			}
			let box = Box()
			box.obs = item.observe(\.status, options: [.initial, .new]) { item, _ in
				switch item.status {
				case .readyToPlay: box.finish(true, continuation)
				case .failed: box.finish(false, continuation)
				default: break
				}
			}
			Task {
				try? await Task.sleep(nanoseconds: UInt64(timeout * 1_000_000_000))
				box.finish(item.status == .readyToPlay, continuation)
			}
		}
	}

	private func replayCurrent() async {
		await play(ep: currentEp, locked: false)
	}

	@MainActor
	private func requireLogin() -> Bool {
		if SessionStore.shared.isLoggedIn { return true }
		needLogin = true
		flashToast("请先登录后再操作")
		return false
	}

	@MainActor
	private func flashToast(_ text: String) {
		toastTask?.cancel()
		toast = text
		toastTask = Task {
			try? await Task.sleep(nanoseconds: 2_200_000_000)
			guard !Task.isCancelled else { return }
			toast = ""
		}
	}

	@MainActor
	private func toggleLike() async {
		guard requireLogin() else { return }
		guard !acting else { return }
		let next = !liked
		liked = next
		acting = true
		defer { acting = false }
		do {
			liked = try await APIService.shared.likeVideo(id: videoId, ep: currentEp, on: next)
			flashToast(liked ? "已点赞" : "已取消点赞")
			UIImpactFeedbackGenerator(style: .light).impactOccurred()
		} catch {
			liked = !next
			flashToast(error.localizedDescription)
		}
	}

	@MainActor
	private func toggleCollect() async {
		guard requireLogin() else { return }
		guard !acting else { return }
		let next = !collected
		collected = next
		acting = true
		defer { acting = false }
		do {
			collected = try await APIService.shared.collectVideo(id: videoId, ep: currentEp, on: next)
			flashToast(collected ? "已收藏" : "已取消收藏")
			UIImpactFeedbackGenerator(style: .light).impactOccurred()
		} catch {
			collected = !next
			flashToast(error.localizedDescription)
		}
	}

	@MainActor
	private func rate(_ s: Int) async {
		guard requireLogin() else { return }
		guard !acting else { return }
		let previous = myScore
		myScore = s
		acting = true
		defer { acting = false }
		do {
			myScore = try await APIService.shared.rateVideo(id: videoId, score: s)
			showRate = false
			flashToast("已评分 \(myScore) 星")
			UIImpactFeedbackGenerator(style: .light).impactOccurred()
		} catch {
			myScore = previous
			flashToast(error.localizedDescription)
		}
	}

	@MainActor
	private func loadComments() async {
		commentsLoading = true
		defer { commentsLoading = false }
		do {
			let r = try await APIService.shared.fetchComments(videoId: videoId, page: 1)
			comments = r.items.uniquedPreservingOrder()
			commentsPage = max(r.page, 1)
			commentsPages = max(r.pages, 1)
			commentsTotal = max(r.total, comments.count)
			if commentsPages <= 1, r.items.count >= 20 {
				commentsPages = 2
			}
		} catch {
			flashToast(error.localizedDescription)
		}
	}

	@MainActor
	private func loadMoreComments() async {
		guard !commentsLoadingMore, commentsPage < commentsPages else { return }
		commentsLoadingMore = true
		defer { commentsLoadingMore = false }
		let next = commentsPage + 1
		do {
			let r = try await APIService.shared.fetchComments(videoId: videoId, page: next)
			if r.items.isEmpty {
				commentsPages = commentsPage
			} else {
				comments.mergeUnique(r.items)
				commentsPage = max(r.page, next)
				commentsPages = max(r.pages, commentsPages)
				if r.items.count >= 20, commentsPage >= commentsPages {
					commentsPages = commentsPage + 1
				}
			}
		} catch {
			flashToast(error.localizedDescription)
		}
	}

	@MainActor
	private func sendComment() async {
		guard requireLogin() else { return }
		let t = commentText.trimmingCharacters(in: .whitespacesAndNewlines)
		guard !t.isEmpty else { return }
		do {
			try await APIService.shared.postComment(videoId: videoId, text: t, ep: currentEp)
			commentText = ""
			await loadComments()
			flashToast("评论已发送")
		} catch {
			flashToast(error.localizedDescription)
		}
	}
}

/// 简介标签换行（对齐安卓 tags wrap）
private struct DetailTagWrap: View {
	let tags: [String]

	var body: some View {
		DetailTagWrapLayout(spacing: 6) {
			ForEach(tags, id: \.self) { tag in
				Text(tag)
					.font(.caption2.weight(.medium))
					.foregroundStyle(HGTheme.textSecondary)
					.padding(.horizontal, 10)
					.padding(.vertical, 5)
					.background(HGTheme.surface, in: RoundedRectangle(cornerRadius: 6, style: .continuous))
			}
		}
	}
}

private struct DetailTagWrapLayout: Layout {
	var spacing: CGFloat = 6

	func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
		let maxWidth = proposal.width ?? .infinity
		var x: CGFloat = 0
		var y: CGFloat = 0
		var rowH: CGFloat = 0
		var totalH: CGFloat = 0
		for view in subviews {
			let size = view.sizeThatFits(.unspecified)
			if x > 0, x + size.width > maxWidth {
				y += rowH + spacing
				x = 0
				rowH = 0
			}
			rowH = max(rowH, size.height)
			x += size.width + spacing
			totalH = y + rowH
		}
		return CGSize(width: maxWidth.isFinite ? maxWidth : x, height: totalH)
	}

	func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
		var x = bounds.minX
		var y = bounds.minY
		var rowH: CGFloat = 0
		for view in subviews {
			let size = view.sizeThatFits(.unspecified)
			if x > bounds.minX, x + size.width > bounds.maxX {
				y += rowH + spacing
				x = bounds.minX
				rowH = 0
			}
			view.place(at: CGPoint(x: x, y: y), proposal: ProposedViewSize(size))
			rowH = max(rowH, size.height)
			x += size.width + spacing
		}
	}
}

/// 全屏状态需要同步可读，不能只靠 @State 发布时机
private final class FullscreenGate {
	var isFullscreen = false
}

/// 进度写入节流（引用类型，便于 AVPlayer 回调里安全访问）
private final class ProgressSaveGate {
	private var lastAt: Date = .distantPast
	private let gap: TimeInterval = 4

	func allow(force: Bool) -> Bool {
		let now = Date()
		if !force, now.timeIntervalSince(lastAt) < gap {
			return false
		}
		lastAt = now
		return true
	}
}
