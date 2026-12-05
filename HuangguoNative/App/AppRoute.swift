import Foundation

enum AppRoute: Hashable {
	/// preferEp：历史续看集数；0 表示从首个可播集开始
	case detail(String, preferEp: Int)
	case rank
	case topics
	case topicDetail(String) // slug
	case latest
	case login
	case register
	case author(Int)
	case myList(MyListKind)
	case messages
	case profileEdit
	case posts
	case postDetail(String)
	case feed
	case shorts
	case more
	case original
	case sort(String) // route
	case endpointLines
}
