import Foundation
import HealthKit
import PostureLogic

/// Last night's sleep in Apple Health, for the alertness check's report (2026-12-02). A protocol
/// so the model can be tested without HealthKit.
protocol SleepHealthStore: AnyObject {
    /// Asks to read sleep. Health shows its sheet the first time only, and never says whether
    /// reading was allowed: a refused read returns no samples.
    func requestReadAccess() async throws
    /// Asleep intervals (core, deep, REM, unspecified) overlapping `start..<end`, in seconds
    /// since 1970.
    func asleep(from start: Date, to end: Date) async throws -> [SleepInterval]
}

/// `SleepHealthStore` on HealthKit's `sleepAnalysis`, read-only.
final class HealthKitSleepStore: SleepHealthStore {
    // See HealthKitWaterStore: `nonisolated`, for the isolated-deinit shim.
    nonisolated deinit {}

    private let store: HKHealthStore
    private let sleep = HKCategoryType(.sleepAnalysis)

    init(store: HKHealthStore = HKHealthStore()) { self.store = store }

    /// The values that count as asleep: not in bed, not awake.
    nonisolated static func isAsleep(_ value: Int) -> Bool {
        switch HKCategoryValueSleepAnalysis(rawValue: value) {
        case .asleepCore, .asleepDeep, .asleepREM, .asleepUnspecified: return true
        default: return false
        }
    }

    func requestReadAccess() async throws {
        guard HKHealthStore.isHealthDataAvailable() else { return }
        try await store.requestAuthorization(toShare: [], read: [sleep])
    }

    func asleep(from start: Date, to end: Date) async throws -> [SleepInterval] {
        guard HKHealthStore.isHealthDataAvailable() else { return [] }
        let predicate = HKQuery.predicateForSamples(withStart: start, end: end, options: [])
        let query = HKSampleQueryDescriptor(predicates: [.categorySample(type: sleep, predicate: predicate)],
                                            sortDescriptors: [SortDescriptor(\.startDate)])
        return try await query.result(for: store)
            .filter { Self.isAsleep($0.value) }
            .map { SleepInterval(start: $0.startDate.timeIntervalSince1970, end: $0.endDate.timeIntervalSince1970) }
    }
}

/// A store with no sleep and nothing to ask: what tests that aren't about sleep run on.
final class NoSleepHealthStore: SleepHealthStore {
    nonisolated deinit {}
    func requestReadAccess() async throws {}
    func asleep(from start: Date, to end: Date) async throws -> [SleepInterval] { [] }
}
