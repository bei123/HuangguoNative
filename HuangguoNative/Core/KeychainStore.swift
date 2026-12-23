import Foundation
import Security

/// 登录凭证走 Keychain，对齐 Android Keystore 加密存储。
enum KeychainStore {
	private static let service = "com.huangguo.native"

	static func string(for key: String) -> String? {
		var query = baseQuery(key)
		query[kSecReturnData as String] = true
		query[kSecMatchLimit as String] = kSecMatchLimitOne
		var item: CFTypeRef?
		let status = SecItemCopyMatching(query as CFDictionary, &item)
		guard status == errSecSuccess, let data = item as? Data else { return nil }
		return String(data: data, encoding: .utf8)
	}

	@discardableResult
	static func set(_ value: String, for key: String) -> Bool {
		guard let data = value.data(using: .utf8) else { return false }
		let query = baseQuery(key)
		let update: [String: Any] = [kSecValueData as String: data]
		let updated = SecItemUpdate(query as CFDictionary, update as CFDictionary)
		if updated == errSecSuccess { return true }
		if updated != errSecItemNotFound { return false }

		var add = query
		add[kSecValueData as String] = data
		add[kSecAttrAccessible as String] = kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly
		return SecItemAdd(add as CFDictionary, nil) == errSecSuccess
	}

	@discardableResult
	static func remove(_ key: String) -> Bool {
		let status = SecItemDelete(baseQuery(key) as CFDictionary)
		return status == errSecSuccess || status == errSecItemNotFound
	}

	private static func baseQuery(_ key: String) -> [String: Any] {
		[
			kSecClass as String: kSecClassGenericPassword,
			kSecAttrService as String: service,
			kSecAttrAccount as String: key
		]
	}
}
