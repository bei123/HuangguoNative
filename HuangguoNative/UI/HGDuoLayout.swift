import SwiftUI

/// Duo / Size Class 布局约定
/// 对齐：HIG「针对 iPhone Duo 设计」· Preparing for Duo · Tech Talks 111461/111462/111463
enum HGLayout {
	/// 页面水平边距：compact 16 / regular 24
	static func pageInset(_ horizontal: UserInterfaceSizeClass?) -> CGFloat {
		horizontal == .regular ? 24 : 16
	}

	/// 横滑海报卡宽度
	static func posterStripWidth(_ horizontal: UserInterfaceSizeClass?) -> CGFloat {
		horizontal == .regular ? 140 : 120
	}

	/// 专题横滑封面宽（约 16:9）
	static func topicStripWidth(_ horizontal: UserInterfaceSizeClass?) -> CGFloat {
		horizontal == .regular ? 220 : 168
	}

	/// 列表缩略图宽（专题行 / 图文行）
	static func listThumbWidth(_ horizontal: UserInterfaceSizeClass?) -> CGFloat {
		horizontal == .regular ? 148 : 128
	}

	static func bannerMaxHeight(_ horizontal: UserInterfaceSizeClass?) -> CGFloat {
		horizontal == .regular ? 280 : 220
	}

	/// 详情是否用双栏：regular 且宽于高（或足够宽），避免写死机型尺寸
	static func detailUsesSplit(horizontal: UserInterfaceSizeClass?, width: CGFloat, height: CGFloat) -> Bool {
		guard horizontal == .regular else { return false }
		return width >= max(640, height * 0.92)
	}

	/// 网格可用宽度：扣掉折缝（含 inactive，半折/全开都倾向偶数列）
	static func usableGridWidth(in proxy: GeometryProxy) -> CGFloat {
		let fold = divisionWidthIncludingInactive(in: proxy)
		return max(proxy.size.width - fold, 1)
	}

	static func posterColumnCount(width: CGFloat, minCell: CGFloat = 108, spacing: CGFloat = 10) -> Int {
		let usable = max(width, minCell)
		let raw = max(2, Int(floor((usable + spacing) / (minCell + spacing))))
		if raw <= 2 { return 2 }
		return raw % 2 == 0 ? raw : raw - 1
	}

	static func posterColumns(width: CGFloat, minCell: CGFloat = 108, spacing: CGFloat = 10) -> [GridItem] {
		let n = posterColumnCount(width: width, minCell: minCell, spacing: spacing)
		return Array(repeating: GridItem(.flexible(), spacing: spacing, alignment: .top), count: n)
	}

	static func episodeColumns(width: CGFloat, minCell: CGFloat = 52, spacing: CGFloat = 8) -> [GridItem] {
		let usable = max(width, minCell)
		let raw = max(2, Int(floor((usable + spacing) / (minCell + spacing))))
		let n = raw <= 2 ? 2 : (raw % 2 == 0 ? raw : raw - 1)
		return Array(repeating: GridItem(.flexible(), spacing: spacing), count: n)
	}

	/// 无 GeometryProxy 时：有折缝信息用偶数列；否则 adaptive
	static func posterGrid(in proxy: GeometryProxy) -> [GridItem] {
		if divisionWidthIncludingInactive(in: proxy) > 0 {
			return posterColumns(width: usableGridWidth(in: proxy) - pageInset(.compact) * 2)
		}
		return adaptivePosterGrid
	}

	static func episodeGrid(in proxy: GeometryProxy) -> [GridItem] {
		if divisionWidthIncludingInactive(in: proxy) > 0 {
			return episodeColumns(width: usableGridWidth(in: proxy) - pageInset(.compact) * 2)
		}
		return adaptiveEpisodeGrid
	}

	static var adaptivePosterGrid: [GridItem] {
		[GridItem(.adaptive(minimum: 108, maximum: 220), spacing: 10, alignment: .top)]
	}

	static var adaptiveEpisodeGrid: [GridItem] {
		[GridItem(.adaptive(minimum: 52, maximum: 72), spacing: 8)]
	}

	/// 详情播放器高度：16:9 理想值，封顶避免宽屏过扁
	static func detailPlayerHeight(width: CGFloat, containerHeight: CGFloat, split: Bool) -> CGFloat {
		let ideal = width * 9.0 / 16.0
		let ratio = split ? 0.85 : 0.42
		let cap = max(containerHeight * ratio, 180)
		return min(max(ideal, 180), cap)
	}

