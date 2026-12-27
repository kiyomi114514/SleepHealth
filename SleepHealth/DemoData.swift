import Foundation

enum DemoData {
    private static let missingNightOffsets: Set<Int> = [4, 23, 48, 65]
    private static let deepCycleBases = [30, 24, 16, 8, 0]

    static func generate(calendar: Calendar) -> (end: Date, sessions: [SleepSession]) {
        var gregorian = Calendar(identifier: .gregorian)
        gregorian.timeZone = calendar.timeZone

        let endComponents = DateComponents(year: 2026, month: 12, day: 27)
        let end = gregorian.startOfDay(
            for: gregorian.date(from: endComponents) ?? Date(timeIntervalSinceReferenceDate: 0)
        )

        var sessions: [SleepSession] = []
        sessions.reserveCapacity(200)

        for i in -30...89 {
            let dayOffset = i - 89
            let dayStart = gregorian.startOfDay(
                for: gregorian.date(byAdding: .day, value: dayOffset, to: end)
                    ?? end.addingTimeInterval(TimeInterval(dayOffset) * 86_400)
            )
            // Gregorian Calendar weekday: 1 = Sunday, 7 = Saturday (matches JS getUTCDay() == 0 || 6).
            let weekday = gregorian.component(.weekday, from: dayStart)
            let isWeekend = weekday == 1 || weekday == 7
            let k = 89 - i

            if let nightSession = makeNightSession(
                index: i,
                offsetFromEnd: k,
                isWeekend: isWeekend,
                dayStart: dayStart
            ) {
                sessions.append(nightSession)
            }

            let napEntries = makeNapEntries(index: i, offsetFromEnd: k)
            for (fromMinutes, lengthMinutes) in napEntries where lengthMinutes > 0 {
                let start = date(atMinutes: fromMinutes, from: dayStart)
                let end = date(atMinutes: fromMinutes + lengthMinutes, from: dayStart)
                let segment = SleepSegment(start: start, end: end, stage: .unspecified)
                sessions.append(SleepSession(segments: [segment], kind: .nap))
            }
        }

        return (end: end, sessions: sessions)
    }

    private static func makeNightSession(
        index i: Int,
        offsetFromEnd k: Int,
        isWeekend: Bool,
        dayStart: Date
    ) -> SleepSession? {
        if missingNightOffsets.contains(k) {
            return nil
        }

        var seed: Int64 = 19_754 + Int64(i) * 613
        func pick(_ upperBound: Int) -> Int {
            seed = (seed * 16_807) % 2_147_483_647
            return Int(seed % Int64(upperBound))
        }

        let isLate = k == 2 || i % 11 == 0
        let isBroken = k == 3 || i % 13 == 0

        let start: Int
        if k == 0 {
            start = -18
        } else if isLate {
            start = 99 + pick(43)
        } else {
            start = pick(81) - 52 + (isWeekend ? 30 : 0)
        }

        let total: Int
        if k == 0 {
            total = 462
        } else if isLate {
            total = 305 + pick(43)
        } else if isBroken {
            total = 375 + pick(28)
        } else {
            total = 400 + pick(65) + (isWeekend ? 32 : 0)
        }

        let gaps: [Int]
        if k == 0 {
            gaps = [4, 11, 7]
        } else if isBroken {
            gaps = [12, 9, 24, 8, 6]
        } else {
            let firstGap = 2 + pick(7)
            let secondGap = 4 + pick(9)
            gaps = [firstGap, secondGap]
        }

        var cursor = start
        var used = 0
        var segments: [SleepSegment] = []
        segments.reserveCapacity(24)

        func add(_ stage: SleepStage, _ length: Int) {
            guard length > 0 else { return }
            let segmentStart = date(atMinutes: cursor, from: dayStart)
            let segmentEnd = date(atMinutes: cursor + length, from: dayStart)
            if let last = segments.last, last.stage == stage, last.end == segmentStart {
                segments[segments.count - 1] = SleepSegment(
                    start: last.start,
                    end: segmentEnd,
                    stage: stage
                )
            } else {
                segments.append(SleepSegment(start: segmentStart, end: segmentEnd, stage: stage))
            }
            cursor += length
        }

        for j in 0..<5 {
            let block = j == 4 ? (total - used) : (total / 5) + pick(15) - 7
            used += block

            let deep = deepCycleBases[j] + (j < 4 ? pick(6) : 0)
            let rem = min(9 + j * 5 + pick(6), block - deep - 2)
            let core = block - deep - rem

            let firstCore = Int((Double(core) * 0.45).rounded(.down))
            add(.core, firstCore)
            add(.deep, deep)
            add(.core, core - firstCore)

            if j == 4, gaps.indices.contains(4), gaps[4] > 0 {
                add(.awake, gaps[4])
            }
            add(.rem, rem)
            if j < 4, gaps.indices.contains(j), gaps[j] > 0 {
                add(.awake, gaps[j])
            }
        }

        guard !segments.isEmpty else { return nil }
        return SleepSession(segments: segments, kind: .main)
    }

    private static func makeNapEntries(index i: Int, offsetFromEnd k: Int) -> [(Int, Int)] {
        if k == 0 {
            return [(804, 26), (982, 12)]
        } else if k == 1 || k == 4 || i % 3 == 0 {
            return [(797, 24)]
        } else if k % 7 == 0 {
            return [(780, 22), (940, 17)]
        } else {
            return []
        }
    }

    private static func date(atMinutes offset: Int, from dayStart: Date) -> Date {
        dayStart.addingTimeInterval(TimeInterval(offset) * 60)
    }
}
