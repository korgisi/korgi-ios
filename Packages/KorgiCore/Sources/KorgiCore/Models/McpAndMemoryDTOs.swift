import Foundation

public enum McpAuthType: Equatable, Hashable, Sendable, Codable {
    case none
    case headers
    case oauth
    case unknown(String)

    public init(rawValue: String) {
        switch rawValue {
        case "none": self = .none
        case "headers": self = .headers
        case "oauth": self = .oauth
        default: self = .unknown(rawValue)
        }
    }

    public var rawValue: String {
        switch self {
        case .none: "none"
        case .headers: "headers"
        case .oauth: "oauth"
        case .unknown(let value): value
        }
    }

    public init(from decoder: any Decoder) throws {
        let container = try decoder.singleValueContainer()
        self.init(rawValue: try container.decode(String.self))
    }

    public func encode(to encoder: any Encoder) throws {
        var container = encoder.singleValueContainer()
        try container.encode(rawValue)
    }
}

public enum McpAuthState: Equatable, Hashable, Sendable, Codable {
    case none
    case authenticated
    case needsAuth
    case unknown(String)

    public init(rawValue: String) {
        switch rawValue {
        case "none": self = .none
        case "authenticated": self = .authenticated
        case "needs_auth": self = .needsAuth
        default: self = .unknown(rawValue)
        }
    }

    public var rawValue: String {
        switch self {
        case .none: "none"
        case .authenticated: "authenticated"
        case .needsAuth: "needs_auth"
        case .unknown(let value): value
        }
    }

    public init(from decoder: any Decoder) throws {
        let container = try decoder.singleValueContainer()
        self.init(rawValue: try container.decode(String.self))
    }

    public func encode(to encoder: any Encoder) throws {
        var container = encoder.singleValueContainer()
        try container.encode(rawValue)
    }
}

public enum McpServerStatus: Equatable, Hashable, Sendable, Codable {
    case connected
    case failed
    case needsAuth
    case disabled
    case unknown(String)

    public init(rawValue: String) {
        switch rawValue {
        case "connected": self = .connected
        case "failed": self = .failed
        case "needs_auth": self = .needsAuth
        case "disabled": self = .disabled
        default: self = .unknown(rawValue)
        }
    }

    public var rawValue: String {
        switch self {
        case .connected: "connected"
        case .failed: "failed"
        case .needsAuth: "needs_auth"
        case .disabled: "disabled"
        case .unknown(let value): value
        }
    }

    public init(from decoder: any Decoder) throws {
        let container = try decoder.singleValueContainer()
        self.init(rawValue: try container.decode(String.self))
    }

    public func encode(to encoder: any Encoder) throws {
        var container = encoder.singleValueContainer()
        try container.encode(rawValue)
    }
}

public enum McpTestStatus: Equatable, Hashable, Sendable, Codable {
    case connected
    case failed
    case needsAuth
    case unknown(String)

    public init(rawValue: String) {
        switch rawValue {
        case "connected": self = .connected
        case "failed": self = .failed
        case "needs_auth": self = .needsAuth
        default: self = .unknown(rawValue)
        }
    }

    public var rawValue: String {
        switch self {
        case .connected: "connected"
        case .failed: "failed"
        case .needsAuth: "needs_auth"
        case .unknown(let value): value
        }
    }

    public init(from decoder: any Decoder) throws {
        let container = try decoder.singleValueContainer()
        self.init(rawValue: try container.decode(String.self))
    }

    public func encode(to encoder: any Encoder) throws {
        var container = encoder.singleValueContainer()
        try container.encode(rawValue)
    }
}

public enum McpApprovalPolicy: Equatable, Hashable, Sendable, Codable {
    case auto
    case allow
    case ask
    case unknown(String)

    public init(rawValue: String) {
        switch rawValue {
        case "auto": self = .auto
        case "allow": self = .allow
        case "ask": self = .ask
        default: self = .unknown(rawValue)
        }
    }

    public var rawValue: String {
        switch self {
        case .auto: "auto"
        case .allow: "allow"
        case .ask: "ask"
        case .unknown(let value): value
        }
    }

    public init(from decoder: any Decoder) throws {
        let container = try decoder.singleValueContainer()
        self.init(rawValue: try container.decode(String.self))
    }

    public func encode(to encoder: any Encoder) throws {
        var container = encoder.singleValueContainer()
        try container.encode(rawValue)
    }
}

public struct McpServerResponse: Equatable, Hashable, Sendable, Codable, Identifiable {
    public let id: String
    public let name: String
    public let slug: String
    public let transport: String
    public let url: String
    public let enabled: Bool
    public let authType: McpAuthType
    public let authState: McpAuthState
    public let approvalPolicy: McpApprovalPolicy
    public let hasApprovalPolicy: Bool
    public let status: McpServerStatus
    public let headers: [String: String]
    public let error: String?
    public let toolCount: Int
    public let enabledToolCount: Int
    public let driftedToolCount: Int
    public let createdAt: Date
    public let updatedAt: Date

