import Foundation
import GitDeckCoreFFI

struct CoreFailure: Error {
    let key: String
    let arguments: [String: String]
    let details: String
}

final class RustCore {
    func discover(path: String) throws -> RepositoryInfo {
        let pointer = path.withCString { gr_discover_repository($0) }
        return try decode(pointer, as: RepositoryInfo.self)
    }

    func snapshot(path: String, limit: UInt32 = 500) throws -> RepositorySnapshot {
        let pointer = path.withCString { gr_repository_snapshot($0, limit) }
        return try decode(pointer, as: RepositorySnapshot.self)
    }

    func commitHistory(
        path: String,
        revision: String,
        limit: UInt32 = 500
    ) throws -> [CommitSummary] {
        let pointer = path.withCString { pathPointer in
            revision.withCString { revisionPointer in
                gr_commit_history(pathPointer, revisionPointer, limit)
            }
        }
        return try decode(pointer, as: [CommitSummary].self)
    }

    func commitMetadata(path: String, oid: String) throws -> CommitMetadata {
        let pointer = path.withCString { pathPointer in
            oid.withCString { oidPointer in
                gr_commit_metadata(pathPointer, oidPointer)
            }
        }
        return try decode(pointer, as: CommitMetadata.self)
    }

    func commitChanges(path: String, oid: String) throws -> CommitChanges {
        let pointer = path.withCString { pathPointer in
            oid.withCString { oidPointer in
                gr_commit_changes(pathPointer, oidPointer)
            }
        }
        return try decode(pointer, as: CommitChanges.self)
    }

    func gitIdentity(scope: GitIdentityScope, path: String?) throws -> GitIdentity {
        let json = try encode(GitIdentityQuery(scope: scope, path: path))
        let pointer = json.withCString { gr_git_identity($0) }
        return try decode(pointer, as: GitIdentity.self)
    }

    func setGitIdentity(
        scope: GitIdentityScope,
        path: String?,
        name: String,
        email: String
    ) throws -> GitIdentity {
        let update = GitIdentityUpdate(
            scope: scope,
            path: path,
            name: name,
            email: email
        )
        let json = try encode(update)
        let pointer = json.withCString { gr_set_git_identity($0) }
        return try decode(pointer, as: GitIdentity.self)
    }

    func availableCommands(path: String, context: CommandContext) throws -> [CommandDescriptor] {
        let json = try encode(context)
        let pointer = path.withCString { pathPointer in
            json.withCString { jsonPointer in
                gr_available_commands(pathPointer, jsonPointer)
            }
        }
        return try decode(pointer, as: [CommandDescriptor].self)
    }

    func preview(path: String, request: CommandRequest) throws -> CommandPreview {
        let json = try encode(request)
        let pointer = path.withCString { pathPointer in
            json.withCString { jsonPointer in
                gr_preview_command(pathPointer, jsonPointer)
            }
        }
        return try decode(pointer, as: CommandPreview.self)
    }

    func execute(_ preview: CommandPreview) throws -> OperationResult {
        let pointer = preview.approval.withCString { gr_execute_approved_command($0) }
        return try decode(pointer, as: OperationResult.self)
    }

    private func encode<Value: Encodable>(_ value: Value) throws -> String {
        do {
            let data = try JSONEncoder().encode(value)
            guard let string = String(data: data, encoding: .utf8) else {
                throw CoreFailure(key: "error.invalidUtf8", arguments: [:], details: "")
            }
            return string
        } catch let failure as CoreFailure {
            throw failure
        } catch {
            throw CoreFailure(key: "error.invalidJson", arguments: [:], details: "")
        }
    }

    private func decode<Value: Decodable>(
        _ pointer: UnsafeMutablePointer<CChar>?,
        as type: Value.Type
    ) throws -> Value {
        guard let pointer else {
            throw CoreFailure(key: "error.emptyResponse", arguments: [:], details: "")
        }
        defer { gr_string_free(pointer) }

        let json = String(cString: pointer)
        guard let data = json.data(using: .utf8) else {
            throw CoreFailure(key: "error.invalidUtf8", arguments: [:], details: "")
        }

        do {
            let response = try JSONDecoder().decode(APIResponse<Value>.self, from: data)
            if response.ok, let value = response.data {
                return value
            }
            if let error = response.error {
                throw CoreFailure(
                    key: error.key,
                    arguments: error.arguments,
                    details: error.details
                )
            }
            throw CoreFailure(key: "error.emptyResponse", arguments: [:], details: "")
        } catch let failure as CoreFailure {
            throw failure
        } catch let error as DecodingError {
            throw decodingFailure(error)
        } catch {
            throw CoreFailure(key: "error.invalidJson", arguments: [:], details: "")
        }
    }

    private func decodingFailure(_ error: DecodingError) -> CoreFailure {
        let path: [CodingKey]
        let key: String
        switch error {
        case let .keyNotFound(field, context):
            path = context.codingPath + [field]
            key = "diagnostic.missingField"
        case let .typeMismatch(_, context), let .valueNotFound(_, context):
            path = context.codingPath
            key = "diagnostic.invalidField"
        case let .dataCorrupted(context):
            path = context.codingPath
            key = "diagnostic.invalidField"
        @unknown default:
            return CoreFailure(key: "error.invalidJson", arguments: [:], details: "")
        }

        // Dictionary keys beneath arguments can come from the payload. Report
        // only the enclosing schema field and never include the response body.
        var field = "$"
        for component in path.prefix(12) {
            if let index = component.intValue { field += "[\(index)]" }
            else { field += "." + String(component.stringValue.prefix(48)) }
            if component.stringValue == "arguments" { break }
        }
        return CoreFailure(key: key, arguments: ["field": field], details: "")
    }
}
