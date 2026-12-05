import Foundation

extension Array {
	/// ForEach 要求 Identifiable.id 唯一；接口偶发重复条目时保序去重。
	func uniquedPreservingOrder() -> [Element] where Element: Identifiable, Element.ID: Hashable {
		var seen = Set<Element.ID>()
		return filter { seen.insert($0.id).inserted }
	}

	mutating func mergeUnique(_ more: [Element]) where Element: Identifiable, Element.ID: Hashable {
		var seen = Set(map(\.id))
		for item in more where seen.insert(item.id).inserted {
			append(item)
		}
	}
}

struct VideoCard: Identifiable, Hashable, Sendable {
	let id: String
	var title: String
	var cover: String
	var score: Double
	var hot: Int
	var episodeCount: Int
	var isFinished: Bool
	var tags: [String]
	var desc: String
	var badge: String
	var durationSec: Int
	var cateId: String
}

struct HomeBanner: Identifiable, Hashable, Sendable {
	let id: String
	var videoId: String
	var title: String
	var image: String
	var score: Double
	var desc: String
}

struct CateRec: Identifiable, Hashable, Sendable {
	var id: String { cateId }
	var cateId: String
	var cateName: String
	var videos: [VideoCard]
}

struct TopicLite: Identifiable, Hashable, Sendable {
	let id: String
	var title: String
	var slug: String
	var cover: String
	var intro: String
	var videoCount: Int
}

struct HomeData: Sendable {
	var banners: [HomeBanner]
	var featured: [VideoCard]
	var latest: [VideoCard]
	var cateRec: [CateRec]
	var topicRec: [TopicLite]
}

struct CategoryItem: Identifiable, Hashable, Sendable {
	let id: String
	var name: String
	var route: String
}

struct RankItem: Identifiable, Hashable, Sendable {
	var id: String { videoId }
	var rank: Int
	var videoId: String
	var title: String
	var cover: String
	var cateName: String
	var episodeCount: Int
	var isFinished: Bool
	var score: Double
	var tags: [String]
	var metricLabel: String
	var metricValue: Int
}

struct EpisodeItem: Identifiable, Hashable, Sendable {
	var id: Int { epNum }
	var epNum: Int
	var title: String
	var durationSec: Int
	var locked: Bool
}

struct VideoDetail: Identifiable, Sendable {
	let id: String
	var title: String
	var description: String
	var cover: String
	var score: Double
	var episodeCount: Int
	var isFinished: Bool
	var tags: [String]
	var hot: Int
	var like: Int
	var collect: Int
	var authorId: Int
	var authorName: String
	var episodes: [EpisodeItem]
	var liked: Bool
	var collected: Bool
}

struct PlaybackInfo: Sendable {
	var url: String
	var hevcURL: String
	var expiresAt: Int
}

struct PageResult<T: Sendable>: Sendable {
	var items: [T]
	var page: Int
	var pages: Int
	var total: Int
}

enum APIJSON {
	static func string(_ any: Any?, _ keys: String...) -> String {
		for k in keys {
			if let d = any as? [String: Any], let v = d[k] {
				if let s = v as? String { return s }
				if let n = v as? NSNumber { return n.stringValue }
			}
		}
		return ""
	}

	static func int(_ any: Any?, _ keys: String...) -> Int {
		for k in keys {
			if let d = any as? [String: Any], let v = d[k] {
				if let i = v as? Int { return i }
				if let n = v as? NSNumber { return n.intValue }
				if let s = v as? String, let i = Int(s) { return i }
			}
		}
		return 0
	}

	static func double(_ any: Any?, _ keys: String...) -> Double {
		for k in keys {
			if let d = any as? [String: Any], let v = d[k] {
				if let d0 = v as? Double { return d0 }
				if let n = v as? NSNumber { return n.doubleValue }
				if let s = v as? String, let d0 = Double(s) { return d0 }
			}
		}
		return 0
	}

	static func bool(_ any: Any?, _ keys: String...) -> Bool {
		for k in keys {
			if let d = any as? [String: Any], let v = d[k] {
				if let b = v as? Bool { return b }
				if let n = v as? NSNumber { return n.boolValue }
				if let s = v as? String { return s == "1" || s.lowercased() == "true" }
			}
		}
		return false
	}

	static func dict(_ any: Any?) -> [String: Any]? { any as? [String: Any] }
	static func arr(_ any: Any?) -> [Any] { (any as? [Any]) ?? [] }
}

/// 封面图床：启动后读当前线路 `/api/site/config` 的 `webp.base` / `webp.hosts`。
enum CoverCDN {
	private static let baseKey = "hg_cover_base"
	private static let hostsKey = "hg_cover_hosts"
	private static let lock = NSLock()
	private static let fallbackBase = "https://new2.adjykj.com"
	private static let fallbackHosts = [
		"pic.adjykj.com",
		"new.adjykj.com",
		"image.adjykj.com",
		"pic.aluxvl.cn",
		"huangguoai.com",
	]

