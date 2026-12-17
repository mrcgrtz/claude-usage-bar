import Foundation

// MARK: - History

/// The usage of each update in the last 30 days. The history stays on the Mac, in Application Support.
@MainActor
final class HistoryStore: ObservableObject {
    /// One update: the used percentage of each limit, keyed by `Rule.Limit.rawValue`.
    struct Sample: Codable, Equatable {
        let date: Date
        let percents: [String: Double]
    }

    /// A point in a chart. Points with the same segment are connected by a line.
    struct Point: Identifiable, Equatable {
        let date: Date
        let percent: Double
        let segment: Int

        var id: Date { date }
    }

    static let keptDays = 30
    /// A longer gap means that the app did not run, so the chart does not draw a line across it.
    static let maxGap: TimeInterval = 3 * 60 * 60

    @Published private(set) var samples: [Sample]
    private let file: URL?

    /// Without a file, the history is only in memory, for the tests.
    init(file: URL? = HistoryStore.defaultFile) {
        self.file = file
        samples = file.flatMap { try? Data(contentsOf: $0) }
            .flatMap { try? JSONDecoder().decode([Sample].self, from: $0) } ?? []
    }

    static var defaultFile: URL? {
        FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first?
            .appendingPathComponent("ClaudeUsageBar/history.json")
    }

    /// Adds the usage of an update and removes the samples that are older than 30 days.
    func record(_ usage: Usage, at date: Date = Date()) {
        var percents: [String: Double] = [:]
        for limit in Rule.Limit.allCases {
            percents[limit.rawValue] = usage.percent(limit)
        }
        guard !percents.isEmpty else { return }
        let oldest = date.addingTimeInterval(-Double(Self.keptDays) * 24 * 60 * 60)
        samples = samples.filter { $0.date >= oldest } + [Sample(date: date, percents: percents)]
        save()
    }

    /// The points of a limit since a date. A gap of more than 3 hours starts a new segment.
    ///
    /// With a bucket, the rising samples in each bucket of that length become one point: the sample with the
    /// highest value, at its own time. Long ranges then have fewer points, so their lines can curve, and peaks
    /// stay. The usage only goes down when the limit resets, so a lower sample keeps a point of its own,
    /// and the chart shows how low the usage went after the reset.
    func points(_ limit: Rule.Limit, since start: Date, bucket: TimeInterval? = nil) -> [Point] {
        var points: [Point] = []
        var segment = 0
        var previous: Date?
        // Whether the next sample can join the last point.
        var canJoin = false
        for sample in samples where sample.date >= start {
            guard let percent = sample.percents[limit.rawValue] else { continue }
            if let previous, sample.date.timeIntervalSince(previous) > Self.maxGap {
                segment += 1
            }
            previous = sample.date
            let point = Point(date: sample.date, percent: percent, segment: segment)
            if let bucket, canJoin, let last = points.last, last.segment == segment, percent >= last.percent,
               Self.bucketIndex(last.date, bucket) == Self.bucketIndex(sample.date, bucket) {
                if percent > last.percent {
                    points[points.count - 1] = point
                }
                continue
            }
            let isReset = points.last.map { $0.segment == segment && percent < $0.percent } ?? false
            points.append(point)
            canJoin = !isReset
        }
        return points
    }

    /// Buckets start at fixed times, for example on the hour, so that they stay the same as time passes.
    private static func bucketIndex(_ date: Date, _ bucket: TimeInterval) -> Int {
        Int((date.timeIntervalSinceReferenceDate / bucket).rounded(.down))
    }

    private func save() {
        guard let file else { return }
        do {
            let folder = file.deletingLastPathComponent()
            try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
            try JSONEncoder().encode(samples).write(to: file, options: .atomic)
        } catch {
            // The history is a convenience. A failed save must not stop the app.
        }
    }
}
