import SwiftUI

struct HomeView: View {
	@Binding var path: NavigationPath
	@State private var data: HomeData?
	@State private var originals: [VideoCard] = []
	@State private var hotList: [VideoCard] = []
	@State private var loading = true
	@State private var errorText = ""
	@State private var loadHint = "加载首页…"
	@State private var probeHost = ""
	@State private var searchKeyword = ""
	@State private var searching = false
	@State private var searchItems: [VideoCard] = []
	@State private var searchPage = 1
	@State private var searchPages = 1
	@State private var searchLoading = false
	@Environment(\.horizontalSizeClass) private var horizontalSizeClass
	@Environment(\.hgPageInset) private var pageInset

	var body: some View {
		ScrollView {
			VStack(alignment: .leading, spacing: 0) {
				searchBar
					.padding(.horizontal, pageInset)
					.padding(.top, 4)
					.padding(.bottom, 8)

				if searching {
					searchResults
				} else if let data {
					homeContent(data)
				} else if !errorText.isEmpty {
					StateBox(text: errorText) { Task { await reload(showSkeleton: true) } }
				} else if loading {
					VStack(spacing: 8) {
						ProgressView()
							.tint(HGTheme.accent)
						Text(loadHint)
							.font(.subheadline)
							.foregroundStyle(HGTheme.textSecondary)
						if !probeHost.isEmpty {
							Text(probeHost)
								.font(.caption)
								.foregroundStyle(HGTheme.textMuted)
						}
					}
					.frame(maxWidth: .infinity)
					.padding(.vertical, 28)
					SkeletonHomeBlocks()
				}
			}
			.padding(.bottom, 24)
		}
		.background(HGTheme.bg.ignoresSafeArea())
		.navigationTitle("黄果")
		.navigationBarTitleDisplayMode(.large)
		.task {
			guard data == nil else { return }
			await reload(showSkeleton: true)
		}
		.refreshable { await reload(showSkeleton: false) }
	}