	private static var baseURLStorage: String = {
		if let saved = UserDefaults.standard.string(forKey: baseKey),
		   saved.hasPrefix("http://") || saved.hasPrefix("https://") {
			return saved
		}
		return fallbackBase
	}()

	private static var hostsStorage: [String] = {
		guard let raw = UserDefaults.standard.string(forKey: hostsKey), !raw.isEmpty else {
			return fallbackHosts
		}
		let hosts = raw.split(separator: ",").map { normalizeHost(String($0)) }.filter { !$0.isEmpty }
		return hosts.isEmpty ? fallbackHosts : hosts
	}()

	private static var refreshTask: Task<Void, Never>?

	static var baseURL: String {
		lock.lock()
		defer { lock.unlock() }
		return baseURLStorage
	}

	static var hosts: [String] {
		lock.lock()
		defer { lock.unlock() }
		return hostsStorage
	}

	static func resolve(_ raw: String) -> String {
		let s = raw.trimmingCharacters(in: .whitespacesAndNewlines)
		guard !s.isEmpty else { return "" }
		if s.hasPrefix("http://") || s.hasPrefix("https://") {
			return s
		}
		let base = baseURL
		if s.hasPrefix("/") { return base + s }
		return base + "/" + s
	}

	/// 下载候选：webp.base 优先，再按 hosts，最多 4 条；原地址垫底。
	static func candidates(for url: String) -> [String] {
		var out: [String] = []
		if let baseHost = URL(string: baseURL)?.host?.lowercased(),
		   let swapped = swapHost(url, baseHost) {
			out.append(swapped)
		}
		for host in hosts {
			if out.count >= 4 { break }
			guard let next = swapHost(url, host), !out.contains(next) else { continue }
			out.append(next)
		}
		if out.count < 4, !out.contains(url) {
			out.append(url)
		}
		return out.isEmpty ? [url] : out
	}

	/// 每个进程拉一次。先等线路选好，再读该线路的 webp。
	static func refresh() async {
		let task: Task<Void, Never>
		lock.lock()
		if let existing = refreshTask {
			task = existing
			lock.unlock()
		} else {
			let created = Task { await pull() }
			refreshTask = created
			task = created
			lock.unlock()
		}
		await task.value
	}

	private static func pull() async {
		_ = await EndpointRouter.shared.ensureReady()
		let host = EndpointRouter.currentHost
		guard let url = URL(string: "https://\(host)/api/site/config") else { return }
		var req = URLRequest(url: url, timeoutInterval: 8)
		req.setValue("application/json", forHTTPHeaderField: "Accept")
		req.setValue(EndpointRouter.referer, forHTTPHeaderField: "Referer")
		do {
			let (data, resp) = try await URLSession.shared.data(for: req)
			let code = (resp as? HTTPURLResponse)?.statusCode ?? 0
			guard (200..<300).contains(code),
			      let obj = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
			      let dataObj = obj["data"] as? [String: Any],
			      let webp = dataObj["webp"] as? [String: Any] else { return }
			var newBase: String?
			if let base = webp["base"] as? String {
				let trimmed = base.trimmingCharacters(in: .whitespacesAndNewlines)
				if trimmed.hasPrefix("http://") || trimmed.hasPrefix("https://") {
					newBase = trimmed
				}
			}
			var newHosts: [String] = []
			let rawHosts = webp["hosts"] as? [Any] ?? []
			for item in rawHosts {
				let hostName = normalizeHost(String(describing: item))
				if !hostName.isEmpty, !newHosts.contains(hostName) {
					newHosts.append(hostName)
				}
			}
			lock.lock()
			if let newBase { baseURLStorage = newBase }
			if !newHosts.isEmpty { hostsStorage = newHosts }
			lock.unlock()
			if let newBase {
				UserDefaults.standard.set(newBase, forKey: baseKey)
			}
			if !newHosts.isEmpty {
				UserDefaults.standard.set(newHosts.joined(separator: ","), forKey: hostsKey)
			}
		} catch {
			print("[cover] webp hosts \(error)")
		}
	}

	private static func swapHost(_ url: String, _ host: String) -> String? {
		guard var comp = URLComponents(string: url), comp.host != nil else { return nil }
		comp.host = host
		comp.scheme = "https"
		return comp.url?.absoluteString
	}

	private static func normalizeHost(_ raw: String) -> String {
		var s = raw.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
		if s.hasPrefix("https://") { s.removeFirst(8) }
		else if s.hasPrefix("http://") { s.removeFirst(7) }
		if let slash = s.firstIndex(of: "/") {
			s = String(s[..<slash])
		}
		return s.contains(".") ? s : ""
	}
}
