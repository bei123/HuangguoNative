import Foundation
import Observation

@Observable
final class SessionStore {
	static let shared = SessionStore()

	private let tokenKey = "hg_auth_token"
	private let userKey = "hg_user_json"

	var token: String = "" {
		didSet {
			guard token != oldValue else { return }
			persistToken(token)
		}
	}
	var user: HgUser = HgUser() {
		didSet {
			persistUser(user)
		}
	}

	var nickname: String {
		get { user.nickname.isEmpty ? user.username : user.nickname }
		set { user.nickname = newValue }
	}

	var isLoggedIn: Bool { !token.isEmpty }

	private init() {
		token = Self.migrateSecret(key: tokenKey)
		let s = Self.migrateSecret(key: userKey)
		if !s.isEmpty,
		   let data = s.data(using: .utf8),
		   let cu = try? JSONDecoder().decode(CodableUser.self, from: data) {
			user = cu.asUser()
		}
	}

	func applyLogin(token: String, user: HgUser) {
		self.token = token
		self.user = user
	}

	func updateUser(_ user: HgUser) {
		self.user = user
	}

	func signOut() {
		token = ""
		user = HgUser()
		clearPersistedSession()
		Task { await EdgeClient.shared.clearSessions() }
	}

	func signOutRemote() async {
		await APIService.shared.logoutRemote()
		token = ""
		user = HgUser()
		clearPersistedSession()
		await EdgeClient.shared.clearSessions()
	}

	private func persistToken(_ value: String) {
		if value.isEmpty {
			KeychainStore.remove(tokenKey)
			UserDefaults.standard.removeObject(forKey: tokenKey)
			return
		}
		if KeychainStore.set(value, for: tokenKey) {
			UserDefaults.standard.removeObject(forKey: tokenKey)
		} else {
			// Keychain 写入失败时先保住会话，避免升级后立刻掉登录
			UserDefaults.standard.set(value, forKey: tokenKey)
		}
	}

	private func persistUser(_ value: HgUser) {
		guard let data = try? JSONEncoder().encode(CodableUser(value)),
			  let json = String(data: data, encoding: .utf8) else { return }
		if token.isEmpty && value.id == 0 {
			KeychainStore.remove(userKey)
			UserDefaults.standard.removeObject(forKey: userKey)
			return
		}
		if KeychainStore.set(json, for: userKey) {
			UserDefaults.standard.removeObject(forKey: userKey)
		} else {
			UserDefaults.standard.set(json, forKey: userKey)
		}
	}

	private func clearPersistedSession() {
		KeychainStore.remove(tokenKey)
		KeychainStore.remove(userKey)
		UserDefaults.standard.removeObject(forKey: tokenKey)
		UserDefaults.standard.removeObject(forKey: userKey)
	}

	/// 优先读 Keychain；没有则把旧版 UserDefaults 迁过去，确认后再删明文。
	private static func migrateSecret(key: String) -> String {
		if let current = KeychainStore.string(for: key), !current.isEmpty {
			UserDefaults.standard.removeObject(forKey: key)
			return current
		}
		guard let legacy = UserDefaults.standard.string(forKey: key), !legacy.isEmpty else {
			return ""
		}
		if KeychainStore.set(legacy, for: key), KeychainStore.string(for: key) == legacy {
			UserDefaults.standard.removeObject(forKey: key)
		}
		return legacy
	}
}

private struct CodableUser: Codable {
	var id: Int
	var username: String
	var nickname: String
	var avatar: String
	var avatarColor: String
	var sign: String
	var desc: String

	init(_ u: HgUser) {
		id = u.id; username = u.username; nickname = u.nickname
		avatar = u.avatar; avatarColor = u.avatarColor; sign = u.sign; desc = u.desc
	}

	func asUser() -> HgUser {
		var u = HgUser()
		u.id = id; u.username = username; u.nickname = nickname
		u.avatar = avatar; u.avatarColor = avatarColor; u.sign = sign; u.desc = desc
		return u
	}
}
