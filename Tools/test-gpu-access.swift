import Foundation
import Metal

@main
struct GPUAccessChecks {
    @MainActor static func main() async throws {
        let denied = NSError(domain: MTLCommandBufferErrorDomain, code: Int(MTLCommandBufferError.Code.notPermitted.rawValue))
        let resource = GPUResource<Int>()
        var attempts = 0
        do {
            _ = try await resource.value {
                try await GPUAccess.prepare {
                    attempts += 1
                    throw denied
                }
            }
            fatalError("Expected denial")
        } catch let error as MTLCommandBufferError {
            precondition(error.code == .notPermitted && attempts == 2)
        }
        let value = try await resource.value {
            try await GPUAccess.prepare {
                attempts += 1
                if attempts == 3 { throw denied }
                return 42
            }
        }
        let cached = try await resource.value { fatalError("Lost successful resource") }
        precondition(value == 42 && cached == value && attempts == 4)
        do {
            _ = try await GPUAccess.prepare {
                attempts += 1
                throw CocoaError(.fileReadNoPermission)
            }
        } catch is CocoaError {
            precondition(attempts == 5)
        }
        let cancelled = Task<Void, Error> {
            try await GPUAccess.prepare { fatalError("Cancelled request ran") }
        }
        cancelled.cancel()
        do { _ = try await cancelled.value; fatalError("Expected cancellation") }
        catch is CancellationError {}
        print("Bounded Metal retry, fresh open after denial, success reuse, file error and cancellation passed")
    }
}
