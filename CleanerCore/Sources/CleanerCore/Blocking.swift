import Foundation
import Synchronization

/// Tells blocking work that nobody waits for its result any more.
final class Cancellation: Sendable {
    private struct State {
        var isCancelled = false
        var handler: (@Sendable () -> Void)?
    }

    private let state = Mutex(State())

    var isCancelled: Bool { state.withLock { $0.isCancelled } }

    /// Sets what to do on cancellation; runs it at once when that has already happened.
    func onCancel(_ handler: (@Sendable () -> Void)?) {
        let isCancelled = state.withLock { state in
            state.handler = handler
            return state.isCancelled
        }
        if isCancelled { handler?() }
    }

    func cancel() {
        let handler = state.withLock { state in
            state.isCancelled = true
            return state.handler
        }
        handler?()
    }
}

/// Runs blocking file and process work outside of the Swift concurrency threads.
enum Blocking {
    private static let queue: OperationQueue = {
        let queue = OperationQueue()
        queue.maxConcurrentOperationCount = 8
        queue.qualityOfService = .userInitiated
        return queue
    }()

    static func run<Value: Sendable>(
        _ body: @escaping @Sendable (Cancellation) -> Value
    ) async -> Value {
        let cancellation = Cancellation()
        return await withTaskCancellationHandler {
            await withCheckedContinuation { continuation in
                queue.addOperation { continuation.resume(returning: body(cancellation)) }
            }
        } onCancel: {
            cancellation.cancel()
        }
    }
}

extension Sequence where Element: Sendable {
    /// Maps all elements at the same time, keeping the order.
    func concurrentMap<Value: Sendable>(
        _ transform: @escaping @Sendable (Element) async -> Value
    ) async -> [Value] {
        await withTaskGroup(of: (Int, Value).self) { group in
            var count = 0
            for element in self {
                let index = count
                group.addTask { (index, await transform(element)) }
                count += 1
            }
            var values = [Value?](repeating: nil, count: count)
            for await (index, value) in group { values[index] = value }
            return values.compactMap(\.self)
        }
    }

    func concurrentFilter(
        _ isIncluded: @escaping @Sendable (Element) async -> Bool
    ) async -> [Element] {
        await concurrentMap { await isIncluded($0) ? $0 : nil }.compactMap(\.self)
    }
}
