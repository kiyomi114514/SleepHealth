import Foundation
import HealthKit

struct HealthReader {
    typealias Failure = HealthReadFailure

    func read(ask: Bool, now: Date, calendar: Calendar) async throws -> [SleepSession] {
        guard HKHealthStore.isHealthDataAvailable() else { throw Failure.unavailable }
        let health = HKHealthStore()
        let type = HKCategoryType(.sleepAnalysis)
        if ask {
            do {
                try await health.requestAuthorization(toShare: [], read: [type])
            } catch {
                throw Failure.classify(error, requesting: true)
            }
        }
        let from = calendar.date(byAdding: .day, value: -121, to: calendar.startOfDay(for: now))!
        let period = HKQuery.predicateForSamples(withStart: from, end: now, options: .strictEndDate)
        let query = HKSampleQueryDescriptor(
            predicates: [.categorySample(type: type, predicate: period)], sortDescriptors: []
        )
        let samples: [HKCategorySample]
        do {
            samples = try await query.result(for: health)
        } catch {
            throw Failure.classify(error, requesting: false)
        }
        let segments = samples.compactMap { sample -> SleepSegment? in
            let stage: SleepStage
            switch HKCategoryValueSleepAnalysis(rawValue: sample.value) {
            case .asleepUnspecified: stage = .unspecified
            case .asleepCore: stage = .core
            case .asleepDeep: stage = .deep
            case .asleepREM: stage = .rem
            case .awake: stage = .awake
            default: return nil // inBed alone is not evidence of sleep.
            }
            return SleepSegment(start: sample.startDate, end: sample.endDate, stage: stage)
        }
        return SleepAnalysis.classify(segments, calendar: calendar)
    }
}