	private var searchBar: some View {
		HStack(spacing: 10) {
			Image(systemName: "magnifyingglass")
				.foregroundStyle(HGTheme.textMuted)
			TextField("搜索短剧", text: $searchKeyword)
				.textInputAutocapitalization(.never)
				.disableAutocorrection(true)
				.submitLabel(.search)
				.onSubmit { Task { await runSearch(reset: true) } }
			if searching || !searchKeyword.isEmpty {
				Button("取消") {
					searchKeyword = ""
					searching = false
					searchItems = []
				}
				.font(.subheadline.weight(.semibold))
				.foregroundStyle(HGTheme.accent)
			}
		}
		.padding(.horizontal, 12)
		.padding(.vertical, 10)
		.background(HGTheme.surface, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
	}

	@ViewBuilder
	private var searchResults: some View {
		if searchLoading && searchItems.isEmpty {
			SkeletonRowList()
		} else if searchItems.isEmpty {
			StateBox(text: "无搜索结果")
		} else {
			LazyVStack(spacing: 4) {
				ForEach(searchItems) { item in
					Button { path.append(AppRoute.detail(item.id, preferEp: 0)) } label: {
						VideoRowCard(item: item).padding(.horizontal, pageInset)
					}
					.buttonStyle(.plain)
				}
				InfiniteScrollFooter(hasMore: searchPage <= searchPages, loading: searchLoading) {
					Task { await runSearch(reset: false) }
				}
			}
		}
	}

	@ViewBuilder
	private func homeContent(_ data: HomeData) -> some View {
		HGGlass.toolbarCluster(spacing: 14) {
			HStack(spacing: 12) {
				quick("flame.fill", "热播榜") { path.append(AppRoute.rank) }
				quick("rectangle.stack.fill", "专题") { path.append(AppRoute.topics) }
				quick("clock.fill", "更新") { path.append(AppRoute.latest) }
			}
			.padding(.horizontal, pageInset)
		}

		if !data.banners.isEmpty {
			// 官网 Banner 实测 1920×640（3:1）；边距随 size class；宽屏封顶高度
			let inset = pageInset
			ScrollView(.horizontal, showsIndicators: false) {
				HStack(spacing: 12) {
					ForEach(data.banners) { b in
						Button { path.append(AppRoute.detail(b.videoId, preferEp: 0)) } label: {
							bannerCard(b)
						}
						.buttonStyle(.plain)
						.containerRelativeFrame(.horizontal) { length, _ in
							max(length - inset * 2, 200)
						}
					}
				}
				.scrollTargetLayout()
				.padding(.horizontal, inset)
			}
			.scrollTargetBehavior(.viewAligned)
			.padding(.top, 16)
		}

		if !originals.isEmpty {
			SectionHeader(title: "黄果原创", actionTitle: "更多") { path.append(AppRoute.original) }
			horizontalCards(originals)
		}
		if !data.featured.isEmpty {
			SectionHeader(title: "精选推荐")
			horizontalCards(data.featured)
		}
		if !data.latest.isEmpty {
			SectionHeader(title: "最近上新", actionTitle: "更多") { path.append(AppRoute.latest) }
			horizontalCards(data.latest)
		}
		if !hotList.isEmpty {
			SectionHeader(title: "热播短剧", actionTitle: "更多") { path.append(AppRoute.rank) }
			horizontalCards(hotList)
		}
		ForEach(data.cateRec) { cate in
			SectionHeader(title: cate.cateName)
			horizontalCards(cate.videos)
		}
		if !data.topicRec.isEmpty {
			SectionHeader(title: "专题推荐", actionTitle: "更多") { path.append(AppRoute.topics) }
			ScrollView(.horizontal, showsIndicators: false) {
				HStack(alignment: .top, spacing: 12) {
					ForEach(data.topicRec) { t in
						Button { path.append(AppRoute.topicDetail(t.slug)) } label: {
							topicCard(t)
						}
						.buttonStyle(.plain)
					}
				}
				.padding(.horizontal, pageInset)
			}
		}
	}

	/// 对齐 Android：封面约 16:9；regular 加宽
	private func topicCard(_ t: TopicLite) -> some View {
		let w = HGLayout.topicStripWidth(horizontalSizeClass)
		let h = w * 94.0 / 168.0
		return VStack(alignment: .leading, spacing: 6) {
			HGCoverImage(url: t.cover, cornerRadius: 10, contentMode: .fill, previewWidth: w)
				.frame(width: w, height: h)
				.clipped()
			Text(t.title)
				.font(.subheadline.weight(.semibold))
				.foregroundStyle(HGTheme.textPrimary)
				.lineLimit(2)
				.frame(width: w, alignment: .leading)
			if t.videoCount > 0 {
				Text("\(t.videoCount) 部作品")
					.font(.caption)
					.foregroundStyle(HGTheme.textSecondary)
					.lineLimit(1)
					.frame(width: w, alignment: .leading)
			}
		}
		.frame(width: w, alignment: .topLeading)
	}

	private func bannerCard(_ b: HomeBanner) -> some View {
		ZStack(alignment: .bottomLeading) {
			HGCoverImage(url: b.image, cornerRadius: 14, contentMode: .fill)
				.frame(maxWidth: .infinity, maxHeight: .infinity)
				.hgBackgroundExtension()
			LinearGradient(
				colors: [.clear, .black.opacity(0.72)],
				startPoint: .center,
				endPoint: .bottom
			)
			if !b.title.isEmpty || b.score > 0 {
				VStack(alignment: .leading, spacing: 2) {
					if !b.title.isEmpty {
						Text(b.title)
							.font(.subheadline.weight(.semibold))
							.foregroundStyle(.white)
							.lineLimit(1)
					}
					if b.score > 0 {
						Text(String(format: "%.1f 分", b.score))
							.font(.caption)
							.foregroundStyle(HGTheme.accent)
					}
				}
				.padding(12)
			}
		}
		// Duo 宽屏：保持约 3:1，但限制最大高度，避免内屏过扁
		.aspectRatio(3, contentMode: .fit)
		.frame(maxWidth: .infinity)
		.frame(maxHeight: HGLayout.bannerMaxHeight(horizontalSizeClass))
		.clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
		.contentShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
	}

	private func horizontalCards(_ items: [VideoCard]) -> some View {
		ScrollView(.horizontal, showsIndicators: false) {
			HStack(alignment: .top, spacing: 12) {
				ForEach(items) { item in
					Button { path.append(AppRoute.detail(item.id, preferEp: 0)) } label: {
						VideoPosterCard(item: item)
					}
					.buttonStyle(.plain)
				}
			}
			.padding(.horizontal, pageInset)
		}
	}

	private func quick(_ system: String, _ label: String, action: @escaping () -> Void) -> some View {
		Button(action: action) {
			HStack(spacing: 8) {
				Image(systemName: system)
					.font(.subheadline.weight(.semibold))
				Text(label)
					.font(.subheadline.weight(.semibold))
			}
			.foregroundStyle(HGTheme.textPrimary)
			.frame(maxWidth: .infinity, minHeight: 44)
			.padding(.vertical, 10)
		}
		.buttonStyle(.plain)
		.hgGlassInteractive(tint: HGTheme.accent.opacity(0.55))
	}

	private func reload(showSkeleton: Bool) async {
		if showSkeleton { loading = true }
		errorText = ""
		loadHint = "正在选择最快线路…"
		probeHost = EndpointRouter.currentHost
		_ = await EndpointRouter.shared.ensureReady()
		probeHost = EndpointRouter.currentHost
		loadHint = "加载首页…"
		do {
			async let homeTask = APIService.shared.fetchHome()
			async let origTask = APIService.shared.fetchOriginal(page: 1)
			async let ranksTask = APIService.shared.fetchRanks(type: "hot")
			var home = try await homeTask
			let orig = (try? await origTask)?.items ?? []
			originals = Array(orig.prefix(8))
			let ranks = (try? await ranksTask) ?? []
			hotList = Array(ranks.prefix(8).map { $0.asVideoCard() })
			// Banner 接口常无 title：先从本页列表补，再异步拉详情
			home.banners = fillBannerTitlesLocal(
				home.banners,
				pools: [home.featured, home.latest, originals, hotList] + home.cateRec.map(\.videos)
			)
			data = home
			Task { await fillBannerTitlesRemote() }
		} catch {
			if data == nil {
				errorText = error.localizedDescription
			}
		}
		loading = false
	}

	private func findCardTitle(_ pools: [[VideoCard]], videoId: String) -> String {
		guard !videoId.isEmpty, videoId != "0" else { return "" }
		for pool in pools {
			if let hit = pool.first(where: { $0.id == videoId }), !hit.title.isEmpty {
				return hit.title
			}
		}
		return ""
	}

	private func fillBannerTitlesLocal(_ list: [HomeBanner], pools: [[VideoCard]]) -> [HomeBanner] {
		list.map { b in
			var next = b
			if next.title.isEmpty {
				next.title = findCardTitle(pools, videoId: next.videoId)
			}
			return next
		}
	}

	/// 本地列表对不上的 Banner，再拉详情补剧名（不挡首屏）
	private func fillBannerTitlesRemote() async {
		guard let banners = data?.banners else { return }
		let needVids = banners.compactMap { b -> String? in
			(b.title.isEmpty && !b.videoId.isEmpty && b.videoId != "0") ? b.videoId : nil
		}
		guard !needVids.isEmpty else { return }
		for vid in needVids {
			do {
				let detail = try await APIService.shared.fetchVideoDetail(id: vid)
				guard !detail.title.isEmpty else { continue }
				guard var latest = data else { return }
				guard let i = latest.banners.firstIndex(where: { $0.videoId == vid }) else { continue }
				guard latest.banners[i].title.isEmpty else { continue }
				latest.banners[i].title = detail.title
				if detail.score > 0, latest.banners[i].score <= 0 {
					latest.banners[i].score = detail.score
				}
				data = latest
			} catch {
				continue
			}
		}
	}

	private func runSearch(reset: Bool) async {
		let q = searchKeyword.trimmingCharacters(in: .whitespacesAndNewlines)
		guard !q.isEmpty else { return }
		searching = true
		if reset {
			searchPage = 1
			searchItems = []
		} else {
			guard !searchLoading, searchPage <= searchPages else { return }
		}
		searchLoading = true
		do {
			let r = try await APIService.shared.fetchSearch(q: q, page: searchPage)
			if reset { searchItems = r.items } else { searchItems.mergeUnique(r.items) }
			searchPages = max(r.pages, 1)
			searchPage = r.page + 1
		} catch {
			if searchItems.isEmpty {
				errorText = error.localizedDescription
			}
		}
		searchLoading = false
	}
}

private extension RankItem {
	func asVideoCard() -> VideoCard {
		VideoCard(
			id: videoId,
			title: title,
			cover: cover,
			score: score,
			hot: metricValue,
			episodeCount: episodeCount,
			isFinished: isFinished,
			tags: tags,
			desc: cateName,
			badge: metricLabel,
			durationSec: 0,
			cateId: ""
		)
	}
}