	/// 遮挡区下方需要的额外 top inset（iOS 27.1+ ReservedRegion）
	static func occlusionTopInset(in proxy: GeometryProxy) -> CGFloat {
		#if !HG_NO_LIQUID_GLASS
		if #available(iOS 27.1, *) {
			let barProbe = CGRect(x: 0, y: 0, width: proxy.size.width, height: 80)
			let maxY = proxy.reservedRegions(kind: .occlusion)
				.filter { $0.frame.intersects(barProbe) }
				.map(\.frame.maxY)
				.max() ?? 0
			return max(0, maxY)
		}
		#endif
		return 0
	}

	/// 折缝水平中心（无则 nil）
	static func divisionCenterX(in proxy: GeometryProxy) -> CGFloat? {
		#if !HG_NO_LIQUID_GLASS
		if #available(iOS 27.1, *) {
			guard let fold = proxy.reservedRegions(kind: .division).first else { return nil }
			return fold.frame.midX
		}
		#endif
		return nil
	}

	/// 活跃折缝宽度（半折时避开中缝）
	static func activeDivisionWidth(in proxy: GeometryProxy) -> CGFloat {
		#if !HG_NO_LIQUID_GLASS
		if #available(iOS 27.1, *) {
			return proxy.reservedRegions(kind: .division)
				.filter(\.isActive)
				.map(\.frame.width)
				.max() ?? 0
		}
		#endif
		return 0
	}

	/// 含 inactive 的折缝宽（全开仍可据此偏好偶数列）
	static func divisionWidthIncludingInactive(in proxy: GeometryProxy) -> CGFloat {
		#if !HG_NO_LIQUID_GLASS
		if #available(iOS 27.1, *) {
			return proxy.reservedRegions(kind: .division, options: .includeInactive)
				.map(\.frame.width)
				.max() ?? 0
		}
		#endif
		return 0
	}

	/// Vertical controls：自定义操作轨是否放在 trailing。
	static func preferTrailingActionRail(toolbarVerticalEdge: HorizontalEdge?) -> Bool {
		toolbarVerticalEdge != .trailing
	}

	/// 非对称边距：独立处理左右安全区（Preparing for Duo）
	static func asymmetricInsets(
		base: CGFloat,
		safeLeading: CGFloat,
		safeTrailing: CGFloat,
		toolbarVerticalEdge: HorizontalEdge? = nil
	) -> (leading: CGFloat, trailing: CGFloat) {
		var leading = max(base, safeLeading)
		var trailing = max(base, safeTrailing)
		switch toolbarVerticalEdge {
		case .trailing:
			trailing = max(trailing, safeTrailing + 8)
		case .leading:
			leading = max(leading, safeLeading + 8)
		case .none:
			break
		}
		return (leading, trailing)
	}

	/// 操作轨一侧需要为竖栏 / 安全区留出的 inset
	static func actionRailInset(
		toolbarVerticalEdge: HorizontalEdge?,
		safeLeading: CGFloat,
		safeTrailing: CGFloat,
		base: CGFloat = 16
	) -> (leading: CGFloat, trailing: CGFloat) {
		asymmetricInsets(
			base: base,
			safeLeading: safeLeading,
			safeTrailing: safeTrailing,
			toolbarVerticalEdge: toolbarVerticalEdge
		)
	}

	/// 刷剧半折时 HUD 收纳位置（对齐 Overlay Arrangement：控件与画面分侧）
	enum FoldChromePlacement: Equatable {
		/// 平铺：控件叠在画面上
		case overlay
		/// 书本折（竖折缝）：控件落在 trailing / leading 半屏
		case side(HorizontalEdge, paneWidth: CGFloat)
		/// 帐篷折（横折缝）：控件落在下半屏
		case bottom(paneHeight: CGFloat)

		var isFolded: Bool {
			if case .overlay = self { return false }
			return true
		}
	}

	/// - Parameter toolbarVerticalEdge: 系统竖栏边；竖屏半折时 HUD 放对侧，避免挡点赞/评论
	static func foldChromePlacement(
		in proxy: GeometryProxy,
		toolbarVerticalEdge: HorizontalEdge? = nil
	) -> FoldChromePlacement {
		#if !HG_NO_LIQUID_GLASS
		if #available(iOS 27.1, *) {
			let folds = proxy.reservedRegions(kind: .division).filter(\.isActive)
			guard let fold = folds.max(by: {
				($0.frame.width * $0.frame.height) < ($1.frame.width * $1.frame.height)
			}) else {
				return .overlay
			}
			let f = fold.frame
			let size = proxy.size
			// 竖向折缝（书本 / 竖屏半折）：左右分屏
			if f.width + 8 < f.height, f.width > 2 {
				let trailing = max(0, size.width - f.maxX)
				let leading = max(0, f.minX)
				// 竖栏多在 trailing：HUD 优先 leading，避免导航挡住操作键
				let barOnTrailing = toolbarVerticalEdge == .trailing
					|| proxy.safeAreaInsets.trailing > proxy.safeAreaInsets.leading + 16
				let barOnLeading = toolbarVerticalEdge == .leading
					|| proxy.safeAreaInsets.leading > proxy.safeAreaInsets.trailing + 16
				if barOnTrailing {
					return .side(.leading, paneWidth: max(leading, 140))
				}
				if barOnLeading {
					return .side(.trailing, paneWidth: max(trailing, 140))
				}
				if trailing >= leading {
					return .side(.trailing, paneWidth: max(trailing, 140))
				}
				return .side(.leading, paneWidth: max(leading, 140))
			}
			// 横向折缝（帐篷）：上下分屏，控件在下（primary）
			if f.height + 8 < f.width, f.height > 2 {
				let bottom = max(0, size.height - f.maxY)
				return .bottom(paneHeight: max(bottom, 180))
			}
		}
		#endif
		return .overlay
	}
}

