import SwiftUI
import UIKit

/// CDN 封面：AES-128-CBC 解密后再显示（对齐文档第 4 节）
struct HGCoverImage: View {
	let url: String
	var cornerRadius: CGFloat = 10
	var contentMode: ContentMode = .fill
	/// 小卡片优先用缩略图；0 表示按原图显示。对齐 Android `hg-cover` 的 previewWidth。
	var previewWidth: CGFloat = 0

	@State private var image: UIImage?
	@State private var failed = false
	@State private var loading = false

	var body: some View {
		ZStack {
			RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
				.fill(contentMode == .fit ? Color.black : HGTheme.surface)
			if let image {
				Image(uiImage: image)
					.resizable()
					.aspectRatio(contentMode: contentMode)
			} else if failed {
				Image(systemName: "photo")
					.foregroundStyle(HGTheme.textMuted)
			} else {
				ProgressView()
					.tint(HGTheme.accent)
					.scaleEffect(0.8)
			}
		}
		.clipShape(RoundedRectangle(cornerRadius: cornerRadius, style: .continuous))
		.task(id: url) { await load() }
	}

	private func load() async {
		failed = false
		guard !url.isEmpty else {
			image = nil
			failed = true
			return
		}
		// 内存 / 磁盘命中立刻出图，避免占位闪烁
		if let cached = ImageCache.shared.peek(url: url, previewWidth: previewWidth) {
			image = cached
			return
		}
		loading = true
		defer { loading = false }
		if let ui = await ImageCache.shared.loadDecrypted(url: url, previewWidth: previewWidth) {
			image = ui
			failed = false
		} else {
			if image == nil { failed = true }
		}
	}
}

/// 图文详情用：按真实宽高比排布。
struct HGAdaptiveCoverImage: View {
	let url: String
	var cornerRadius: CGFloat = 12
	var portraitMaxHeight: CGFloat = 560
	var landscapeMaxHeight: CGFloat = 280

	@State private var image: UIImage?
	@State private var failed = false

	private var aspect: CGFloat {
		guard let size = image?.size, size.height > 0 else { return 16.0 / 9.0 }
		return size.width / size.height
	}

	private var isPortrait: Bool { aspect < 0.95 }

	private var heightCap: CGFloat {
		isPortrait ? portraitMaxHeight : landscapeMaxHeight
	}

	var body: some View {
		ZStack {
			RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
				.fill(HGTheme.surface)
			if let image {
				Image(uiImage: image)
					.resizable()
					.aspectRatio(aspect, contentMode: .fit)
			} else if failed {
				Image(systemName: "photo")
					.foregroundStyle(HGTheme.textMuted)
			} else {
				ProgressView()
					.tint(HGTheme.accent)
					.scaleEffect(0.8)
			}
		}
		.aspectRatio(failed && image == nil ? 16.0 / 9.0 : aspect, contentMode: .fit)
		.frame(maxWidth: .infinity)
		.frame(maxHeight: image == nil ? 168 : heightCap)
		.clipShape(RoundedRectangle(cornerRadius: cornerRadius, style: .continuous))
		.animation(.easeOut(duration: 0.2), value: aspect)
		.task(id: url) { await load() }
		.accessibilityHidden(image == nil && !failed)
	}

	private func load() async {
		failed = false
		if let cached = ImageCache.shared.peek(url: url) {
			image = cached
			return
		}
		if let ui = await ImageCache.shared.loadDecrypted(url: url) {
			image = ui
		} else {
			failed = true
		}
	}
}

enum ImageDecrypt {
	static func decrypt(_ raw: Data) throws -> Data {
		try DxCrypto.decryptImageData(raw)
	}
}

/// 线程安全内存箱（NSCache 本身线程安全；供同步 peek 使用）
private final class CoverMemBox: @unchecked Sendable {
	let cache = NSCache<NSString, UIImage>()
	init() {
		cache.countLimit = 256
		cache.totalCostLimit = 64 * 1024 * 1024
	}
}

