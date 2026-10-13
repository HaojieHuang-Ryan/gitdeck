import Foundation

struct DetailReadTiming {
    let queue: Double
    let read: Double
    let mainWait: Double

    static let cached = DetailReadTiming(queue: 0, read: 0, mainWait: 0)
}

private final class CachedCommitDetail: NSObject {
    let metadata: CommitMetadata
    var changes: CommitChanges?

    init(metadata: CommitMetadata) {
        self.metadata = metadata
    }

    var cost: Int {
        metadata.body.utf8.count + metadata.subject.utf8.count + 1024
            + (changes?.files.reduce(0) {
                $0 + $1.path.utf8.count + ($1.previousPath?.utf8.count ?? 0) + 256
            } ?? 0)
    }
}

// Selection and cache state are confined to the main thread; only FFI reads run on workers.
final class CommitDetailLoader {
    private let core = RustCore()
    private let cache = NSCache<NSString, CachedCommitDetail>()
    private let metadataQueue = OperationQueue()
    private let changesQueue = OperationQueue()
    private var generation = UUID()
    private var selection = UUID()

    init() {
        cache.countLimit = 32
        cache.totalCostLimit = 16 * 1024 * 1024
        for queue in [metadataQueue, changesQueue] {
            queue.maxConcurrentOperationCount = 1
            queue.qualityOfService = .userInitiated
        }
    }

    func cancel() {
        selection = UUID()
        metadataQueue.cancelAllOperations()
        changesQueue.cancelAllOperations()
    }

    func invalidate() {
        cancel()
        generation = UUID()
        cache.removeAllObjects()
    }

    func load(
        path: String,
        oid: String,
        metadata: @escaping (Result<CommitMetadata, Error>, DetailReadTiming) -> Void,
        changes: @escaping (Result<CommitChanges, Error>, DetailReadTiming) -> Void
    ) {
        cancel()
        let token = selection
        let cacheGeneration = generation
        let key = "\(path)\0\(oid)" as NSString
        let receiveMetadata: (Result<CommitMetadata, Error>, DetailReadTiming) -> Void = {
            [weak self] result, timing in
            guard let self, self.generation == cacheGeneration else { return }
            if case let .success(value) = result {
                let entry = self.cache.object(forKey: key) ?? CachedCommitDetail(metadata: value)
                self.cache.setObject(entry, forKey: key, cost: entry.cost)
                guard self.selection == token else { return }
                metadata(result, timing)
                if let cached = entry.changes {
                    changes(.success(cached), .cached)
                    return
                }
                self.enqueue(on: self.changesQueue, work: {
                    try self.core.commitChanges(path: path, oid: oid)
                }) { [weak self] result, timing in
                    guard let self, self.generation == cacheGeneration else { return }
                    if case let .success(value) = result {
                        entry.changes = value
                        self.cache.setObject(entry, forKey: key, cost: entry.cost)
                    }
                    guard self.selection == token else { return }
                    changes(result, timing)
                }
            } else if self.selection == token {
                metadata(result, timing)
            }
        }
        if let entry = cache.object(forKey: key) {
            receiveMetadata(.success(entry.metadata), .cached)
        } else {
            enqueue(on: metadataQueue, work: {
                try self.core.commitMetadata(path: path, oid: oid)
            }, completion: receiveMetadata)
        }
    }

    private func enqueue<Value>(
        on queue: OperationQueue,
        work: @escaping () throws -> Value,
        completion: @escaping (Result<Value, Error>, DetailReadTiming) -> Void
    ) {
        let queued = ProcessInfo.processInfo.systemUptime
        let operation = BlockOperation()
        operation.addExecutionBlock { [weak operation] in
            guard let operation, !operation.isCancelled else { return }
            let start = ProcessInfo.processInfo.systemUptime
            let result = Result { try work() }
            let end = ProcessInfo.processInfo.systemUptime
            DispatchQueue.main.async {
                completion(result, DetailReadTiming(
                    queue: (start - queued) * 1000,
                    read: (end - start) * 1000,
                    mainWait: (ProcessInfo.processInfo.systemUptime - end) * 1000
                ))
            }
        }
        queue.addOperation(operation)
    }
}
