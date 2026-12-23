import SwiftUI

struct MyListView: View {
	@Environment(\.hgPageInset) private var pageInset
	@Binding var path: NavigationPath
	let kind: MyListKind

	@State private var history: [HistoryItem] = []
	@State private var postHistory: [PostHistoryItem] = []
	@State private var histTab = "all"
	@State private var collects: [CollectItem] = []
	@State private var follows: [FollowUser] = []
	@State private var page = 1
	@State private var pages = 1
	@State private var loading = true
	@State private var errorText = ""

	var body: some View {
		VStack(spacing: 0) {
			if kind == .history {
				HStack(spacing: 8) {
					histChip("全部", "all")
					histChip("吃瓜", "chigua")
					histChip("漫剧", "manju")
					Spacer()
				}
				.padding(.horizontal, pageInset)
				.padding(.vertical, 8)
			}

			ScrollView {
				if loading && isEmpty {
					SkeletonRowList()
				} else if !errorText.isEmpty && isEmpty {
					StateBox(text: errorText) { Task { await load(reset: true) } }
				} else if isEmpty {
					StateBox(text: emptyHint)
				} else {
					LazyVStack(spacing: 8) {
						switch kind {
						case .history:
							ForEach(filteredHistoryRows) { row in
								Button {
									if !row.postId.isEmpty {
										path.append(AppRoute.postDetail(row.postId))
									} else {
										path.append(AppRoute.detail(row.videoId, preferEp: row.lastEp))
									}
								} label: {
									rowView(cover: row.cover, title: row.title, sub: row.sub)
								}.buttonStyle(.plain)
							}
						case .collects, .likes:
							ForEach(collects) { item in
								Button { path.append(AppRoute.detail(item.videoId, preferEp: 0)) } label: {
									rowView(cover: item.cover, title: item.title, sub: item.categoryName)
								}.buttonStyle(.plain)
							}
						case .follows:
							ForEach(follows) { u in
								Button { path.append(AppRoute.author(u.id)) } label: {
									HStack(spacing: 12) {
										HGCoverImage(url: u.avatar, cornerRadius: 24, previewWidth: 48)
											.frame(width: 48, height: 48)
										VStack(alignment: .leading, spacing: 4) {
											Text(u.nickname).foregroundStyle(HGTheme.textPrimary).font(.body.weight(.semibold))
											Text(u.sign).font(.caption).foregroundStyle(HGTheme.textSecondary).lineLimit(1)
										}
										Spacer()
									}
									.padding(.horizontal, pageInset)
								}.buttonStyle(.plain)
							}
						}
						if kind != .history || histTab != "chigua" {
							InfiniteScrollFooter(hasMore: page <= pages, loading: loading) {
								Task { await load(reset: false) }
							}
						}
					}
				}
			}
		}
		.background(HGTheme.bg.ignoresSafeArea())
		.navigationTitle(kind.title)
		.navigationBarTitleDisplayMode(.inline)
		.task { await load(reset: true) }
	}

	private var emptyHint: String {
		if kind == .history, histTab == "chigua" { return "暂无图文历史" }
		return "暂无内容"
	}

	private var isEmpty: Bool {
		switch kind {
		case .history: return filteredHistoryRows.isEmpty
		case .collects, .likes: return collects.isEmpty
		case .follows: return follows.isEmpty
		}
	}

	private struct HistoryRow: Identifiable {
		let id: String
		var title: String
		var sub: String
		var cover: String
		var videoId: String
		var postId: String
		var lastEp: Int
	}

	private var filteredHistoryRows: [HistoryRow] {
		if histTab == "chigua" {
			return postHistory.map {
				HistoryRow(id: "p\($0.id)", title: $0.title, sub: $0.sub, cover: $0.cover, videoId: "", postId: $0.postId, lastEp: 0)
			}
		}
		var videos = history
		if histTab == "manju" {
			videos = history.filter { $0.cateId == 25 || $0.categoryName == "漫剧" }
		}
		var rows = videos.map {
			HistoryRow(
				id: "v\($0.id)",
				title: $0.title,
				sub: "看到第\($0.lastEp)集 · \($0.categoryName)",
				cover: $0.cover,
				videoId: $0.videoId,
				postId: "",
				lastEp: $0.lastEp
			)
		}
		if histTab == "all" {
			rows.append(contentsOf: postHistory.map {
				HistoryRow(id: "p\($0.id)", title: $0.title, sub: $0.sub, cover: $0.cover, videoId: "", postId: $0.postId, lastEp: 0)
			})
		}
		return rows
	}

	private func histChip(_ title: String, _ value: String) -> some View {
		Button(title) { histTab = value }
			.font(.subheadline.weight(.semibold))
			.foregroundStyle(histTab == value ? .black : HGTheme.textPrimary)
			.padding(.horizontal, 14)
			.padding(.vertical, 8)
			.background(Capsule().fill(histTab == value ? HGTheme.accent : HGTheme.surface))
			.frame(minHeight: 44)
	}

	private func rowView(cover: String, title: String, sub: String) -> some View {
		HStack(spacing: 12) {
			HGCoverImage(url: cover, cornerRadius: 8, previewWidth: 64).frame(width: 64, height: 86)
			VStack(alignment: .leading, spacing: 6) {
				Text(title).font(.body.weight(.semibold)).foregroundStyle(HGTheme.textPrimary).lineLimit(2)
				Text(sub).font(.caption).foregroundStyle(HGTheme.textSecondary)
			}
			Spacer(minLength: 0)
		}
		.padding(.horizontal, pageInset)
	}

	private func load(reset: Bool) async {
		if !reset { guard !loading, page <= pages else { return } }
		if reset { page = 1; history = []; postHistory = []; collects = []; follows = []; errorText = "" }
		loading = true
		do {
			switch kind {
			case .history:
				let r = try await APIService.shared.fetchMyHistory(page: page)
				if reset { history = r.items } else { history.mergeUnique(r.items) }
				pages = max(r.pages, 1); page = r.page + 1
				if reset {
					postHistory = (try? await APIService.shared.fetchPostHistoryHtml()) ?? []
				}
			case .collects:
				let r = try await APIService.shared.fetchMyCollects(page: page)
				if reset { collects = r.items } else { collects.mergeUnique(r.items) }
				pages = max(r.pages, 1); page = r.page + 1
			case .likes:
				let r = try await APIService.shared.fetchMyLikes(page: page)
				if reset { collects = r.items } else { collects.mergeUnique(r.items) }
				pages = max(r.pages, 1); page = r.page + 1
			case .follows:
				let r = try await APIService.shared.fetchMyFollows(page: page)
				if reset { follows = r.items } else { follows.mergeUnique(r.items) }
				pages = max(r.pages, 1); page = r.page + 1
			}
		} catch {
			errorText = error.localizedDescription
		}
		loading = false
	}
}
