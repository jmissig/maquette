import Foundation
import Metal
#if os(iOS)
import UIKit
#endif

@MainActor enum GPUAccess {
    static func waitUntilActive() async throws {
        #if os(iOS)
        // A Files handoff can deliver a URL before the app becomes active.
        // Recheck after suspension and let a cancelled document leave promptly.
        while UIApplication.shared.applicationState != .active {
            try await Task.sleep(for: .milliseconds(100))
        }
        #endif
        try Task.checkCancellation()
    }

    // A lock or app switch can race the check, even inside a library upload.
    // Retry the failed step once, never the already published stages.
    nonisolated(nonsending) static func prepare<Value>(_ operation: () async throws -> Value) async throws -> Value {
        try await waitUntilActive()
        do {
            return try await operation()
        } catch let error as MTLCommandBufferError where error.code == .notPermitted {
            try await Task.sleep(for: .milliseconds(100))
            try await waitUntilActive()
            return try await operation()
        }
    }
}

/// Concurrent opens share a build. Only successful tasks may remain cached.
/// The producer clears its own failure before resuming any waiter.
@MainActor final class GPUResource<Value: Sendable> {
    private var task: Task<Value, Error>?

    func value(build: @escaping @MainActor @Sendable () async throws -> Value) async throws -> Value {
        try Task.checkCancellation()
        if let task { return try await task.value }
        let next = Task {
            do { return try await build() }
            catch {
                task = nil
                throw error
            }
        }
        task = next
        return try await next.value
    }
}
