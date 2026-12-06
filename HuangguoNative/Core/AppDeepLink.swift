import Foundation
import Observation

/// App 级深链：Live Activity / URL Scheme → 刷剧或详情
@Observable
@MainActor
final class AppDeepLink {
	static let shared = AppDeepLink()

	var pendingVideoId: String?
	var pendingEp: Int?
	/// 打开刷剧 Tab
	var openShortsToken: Int = 0
	/// 打开详情（任意 Tab 的 NavigationStack 推入）
	var openDetailToken: Int = 0

	private init() {}

	func handle(url: URL) {
		guard url.scheme == "huangguo" else { return }
		let host = (url.host ?? "").lowercased()
		let items = URLComponents(url: url, resolvingAgainstBaseURL: false)?.queryItems
		let id = items?.first(where: { $0.name == "id" })?.value
		let ep = items?.first(where: { $0.name == "ep" })?.value.flatMap(Int.init)

		pendingVideoId = id
		pendingEp = ep

		if host == "shorts" || url.path.contains("shorts") {
			openShortsToken &+= 1
			return
		}
		if host == "detail" || url.path.contains("detail") {
			openDetailToken &+= 1
		}
	}
}
