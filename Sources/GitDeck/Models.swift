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

struct RepositorySnapshot: Decodable {
    let root: String
    let currentBranch: String?
    let headOid: String?
    let upstream: String?
    let ahead: Int
    let behind: Int
    let isClean: Bool
    let commits: [CommitSummary]
    let references: [ReferenceSummary]
    let worktrees: [WorktreeSummary]
}

struct CommitSummary: Decodable {
    let oid: String
    let shortOid: String
    let author: String
    let authorDate: String
    let committerDate: String
    let summary: String
    let decorations: String
    let isHead: Bool
}

struct ReferenceSummary: Decodable {
    let fullName: String
    let name: String
    let oid: String
    let upstream: String?
    let kind: String
    let isCurrent: Bool
}

struct WorktreeSummary: Decodable {
    let path: String
    let headOid: String?
    let branch: String?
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

struct CommitDetail: Decodable {
    let oid: String
    let text: String
}

struct CommandContext: Codable {
    let kind: String
    var oid: String?
    var refName: String?
    var referenceKind: String?
    var isCurrent: Bool?

    init(
        kind: String,
        oid: String? = nil,
        refName: String? = nil,
        referenceKind: String? = nil,
        isCurrent: Bool? = nil
    ) {
        self.kind = kind
        self.oid = oid
        self.refName = refName
        self.referenceKind = referenceKind
        self.isCurrent = isCurrent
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
}

struct CommandRequest: Codable {
    let command: String
    var oid: String?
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
    let titleKey: String
    let descriptionKey: String
    let exampleKey: String
    let risk: String
    let requiresConfirmation: Bool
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
