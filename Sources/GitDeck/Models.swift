import Foundation

struct APIResponse<Value: Decodable>: Decodable {
    let ok: Bool
    let data: Value?
    let error: APIError?
}

struct APIError: Decodable {
    let key: String
    let arguments: [String: String]
    let details: String
}

struct RepositoryInfo: Decodable {
    let root: String
    let name: String
}

enum GitIdentityScope: String, Codable {
    case global
    case repository
}

struct GitIdentity: Decodable {
    let name: String?
    let email: String?
}

struct GitIdentityQuery: Encodable {
    let scope: GitIdentityScope
    let path: String?
}

struct GitIdentityUpdate: Encodable {
    let scope: GitIdentityScope
    let path: String?
    let name: String
    let email: String
}

struct RepositorySnapshot: Decodable {
    let root: String
    let currentBranch: String?
    let headOid: String?
    let upstream: String?
    let ahead: Int
    let behind: Int
    let isClean: Bool
    let lastFetchTimestamp: UInt64?
    let commits: [CommitSummary]
    let references: [ReferenceSummary]
    let worktrees: [WorktreeSummary]
}

struct CommitSummary: Decodable {
    let oid: String
    let shortOid: String
    let author: String
    let isCurrentUserAuthor: Bool
    let authorDate: String
    let committerDate: String
    let summary: String
    let decorations: String
    let isHead: Bool
    let upstreamStatus: CommitUpstreamStatus
}

enum CommitUpstreamStatus: String, Decodable {
    case shared
    case ahead
    case behind
}

struct ReferenceSummary: Decodable {
    let fullName: String
    let name: String
    let oid: String
    let upstream: String?
    let ahead: Int
    let behind: Int
    let kind: String
    let isCurrent: Bool
}

struct WorktreeSummary: Decodable {
    let path: String
    let headOid: String?
    let branch: String?
    let upstream: String?
    let ahead: Int
    let behind: Int
    let isCurrent: Bool
    let isLocked: Bool
    let isPrunable: Bool
}

final class RepositorySession {
    let id = UUID()
    let info: RepositoryInfo
    var snapshot: RepositorySnapshot
    var commits: [CommitSummary]
    var historyRevision: String
    var historyLabel: String
    var historyReferenceID: String?
    var followsCurrentBranch = true
    var selectedOid: String?
    var filterQuery = ""
    var authorFilter: String?

    init(info: RepositoryInfo, snapshot: RepositorySnapshot) {
        self.info = info
        self.snapshot = snapshot
        let currentReference = snapshot.references
            .first(where: { $0.kind == "local" && $0.isCurrent })
        commits = snapshot.commits
        historyRevision = currentReference?.fullName ?? snapshot.headOid ?? "HEAD"
        historyLabel = snapshot.currentBranch ?? "HEAD"
        historyReferenceID = currentReference?.fullName
    }

    func followCurrent(snapshot: RepositorySnapshot) {
        self.snapshot = snapshot
        let currentReference = snapshot.references
            .first(where: { $0.kind == "local" && $0.isCurrent })
        commits = snapshot.commits
        historyRevision = currentReference?.fullName ?? snapshot.headOid ?? "HEAD"
        historyLabel = snapshot.currentBranch ?? "HEAD"
        historyReferenceID = currentReference?.fullName
        followsCurrentBranch = true
    }
}

struct CommitMetadata: Decodable {
    let oid: String
    let shortOid: String
    let subject: String
    let body: String
    let authorName: String
    let authorEmail: String
    let authorDate: String
    let committerName: String
    let committerEmail: String
    let committerDate: String
}

struct CommitChanges: Decodable {
    let files: [CommitFileChange]
    let additions: UInt64
    let deletions: UInt64
}

struct CommitFileChange: Decodable {
    let status: String
    let path: String
    let previousPath: String?
    let additions: UInt64?
    let deletions: UInt64?
}

struct CommandContext: Codable {
    let kind: String
    var oid: String?
    var oids: [String]?
    var refName: String?
    var referenceKind: String?
    var isCurrent: Bool?
    var path: String?

    init(
        kind: String,
        oid: String? = nil,
        oids: [String]? = nil,
        refName: String? = nil,
        referenceKind: String? = nil,
        isCurrent: Bool? = nil,
        path: String? = nil
    ) {
        self.kind = kind
        self.oid = oid
        self.oids = oids
        self.refName = refName
        self.referenceKind = referenceKind
        self.isCurrent = isCurrent
        self.path = path
    }
}

struct CommandDescriptor: Decodable {
    let id: String
    let group: String
    let titleKey: String
    let descriptionKey: String
    let exampleKey: String
    let risk: String
    let enabled: Bool
    let disabledReasonKey: String?
    let disabledReasonArguments: [String: String]
}

struct CommandRequest: Codable {
    let command: String
    var oid: String?
    var oids: [String]?
    var name: String?
    var path: String?
    var branch: String?
    var upstream: String?
    var message: String?
    var remote: String?
    var startPoint: String?
    var createBranch: Bool?

    init(command: String) {
        self.command = command
    }
}

struct LocalizedMessage: Decodable {
    let key: String
    let arguments: [String: String]
}

struct CommandPreview: Decodable {
    let approval: String
    let titleKey: String
    let descriptionKey: String
    let exampleKey: String
    let risk: String
    let confirmationCount: Int
    let arguments: [String: String]
    let commandLines: [String]
    let warnings: [LocalizedMessage]
}

struct OperationResult: Decodable {
    let summaryKey: String
    let arguments: [String: String]
    let details: String
    let recoveryRef: String?
}
