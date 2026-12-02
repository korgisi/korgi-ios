import Foundation
import Security
import os

public enum KeychainError: Error, Equatable, Sendable {
    case unexpectedStatus(OSStatus)
    case invalidData
    case invalidEncryptionKeyLength(Int)
}

public protocol KeychainStore: Sendable {
    func set(_ data: Data, account: String) throws
    func data(for account: String) throws -> Data?
    func delete(account: String) throws
}

/// Keychain storage backed by Security.framework using `kSecAttrAccessibleAfterFirstUnlock`
/// and an optional shared App Group Keychain access group so both the main app and the
/// Notification Service Extension can read credentials while the device is locked after first unlock.
public final class SystemKeychainStore: KeychainStore, Sendable {
    public let service: String
    public let accessGroup: String?

    public init(
        service: String = AppConstants.keychainService,
        accessGroup: String? = AppConstants.resolvedKeychainAccessGroup()
    ) {
        self.service = service
        self.accessGroup = accessGroup
    }

    public static func baseQuery(
        service: String,
        account: String,
        accessGroup: String?
    ) -> [String: Any] {
        var query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: account,
            kSecAttrAccessible as String: kSecAttrAccessibleAfterFirstUnlock,
        ]
        if let accessGroup, !accessGroup.isEmpty {
            query[kSecAttrAccessGroup as String] = accessGroup
        }
        return query
    }

    public func set(_ data: Data, account: String) throws {
        let query = Self.baseQuery(service: service, account: account, accessGroup: accessGroup)
        var addQuery = query
        addQuery[kSecValueData as String] = data

        let addStatus = SecItemAdd(addQuery as CFDictionary, nil)
        if addStatus == errSecSuccess {
            return
        }
        if addStatus == errSecDuplicateItem {
            let attributesToUpdate: [String: Any] = [
                kSecValueData as String: data,
                kSecAttrAccessible as String: kSecAttrAccessibleAfterFirstUnlock,
            ]
            var searchQuery = query
            searchQuery.removeValue(forKey: kSecAttrAccessible as String)
            let updateStatus = SecItemUpdate(
                searchQuery as CFDictionary,
                attributesToUpdate as CFDictionary
            )
            guard updateStatus == errSecSuccess else {
                throw KeychainError.unexpectedStatus(updateStatus)
            }
            return
        }
        throw KeychainError.unexpectedStatus(addStatus)
    }

    public func data(for account: String) throws -> Data? {
        var query = Self.baseQuery(service: service, account: account, accessGroup: accessGroup)
        query.removeValue(forKey: kSecAttrAccessible as String)
        query[kSecReturnData as String] = true
        query[kSecMatchLimit as String] = kSecMatchLimitOne

        var result: AnyObject?
        let status = SecItemCopyMatching(query as CFDictionary, &result)
        if status == errSecItemNotFound {
            return nil
        }
        guard status == errSecSuccess else {
            throw KeychainError.unexpectedStatus(status)
        }
        guard let data = result as? Data else {
            throw KeychainError.invalidData
        }
        return data
    }

    public func delete(account: String) throws {
        var query = Self.baseQuery(service: service, account: account, accessGroup: accessGroup)
        query.removeValue(forKey: kSecAttrAccessible as String)
        let status = SecItemDelete(query as CFDictionary)
        guard status == errSecSuccess || status == errSecItemNotFound else {
            throw KeychainError.unexpectedStatus(status)
        }
    }
}

/// Thread-safe in-memory Keychain implementation for unit tests and SwiftUI previews.
public final class InMemoryKeychainStore: KeychainStore, Sendable {
    private let storage = OSAllocatedUnfairLock(initialState: [String: Data]())

    public init() {}

    public func set(_ data: Data, account: String) throws {
        storage.withLock { $0[account] = data }
    }

    public func data(for account: String) throws -> Data? {
        storage.withLock { $0[account] }
    }

    public func delete(account: String) throws {
        storage.withLock { _ = $0.removeValue(forKey: account) }
    }

    public var storedAccounts: Set<String> {
        storage.withLock { Set($0.keys) }
    }
}