    private enum CodingKeys: String, CodingKey {
        case id, name, slug, transport, url, enabled, authType, authState
        case approvalPolicy, status, headers, error
        case toolCount, enabledToolCount, driftedToolCount, createdAt, updatedAt
    }

    public init(
        id: String,
        name: String,
        slug: String,
        transport: String = "streamable_http",
        url: String,
        enabled: Bool,
        authType: McpAuthType,
        authState: McpAuthState,
        approvalPolicy: McpApprovalPolicy = .auto,
        hasApprovalPolicy: Bool = true,
        status: McpServerStatus,
        headers: [String: String] = [:],
        error: String? = nil,
        toolCount: Int = 0,
        enabledToolCount: Int = 0,
        driftedToolCount: Int = 0,
        createdAt: Date,
        updatedAt: Date
    ) {
        self.id = id
        self.name = name
        self.slug = slug
        self.transport = transport
        self.url = url
        self.enabled = enabled
        self.authType = authType
        self.authState = authState
        self.approvalPolicy = approvalPolicy
        self.hasApprovalPolicy = hasApprovalPolicy
        self.status = status
        self.headers = headers
        self.error = error
        self.toolCount = toolCount
        self.enabledToolCount = enabledToolCount
        self.driftedToolCount = driftedToolCount
        self.createdAt = createdAt
        self.updatedAt = updatedAt
    }

    public init(from decoder: any Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        self.id = try container.decode(String.self, forKey: .id)
        self.name = try container.decode(String.self, forKey: .name)
        self.slug = try container.decode(String.self, forKey: .slug)
        self.transport = try container.decode(String.self, forKey: .transport)
        self.url = try container.decode(String.self, forKey: .url)
        self.enabled = try container.decode(Bool.self, forKey: .enabled)
        self.authType = try container.decode(McpAuthType.self, forKey: .authType)
        self.authState = try container.decode(McpAuthState.self, forKey: .authState)
        let decodedPolicy = try container.decodeIfPresent(McpApprovalPolicy.self, forKey: .approvalPolicy)
        self.approvalPolicy = decodedPolicy ?? .auto
        self.hasApprovalPolicy = decodedPolicy != nil
        self.status = try container.decode(McpServerStatus.self, forKey: .status)
        self.headers = try container.decodeIfPresent([String: String].self, forKey: .headers) ?? [:]
        self.error = try container.decodeIfPresent(String.self, forKey: .error)
        self.toolCount = try container.decodeIfPresent(Int.self, forKey: .toolCount) ?? 0
        self.enabledToolCount = try container.decodeIfPresent(Int.self, forKey: .enabledToolCount) ?? 0
        self.driftedToolCount = try container.decodeIfPresent(Int.self, forKey: .driftedToolCount) ?? 0
        self.createdAt = try container.decode(Date.self, forKey: .createdAt)
        self.updatedAt = try container.decode(Date.self, forKey: .updatedAt)
    }

    public func withApprovalPolicy(_ policy: McpApprovalPolicy) -> McpServerResponse {
        McpServerResponse(
            id: id,
            name: name,
            slug: slug,
            transport: transport,
            url: url,
            enabled: enabled,
            authType: authType,
            authState: authState,
            approvalPolicy: policy,
            hasApprovalPolicy: hasApprovalPolicy,
            status: status,
            headers: headers,
            error: error,
            toolCount: toolCount,
            enabledToolCount: enabledToolCount,
            driftedToolCount: driftedToolCount,
            createdAt: createdAt,
            updatedAt: updatedAt
        )
    }
}

public struct McpToolInfo: Equatable, Hashable, Sendable, Codable, Identifiable {
    public let name: String
    public let namespacedName: String
    public let description: String?
    public let enabled: Bool
    public let readOnly: Bool
    public let destructive: Bool
    public let schemaDrifted: Bool
    public let driftReason: String?
    public let pendingDescription: String?

    public var id: String { name }

    public init(
        name: String,
        namespacedName: String,
        description: String? = nil,
        enabled: Bool = true,
        readOnly: Bool = false,
        destructive: Bool = false,
        schemaDrifted: Bool = false,
        driftReason: String? = nil,
        pendingDescription: String? = nil
    ) {
        self.name = name
        self.namespacedName = namespacedName
        self.description = description
        self.enabled = enabled
        self.readOnly = readOnly
        self.destructive = destructive
        self.schemaDrifted = schemaDrifted
        self.driftReason = driftReason
        self.pendingDescription = pendingDescription
    }