private struct HGPageInsetKey: EnvironmentKey {
	static let defaultValue: CGFloat = 16
}

private struct HGPosterStripWidthKey: EnvironmentKey {
	static let defaultValue: CGFloat = 120
}

extension EnvironmentValues {
	var hgPageInset: CGFloat {
		get { self[HGPageInsetKey.self] }
		set { self[HGPageInsetKey.self] = newValue }
	}

	var hgPosterStripWidth: CGFloat {
		get { self[HGPosterStripWidthKey.self] }
		set { self[HGPosterStripWidthKey.self] = newValue }
	}
}

extension View {
	/// 注入 Duo / size-class 页面边距与横滑海报宽度
	func hgSizeClassLayout() -> some View {
		modifier(HGSizeClassLayoutModifier())
	}

	func hgPagePadding() -> some View {
		modifier(HGPagePaddingModifier())
	}

	/// 主视觉延伸到竖栏下方（iOS 26+；CI 旧 SDK 跳过）
	@ViewBuilder
	func hgBackgroundExtension() -> some View {
		#if !HG_NO_LIQUID_GLASS
		if #available(iOS 26.0, *) {
			self.backgroundExtensionEffect()
		} else {
			self
		}
		#else
		self
		#endif
	}
}

private struct HGSizeClassLayoutModifier: ViewModifier {
	@Environment(\.horizontalSizeClass) private var hSize

	func body(content: Content) -> some View {
		content
			.environment(\.hgPageInset, HGLayout.pageInset(hSize))
			.environment(\.hgPosterStripWidth, HGLayout.posterStripWidth(hSize))
	}
}

private struct HGPagePaddingModifier: ViewModifier {
	@Environment(\.hgPageInset) private var inset

	func body(content: Content) -> some View {
		content.padding(.horizontal, inset)
	}
}

/// Duo：评论等 sheet 用 automatic placement，内屏可落在合适侧边
struct HGSheetPlacementModifier: ViewModifier {
	@ViewBuilder
	func body(content: Content) -> some View {
		#if !HG_NO_LIQUID_GLASS
		if #available(iOS 27.0, *) {
			content.presentationPlacement(.automatic)
		} else {
			content
		}
		#else
		content
		#endif
	}
}

/// Tab 栏自动收起：下滑 minimize；刷剧时 Duo 竖栏优先压缩 Tab
struct HGTabBarImmerseModifier: ViewModifier {
	var shortsActive: Bool

	@ViewBuilder
	func body(content: Content) -> some View {
		#if !HG_NO_LIQUID_GLASS
		if #available(iOS 27.1, *) {
			content
				.tabBarMinimizeBehavior(.onScrollDown)
				.toolbarVerticalCompressionBehavior(shortsActive ? .prefersToolbarItems : .automatic)
		} else if #available(iOS 26.0, *) {
			content.tabBarMinimizeBehavior(.onScrollDown)
		} else {
			content
		}
		#else
		content
		#endif
	}
}

/// 刷剧页本身再声明一次压缩偏好（从其它入口 push 进来也生效）
struct HGShortsTabCompressModifier: ViewModifier {
	@ViewBuilder
	func body(content: Content) -> some View {
		#if !HG_NO_LIQUID_GLASS
		if #available(iOS 27.1, *) {
			content.toolbarVerticalCompressionBehavior(.prefersToolbarItems)
		} else {
			content
		}
		#else
		content
		#endif
	}
}