/// 封面缓存 / 限流：对齐 Android `common/crypto/image.uts`
/// - 缓存键去掉 `?auth_key=`，避免同图反复下解密
/// - 内存 + 磁盘；同时下载解密最多 3 路
/// - 同 URL 合并 inflight（actor，无 NSLock）
actor ImageCache {
	static let shared = ImageCache()
	private static let mem = CoverMemBox()

	private var inflight: [String: Task<UIImage?, Never>] = [:]
	private var active = 0
	private var waiters: [CheckedContinuation<Void, Never>] = []
	private let maxParallel = 3
	private let session: URLSession

	private init() {
		let cfg = URLSessionConfiguration.default
		cfg.timeoutIntervalForRequest = 8
		cfg.timeoutIntervalForResource = 12
		cfg.httpMaximumConnectionsPerHost = 4
		cfg.requestCachePolicy = .reloadIgnoringLocalCacheData
		session = URLSession(configuration: cfg)
	}

	/// 同步读内存 / 磁盘，首帧立刻展示
	nonisolated func peek(url: String, previewWidth: CGFloat = 0) -> UIImage? {
		let id = Self.cacheIdentity(url)
		if previewWidth > 0, previewWidth <= 180,
		   let thumb = Self.previewMem.object(forKey: Self.previewKey(id: id, width: previewWidth) as NSString) {
			return thumb
		}
		if let m = Self.mem.cache.object(forKey: id as NSString) {
			return Self.displayImage(m, previewWidth: previewWidth, id: id)
		}
		if let disk = CoverDiskCache.readImage(id: id) {
			Self.mem.cache.setObject(disk, forKey: id as NSString, cost: disk.hgApproxCost)
			return Self.displayImage(disk, previewWidth: previewWidth, id: id)
		}
		return nil
	}

	func loadDecrypted(url: String, previewWidth: CGFloat = 0) async -> UIImage? {
		guard !url.isEmpty, URL(string: url) != nil else { return nil }
		let id = Self.cacheIdentity(url)
		if let hit = peek(url: url, previewWidth: previewWidth) { return hit }

		if let existing = inflight[id] {
			let full = await existing.value
			guard let full else { return nil }
			return Self.displayImage(full, previewWidth: previewWidth, id: id)
		}
		let task = Task { await self.fetchDecryptStore(url: url, id: id) }
		inflight[id] = task
		let img = await task.value
		inflight[id] = nil
		guard let img else { return nil }
		return Self.displayImage(img, previewWidth: previewWidth, id: id)
	}

	private func fetchDecryptStore(url: String, id: String) async -> UIImage? {
		await acquireSlot()
		defer { releaseSlot() }
		if let m = Self.mem.cache.object(forKey: id as NSString) { return m }
		if let disk = CoverDiskCache.readImage(id: id) {
			Self.mem.cache.setObject(disk, forKey: id as NSString, cost: disk.hgApproxCost)
			return disk
		}
		await CoverCDN.refresh()
		for candidate in CoverCDN.candidates(for: url) {
			if let img = await downloadAndDecrypt(url: candidate) {
				Self.mem.cache.setObject(img, forKey: id as NSString, cost: img.hgApproxCost)
				CoverDiskCache.write(id: id, image: img)
				return img
			}
		}
		return nil
	}

	private func downloadAndDecrypt(url: String) async -> UIImage? {
		guard let u = URL(string: url) else { return nil }
		// 单主机别拖太久，留给备用域名重试
		var req = URLRequest(url: u, timeoutInterval: 8)
		req.setValue(EndpointRouter.referer, forHTTPHeaderField: "Referer")
		req.setValue("HuangguoNative/1.0", forHTTPHeaderField: "User-Agent")
		req.setValue("*/*", forHTTPHeaderField: "Accept")
		do {
			let (data, resp) = try await session.data(for: req)
			let code = (resp as? HTTPURLResponse)?.statusCode ?? 0
			guard (200..<300).contains(code), data.count >= 16 else { return nil }
			let plain = try await Task.detached(priority: .utility) {
				try ImageDecrypt.decrypt(data)
			}.value
			return UIImage(data: plain)
		} catch {
			return nil
		}
	}

	private func acquireSlot() async {
		if active < maxParallel {
			active += 1
			return
		}
		await withCheckedContinuation { (cont: CheckedContinuation<Void, Never>) in
			waiters.append(cont)
		}
	}

	private func releaseSlot() {
		if !waiters.isEmpty {
			let next = waiters.removeFirst()
			next.resume()
			return
		}
		active = max(0, active - 1)
	}

	/// CDN 常带 ?auth_key= 时效签名；键去掉 query
	nonisolated static func cacheIdentity(_ url: String) -> String {
		CoverDiskCache.cacheIdentity(url)
	}

	nonisolated private static let previewMem: NSCache<NSString, UIImage> = {
		let cache = NSCache<NSString, UIImage>()
		cache.countLimit = 48
		cache.totalCostLimit = 16 * 1024 * 1024
		return cache
	}()

	nonisolated private static func previewKey(id: String, width: CGFloat) -> String {
		"\(id)#\(Int(CoverDiskCache.previewPixelSize(for: width)))"
	}

	nonisolated private static func displayImage(_ image: UIImage, previewWidth: CGFloat, id: String) -> UIImage {
		guard previewWidth > 0, previewWidth <= 180 else { return image }
		let key = previewKey(id: id, width: previewWidth)
		if let hit = previewMem.object(forKey: key as NSString) { return hit }
		let thumb = CoverDiskCache.thumbnail(from: image, maxPixel: CoverDiskCache.previewPixelSize(for: previewWidth))
		previewMem.setObject(thumb, forKey: key as NSString, cost: thumb.hgApproxCost)
		return thumb
	}
}

extension UIImage {
	var hgApproxCost: Int {
		let w = Int(size.width * scale)
		let h = Int(size.height * scale)
		return max(w * h * 4, 1)
	}
}