    public init(from decoder: any Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        self.name = try container.decode(String.self, forKey: .name)
        self.namespacedName = try container.decode(String.self, forKey: .namespacedName)
        self.description = try container.decodeIfPresent(String.self, forKey: .description)
        self.enabled = try container.decodeIfPresent(Bool.self, forKey: .enabled) ?? true
        self.readOnly = try container.decodeIfPresent(Bool.self, forKey: .readOnly) ?? false
        self.destructive = try container.decodeIfPresent(Bool.self, forKey: .destructive) ?? false
        self.schemaDrifted = try container.decodeIfPresent(Bool.self, forKey: .schemaDrifted) ?? false
        self.driftReason = try container.decodeIfPresent(String.self, forKey: .driftReason)
        self.pendingDescription = try container.decodeIfPresent(String.self, forKey: .pendingDescription)
    }
}

public struct McpTestResponse: Equatable, Hashable, Sendable, Codable {
    public let status: McpTestStatus
    public let toolCount: Int
    public let tools: [McpToolInfo]
    public let error: String?

    public init(
        status: McpTestStatus,
        toolCount: Int = 0,
        tools: [McpToolInfo] = [],
        error: String? = nil
    ) {
        self.status = status
        self.toolCount = toolCount
        self.tools = tools
        self.error = error
    }

    public init(from decoder: any Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        self.status = try container.decode(McpTestStatus.self, forKey: .status)
        self.toolCount = try container.decodeIfPresent(Int.self, forKey: .toolCount) ?? 0
        self.tools = try container.decodeIfPresent([McpToolInfo].self, forKey: .tools) ?? []
        self.error = try container.decodeIfPresent(String.self, forKey: .error)
    }
}

public struct McpOAuthStartResponse: Equatable, Hashable, Sendable, Codable {
    public let authorizationUrl: String
    public let callbackUrl: String
    public let expiresAt: Date

    public init(authorizationUrl: String, callbackUrl: String, expiresAt: Date) {
        self.authorizationUrl = authorizationUrl
        self.callbackUrl = callbackUrl
        self.expiresAt = expiresAt
    }
}

public struct CreateMcpServerRequest: Equatable, Hashable, Sendable, Codable {
    public let name: String
    public let url: String
    public let transport: String
    public let enabled: Bool
    public let authType: McpAuthType?
    public let approvalPolicy: McpApprovalPolicy?
    public let headers: [String: String]?

    public init(
        name: String,
        url: String,
        transport: String = "streamable_http",
        enabled: Bool = true,
        authType: McpAuthType? = nil,
        approvalPolicy: McpApprovalPolicy? = nil,
        headers: [String: String]? = nil
    ) {
        self.name = name
        self.url = url
        self.transport = transport
        self.enabled = enabled
        self.authType = authType
        self.approvalPolicy = approvalPolicy
        self.headers = headers
    }
}

public struct UpdateMcpServerRequest: Equatable, Hashable, Sendable, Codable {
    public let name: String?
    public let url: String?
    public let enabled: Bool?
    public let authType: McpAuthType?
    public let approvalPolicy: McpApprovalPolicy?
    public let headers: [String: String?]?

    public init(
        name: String? = nil,
        url: String? = nil,
        enabled: Bool? = nil,
        authType: McpAuthType? = nil,
        approvalPolicy: McpApprovalPolicy? = nil,
        headers: [String: String?]? = nil
    ) {
        self.name = name
        self.url = url
        self.enabled = enabled
        self.authType = authType
        self.approvalPolicy = approvalPolicy
        self.headers = headers
    }
}

public struct StartMcpOAuthRequest: Equatable, Hashable, Sendable, Codable {
    public let clientId: String?
    public let clientSecret: String?
    public let scope: String?

    public init(clientId: String? = nil, clientSecret: String? = nil, scope: String? = nil) {
        self.clientId = clientId
        self.clientSecret = clientSecret
        self.scope = scope
    }
}

public struct SetMcpToolEnabledRequest: Equatable, Hashable, Sendable, Codable {
    public let enabled: Bool

    public init(enabled: Bool) {
        self.enabled = enabled
    }
}

public struct MemoryItem: Equatable, Hashable, Sendable, Codable, Identifiable {
    public let id: String
    public let content: String
    public let sourceChatId: String?
    public let createdAt: Date
    public let updatedAt: Date

    public init(
        id: String,
        content: String,
        sourceChatId: String? = nil,
        createdAt: Date,
        updatedAt: Date
    ) {
        self.id = id
        self.content = content
        self.sourceChatId = sourceChatId
        self.createdAt = createdAt
        self.updatedAt = updatedAt
    }
}

public struct CreateMemoryRequest: Equatable, Hashable, Sendable, Codable {
    public let content: String

    public init(content: String) {
        self.content = content
    }
}

public struct UpdateMemoryRequest: Equatable, Hashable, Sendable, Codable {
    public let content: String

    public init(content: String) {
        self.content = content
    }
}

public struct PersonaResponse: Equatable, Hashable, Sendable, Codable {
    public let content: String
    public let updatedAt: Date?

    public init(content: String, updatedAt: Date? = nil) {
        self.content = content
        self.updatedAt = updatedAt
    }
}

public struct UpdatePersonaRequest: Equatable, Hashable, Sendable, Codable {
    public let content: String

    public init(content: String) {
        self.content = content
    }
}
