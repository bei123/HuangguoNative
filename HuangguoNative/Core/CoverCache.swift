import Foundation
import UIKit

/// 封面磁盘缓存：对齐 Android `cover-cache.uts`
/// - 160MB 预算、14 天过期
/// - 读盘时刷新修改时间，淘汰时优先丢掉旧文件
/// - 解码失败删掉坏文件
enum CoverDiskCache {
	static let budgetBytes = 160 * 1024 * 1024
	static let ttl: TimeInterval = 14 * 24 * 60 * 60

	private static let lock = NSLock()
	private static var writesSinceScan = 0
	private static var scanning = false
	private static var cleanupWork: DispatchWorkItem?

	static func coverDir() -> URL {
		let base = FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask).first
			?? URL(fileURLWithPath: NSTemporaryDirectory())
		return base.appendingPathComponent("hg_covers", isDirectory: true)
	}

	static func fileKey(for id: String) -> String {
		var h: UInt64 = 5381
		for b in id.utf8 {
			h = ((h << 5) &+ h) &+ UInt64(b)
		}
		return String(h, radix: 16)
	}

	static func cacheIdentity(_ url: String) -> String {
		if let q = url.firstIndex(of: "?") {
			return String(url[..<q])
		}
		return url
	}

	static func readImage(id: String) -> UIImage? {
		let dir = coverDir()
		let key = fileKey(for: id)
		for ext in ["jpg", "webp", "png", "gif"] {
			let path = dir.appendingPathComponent("hg_\(key).\(ext)")
			guard let data = try? Data(contentsOf: path) else { continue }
			if let ui = UIImage(data: data) {
				touch(path)
				return ui
			}
			invalidate(id: id)
			return nil
		}
		return nil
	}

	static func write(id: String, image: UIImage) {
		let dir = coverDir()
		try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
		let key = fileKey(for: id)
		let path: URL
		let data: Data?
		if let jpeg = image.jpegData(compressionQuality: 0.92) {
			path = dir.appendingPathComponent("hg_\(key).jpg")
			data = jpeg
		} else if let png = image.pngData() {
			path = dir.appendingPathComponent("hg_\(key).png")
			data = png
		} else {
			return
		}
		guard let data else { return }
		try? data.write(to: path, options: .atomic)
		noteWrite()
	}

	static func invalidate(id: String) {
		let dir = coverDir()
		let key = fileKey(for: id)
		for ext in ["jpg", "webp", "png", "gif"] {
			let path = dir.appendingPathComponent("hg_\(key).\(ext)")
			try? FileManager.default.removeItem(at: path)
		}
	}

	/// 空闲时再扫磁盘，避免和启动抢 IO
	static func scheduleCleanup(delay: TimeInterval = 12) {
		lock.lock()
		cleanupWork?.cancel()
		let work = DispatchWorkItem { prune() }
		cleanupWork = work
		lock.unlock()
		DispatchQueue.global(qos: .utility).asyncAfter(deadline: .now() + delay, execute: work)
	}

	static func thumbnail(from image: UIImage, maxPixel: CGFloat) -> UIImage {
		let longest = max(image.size.width, image.size.height) * image.scale
		guard maxPixel > 0, longest > maxPixel else { return image }
		let scale = maxPixel / longest
		let size = CGSize(
			width: max(1, floor(image.size.width * scale)),
			height: max(1, floor(image.size.height * scale))
		)
		let format = UIGraphicsImageRendererFormat.default()
		format.scale = 1
		format.opaque = false
		return UIGraphicsImageRenderer(size: size, format: format).image { _ in
			image.draw(in: CGRect(origin: .zero, size: size))
		}
	}

	static func previewPixelSize(for width: CGFloat) -> CGFloat {
		if width <= 96 { return 288 }
		if width <= 132 { return 396 }
		return 540
	}

	private static func touch(_ path: URL) {
		try? FileManager.default.setAttributes([.modificationDate: Date()], ofItemAtPath: path.path)
	}

	private static func noteWrite() {
		lock.lock()
		writesSinceScan += 1
		let shouldScan = writesSinceScan >= 32 && !scanning
		if shouldScan { writesSinceScan = 0 }
		lock.unlock()
		if shouldScan { scheduleCleanup(delay: 1) }
	}

	private static func prune() {
		lock.lock()
		if scanning {
			lock.unlock()
			return
		}
		scanning = true
		lock.unlock()
		defer {
			lock.lock()
			scanning = false
			lock.unlock()
		}

		let dir = coverDir()
		guard let files = try? FileManager.default.contentsOfDirectory(
			at: dir,
			includingPropertiesForKeys: [.contentModificationDateKey, .fileSizeKey],
			options: [.skipsHiddenFiles]
		) else { return }

		struct Entry {
			let url: URL
			let time: Date
			let bytes: Int
		}

		var entries: [Entry] = []
		for url in files {
			let name = url.lastPathComponent
			guard name.hasPrefix("hg_"),
				  ["jpg", "png", "webp", "gif"].contains(url.pathExtension.lowercased()) else { continue }
			let values = try? url.resourceValues(forKeys: [.contentModificationDateKey, .fileSizeKey])
			entries.append(Entry(
				url: url,
				time: values?.contentModificationDate ?? .distantPast,
				bytes: values?.fileSize ?? 0
			))
		}

		entries.sort { $0.time > $1.time }
		let cutoff = Date().addingTimeInterval(-ttl)
		var bytes = 0
		var drop: [URL] = []
		for entry in entries {
			bytes += entry.bytes
			if bytes > budgetBytes || entry.time < cutoff {
				drop.append(entry.url)
			}
		}

		var index = 0
		while index < drop.count {
			let end = min(index + 8, drop.count)
			for i in index..<end {
				try? FileManager.default.removeItem(at: drop[i])
			}
			index = end
		}
	}
}
