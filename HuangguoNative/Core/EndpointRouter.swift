import Foundation

struct EndpointLine: Identifiable, Sendable, Equatable {
	var id: String { host }
	let host: String
	/// 探测 RTT（毫秒）；`nil` 表示超时或不可用
	let latencyMs: Double?
	var isReachable: Bool { latencyMs != nil }
}

/// 多镜像域名测速：先经中转拉官方名单，再并行探测，选用最快可用地址。
/// 行为对齐 Android `common/http/endpoint-probe.uts` + `config.uts`。
actor EndpointRouter {
	static let shared = EndpointRouter()

	/// 线路名单中转（优先）；主站常被墙，不直连 go-home
	static let routeRelays: [String] = [
		"https://relay.2000gallery.art/routes",
		"https://hg-gohome-relay.zhibei66.workers.dev/routes",
	]

	/// 中转名单拉不到时的测速兜底（与 Android `HG_ENDPOINTS` 一致）
	static let fallbackHosts: [String] = [
		"d2prlw64zv3q3a.cloudfront.net",
		"d2f1636icqru0f.cloudfront.net",
		"huangguoai.com",
	]

	/// 兼容旧调用方；实际探测名单以中转 + 兜底为准
	static var candidates: [String] { fallbackHosts }

	/// CDN / Edge 请求统一 Referer（与 Android `HG_REFERER` 一致）
	nonisolated static let siteReferer = "https://huangguoai.com/"

	private static let hostKey = "hg_edge_host"
	private static let probedAtKey = "hg_edge_host_probed_at"
	private static let remoteEpKey = "hg_gohome_endpoints"
	private static let remoteEpAtKey = "hg_gohome_endpoints_at"

	/// 探测结果缓存：30 分钟
	private static let probeCacheTTL: TimeInterval = 30 * 60
	/// 官方名单缓存：6 小时
	private static let remoteListTTL: TimeInterval = 6 * 60 * 60
	private static let probeTimeout: TimeInterval = 4.5
	private static let goHomeTimeout: TimeInterval = 2.8
	private static let defaultHost = "huangguoai.com"

	private var host: String
	private var probedAt: Date?
	private var probing: Task<String, Never>?
	private var lastLines: [EndpointLine] = []
	private var remoteHosts: [String] = []
	/// 首条可用线路已选出（可先放行业务，测速仍可继续）
	private var earlyReady = false
	/// 业务已开始用线：禁止探测中途再切 host / 清 session
	private var lineLockedForContent = false

	nonisolated static var currentHost: String { HostCache.shared.host }
	nonisolated static var baseURL: String { "https://\(currentHost)" }
	nonisolated static var referer: String { siteReferer }

	init() {
		let saved = UserDefaults.standard.string(forKey: Self.hostKey) ?? Self.defaultHost
		let normalized = Self.normalizeHost(saved)
		host = normalized.isEmpty ? Self.defaultHost : normalized
		HostCache.shared.host = host
		if let ts = UserDefaults.standard.object(forKey: Self.probedAtKey) as? Date {
			probedAt = ts
		}
		remoteHosts = Self.loadRemoteHostsFromDefaults()
	}

	func currentBaseURL() -> String { "https://\(host)" }

	func currentHostName() -> String { host }

	func cachedLines() -> [EndpointLine] { lastLines }

	/// 启动或请求前调用；有缓存且未过期则跳过；否则等首条可用（不必等全部测完）
	@discardableResult
	func ensureReady(force: Bool = false) async -> String {
		if !force, isProbeCacheFresh() {
			earlyReady = true
			lineLockedForContent = true
			return host
		}
		if !force, earlyReady {
			lineLockedForContent = true
			return host
		}

		let task: Task<String, Never>
		if let probing {
			task = probing
		} else {
			task = Task { await self.probeAll(selectBest: true) }
			probing = task
		}

		// 与 Android ensureEndpointReady 一致：轮询等到 early / done
		let deadline = Date().addingTimeInterval(Self.probeTimeout + 4)
		while Date() < deadline {
			if earlyReady || isProbeCacheFresh() {
				lineLockedForContent = true
				return host
			}
			try? await Task.sleep(nanoseconds: 40_000_000)
		}

		let winner = await task.value
		lineLockedForContent = true
		return winner
	}

	/// 连续失败时可强制换线
	func invalidateAndReprobe() async -> String {
		probedAt = nil
		earlyReady = false
		lineLockedForContent = false
		return await ensureReady(force: true)
	}

	/// 测速全部线路；`selectBest` 为真时自动切到最快可用（业务未锁定时）
	/// - Parameter unlockLine: 用户主动「测速并选用最快」时解开内容锁
	@discardableResult
	func probeAll(selectBest: Bool, unlockLine: Bool = false) async -> String {
		if unlockLine {
			lineLockedForContent = false
		}
		_ = await refreshRemoteEndpoints(force: false)
		let hosts = collectProbeTargets()
		print("[endpoint] probing \(hosts.count) hosts…")

		var bestHost = host
		var bestMs = Double.greatestFiniteMagnitude
		var anyOk = false
		var earlyApplied = false
		var collected: [EndpointLine] = []

		await withTaskGroup(of: EndpointLine.self) { group in
			for h in hosts {
				group.addTask { await Self.measure(host: h) }
			}
			for await item in group {
				collected.append(item)
				if let ms = item.latencyMs, ms < bestMs {
					bestMs = ms
					bestHost = item.host
					anyOk = true
					if selectBest {
						if !earlyApplied {
							earlyApplied = true
							await applyHost(bestHost, clearSessionIfChanged: true, respectLock: true)
							earlyReady = true
							print("[endpoint] early \(bestHost) (\(Int(bestMs))ms)")
						} else {
							await applyHost(bestHost, clearSessionIfChanged: true, respectLock: true)
						}
					}
				}
			}
		}

		lastLines = Self.sortLines(collected)

		if selectBest {
			if anyOk {
				if lineLockedForContent {
					print("[endpoint] locked keep \(host) (best was \(bestHost) \(Int(bestMs))ms)")
				} else {
					await applyHost(bestHost, clearSessionIfChanged: true, respectLock: false)
					print("[endpoint] selected \(bestHost) (\(Int(bestMs))ms)")
				}
			} else {
				print("[endpoint] all failed, keep \(host)")
				probedAt = Date()
				persist()
			}
			earlyReady = true
		} else {
			// 仅测速、不改线（我的页「重新测速」）
			probedAt = Date()
			persist()
		}

		let summary = lastLines
			.map { line in
				if let ms = line.latencyMs {
					return "\(line.host)=\(String(format: "%.0f", ms))ms"
				}
				return "\(line.host)=fail"
			}
			.joined(separator: ", ")
		print("[endpoint] current=\(host) [\(summary)]")
		probing = nil
		return host
	}

	/// 强制刷新名单并测速（不自动改当前线路）
	@discardableResult
	func measureAll() async -> [EndpointLine] {
		_ = await refreshRemoteEndpoints(force: true)
		_ = await probeAll(selectBest: false)
		return lastLines
	}

	/// 用户手动切换线路
	func selectHost(_ newHost: String) async {
		let normalized = Self.normalizeHost(newHost)
		guard !normalized.isEmpty else { return }
		lineLockedForContent = false
		await applyHost(normalized, clearSessionIfChanged: true, respectLock: false)
		earlyReady = true
		lineLockedForContent = true
	}

	// MARK: - Remote list

	private func refreshRemoteEndpoints(force: Bool) async -> [String] {
		if !force, isRemoteCacheFresh(), !remoteHosts.isEmpty {
			return remoteHosts
		}
		if !force, isRemoteCacheFresh() {
			let cached = Self.loadRemoteHostsFromDefaults()
			if !cached.isEmpty {
				remoteHosts = cached
				return cached
			}
		}

		for seed in Self.routeRelays {
			let url = Self.resolveGoHomeURL(seed)
			guard !url.isEmpty else { continue }
			let got = await Self.fetchGoHomeHosts(from: url)
			if !got.isEmpty {
				print("[endpoint] routes \(got.count) from \(url)")
				remoteHosts = got
				Self.saveRemoteHostsToDefaults(got)
				return got
			}
		}
		print("[endpoint] relay miss, use cache")
		let cached = Self.loadRemoteHostsFromDefaults()
		remoteHosts = cached
		return cached
	}

	private func collectProbeTargets() -> [String] {
		var out: [String] = []
		func push(_ h: String) {
			let n = Self.normalizeHost(h)
			guard !n.isEmpty, !out.contains(n) else { return }
			out.append(n)
		}
		for h in remoteHosts { push(h) }
		if out.isEmpty {
			for h in Self.loadRemoteHostsFromDefaults() { push(h) }
		}
		if out.isEmpty {
			for h in Self.fallbackHosts { push(h) }
		}
		return out
	}

	private func isProbeCacheFresh() -> Bool {
		guard let probedAt else { return false }
		return Date().timeIntervalSince(probedAt) < Self.probeCacheTTL
	}

	private func isRemoteCacheFresh() -> Bool {
		guard let ts = UserDefaults.standard.object(forKey: Self.remoteEpAtKey) as? Date else {
			return false
		}
		return Date().timeIntervalSince(ts) < Self.remoteListTTL
	}

	private func applyHost(_ newHost: String, clearSessionIfChanged: Bool, respectLock: Bool) async {
		if respectLock, lineLockedForContent {
			return
		}
		let normalized = Self.normalizeHost(newHost)
		guard !normalized.isEmpty else { return }
		let changed = normalized != host
		host = normalized
		probedAt = Date()
		HostCache.shared.host = host
		persist()
		if changed, clearSessionIfChanged {
			await EdgeClient.shared.clearSessions()
		}
	}

	private func persist() {
		Self.writeDefaults(host: host, probedAt: probedAt)
	}

	nonisolated private static func writeDefaults(host: String, probedAt: Date?) {
		UserDefaults.standard.set(host, forKey: hostKey)
		if let probedAt {
			UserDefaults.standard.set(probedAt, forKey: probedAtKey)
		} else {
			UserDefaults.standard.removeObject(forKey: probedAtKey)
		}
	}

	nonisolated private static func loadRemoteHostsFromDefaults() -> [String] {
		guard let raw = UserDefaults.standard.string(forKey: remoteEpKey), !raw.isEmpty else {
			return []
		}
		var out: [String] = []
		for part in raw.split(separator: ",") {
			let h = normalizeHost(String(part))
			if !h.isEmpty, !out.contains(h) { out.append(h) }
		}
		return out
	}

	nonisolated private static func saveRemoteHostsToDefaults(_ hosts: [String]) {
		UserDefaults.standard.set(hosts.joined(separator: ","), forKey: remoteEpKey)
		UserDefaults.standard.set(Date(), forKey: remoteEpAtKey)
	}

	nonisolated static func normalizeHost(_ raw: String) -> String {
		var s = raw.trimmingCharacters(in: .whitespacesAndNewlines)
		if s.hasPrefix("https://") {
			s = String(s.dropFirst(8))
		} else if s.hasPrefix("http://") {
			s = String(s.dropFirst(7))
		}
		if let slash = s.firstIndex(of: "/") {
			s = String(s[..<slash])
		}
		while s.hasSuffix("/") { s.removeLast() }
		return s.lowercased()
	}

	nonisolated private static func resolveGoHomeURL(_ seed: String) -> String {
		let s = seed.trimmingCharacters(in: .whitespacesAndNewlines)
		guard !s.isEmpty else { return "" }
		let lower = s.lowercased()
		if lower.contains("/go-home") || lower.contains("/api/site/go-home") || lower.contains("/routes") {
			return s
		}
		var base = s
		while base.hasSuffix("/") { base.removeLast() }
		return base + "/api/site/go-home"
	}

	/// 发布页/中转页不当 API 探测候选
	nonisolated private static func isPublishPageHost(_ host: String, label: String, note: String) -> Bool {
		let text = label + note
		if text.contains("发布页") || text.contains("中转页") { return true }
		if host.hasSuffix(".pages.dev") { return true }
		if host == "huangguoai.ai" || host == "www.huangguoai.ai" { return true }
		if host.hasPrefix("hgai"), host.contains(".com") { return true }
		return false
	}

	nonisolated private static func fetchGoHomeHosts(from urlString: String) async -> [String] {
		guard let url = URL(string: urlString) else { return [] }
		var req = URLRequest(url: url, timeoutInterval: goHomeTimeout)
		req.httpMethod = "GET"
		req.setValue("application/json", forHTTPHeaderField: "Accept")
		req.setValue(siteReferer, forHTTPHeaderField: "Referer")
		do {
			let (data, resp) = try await URLSession.shared.data(for: req)
			let code = (resp as? HTTPURLResponse)?.statusCode ?? 0
			guard (200..<300).contains(code) else { return [] }
			let raw = String(data: data, encoding: .utf8) ?? ""
			if urlString.lowercased().contains("/routes") {
				let slim = parseRelayRoutesOnly(raw)
				if !slim.isEmpty { return slim }
			}
			return parseGoHomeBases(raw)
		} catch {
			return []
		}
	}

	nonisolated private static func parseRelayRoutesOnly(_ raw: String) -> [String] {
		guard let data = raw.data(using: .utf8),
		      let obj = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
		      let arr = obj["endpoints"] as? [Any]
		else { return [] }
		var out: [String] = []
		for v in arr {
			if let s = v as? String {
				let h = normalizeHost(s)
				if !h.isEmpty, !out.contains(h) { out.append(h) }
			}
		}
		return out
	}

	nonisolated private static func parseGoHomeBases(_ raw: String) -> [String] {
		guard let data = raw.data(using: .utf8),
		      let obj = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
		      let payload = obj["data"] as? [String: Any]
		else { return [] }
		var out: [String] = []
		for key in ["routes", "permanent"] {
			guard let list = payload[key] as? [[String: Any]] else { continue }
			for it in list {
				let domain = (it["domain"] as? String) ?? ""
				let url = (it["url"] as? String) ?? ""
				let rawDom = !domain.isEmpty ? domain : url
				let h = normalizeHost(rawDom)
				guard !h.isEmpty else { continue }
				let label = (it["label"] as? String) ?? ""
				let note = (it["note"] as? String) ?? ""
				if isPublishPageHost(h, label: label, note: note) { continue }
				if !out.contains(h) { out.append(h) }
			}
		}
		return out
	}

	nonisolated private static func sortLines(_ lines: [EndpointLine]) -> [EndpointLine] {
		lines.sorted { a, b in
			switch (a.latencyMs, b.latencyMs) {
			case let (x?, y?): return x < y
			case (_?, nil): return true
			case (nil, _?): return false
			case (nil, nil): return a.host < b.host
			}
		}
	}

	/// 对 `/api/site/config` 做 GET，确认是真实 API JSON（对齐 Android probeOne）
	nonisolated private static func measure(host: String) async -> EndpointLine {
		guard let url = URL(string: "https://\(host)/api/site/config") else {
			return EndpointLine(host: host, latencyMs: nil)
		}
		var req = URLRequest(url: url, timeoutInterval: probeTimeout)
		req.httpMethod = "GET"
		req.setValue("application/json", forHTTPHeaderField: "Accept")
		req.setValue(siteReferer, forHTTPHeaderField: "Referer")

		let start = CFAbsoluteTimeGetCurrent()
		do {
			let (data, resp) = try await URLSession.shared.data(for: req)
			let ms = (CFAbsoluteTimeGetCurrent() - start) * 1000
			let code = (resp as? HTTPURLResponse)?.statusCode ?? 0
			guard (200..<300).contains(code), isApiConfigBody(data) else {
				return EndpointLine(host: host, latencyMs: nil)
			}
			return EndpointLine(host: host, latencyMs: ms)
		} catch {
			return EndpointLine(host: host, latencyMs: nil)
		}
	}

	nonisolated private static func isApiConfigBody(_ data: Data) -> Bool {
		guard let obj = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else {
			// 有些网关返回字符串 JSON
			guard let text = String(data: data, encoding: .utf8)?.trimmingCharacters(in: .whitespacesAndNewlines),
			      text.hasPrefix("{"),
			      let d = text.data(using: .utf8),
			      let parsed = try? JSONSerialization.jsonObject(with: d) as? [String: Any]
			else { return false }
			return parsed["data"] != nil || parsed["status"] != nil
		}
		return obj["data"] != nil || obj["status"] != nil
	}
}

/// 跨线程同步读当前域名（封面 Referer 等）
private final class HostCache: @unchecked Sendable {
	static let shared = HostCache()
	private let lock = NSLock()
	private var _host: String
	var host: String {
		get { lock.lock(); defer { lock.unlock() }; return _host }
		set { lock.lock(); _host = newValue; lock.unlock() }
	}
	private init() {
		let saved = UserDefaults.standard.string(forKey: "hg_edge_host") ?? "huangguoai.com"
		let n = EndpointRouter.normalizeHost(saved)
		_host = n.isEmpty ? "huangguoai.com" : n
	}
}
