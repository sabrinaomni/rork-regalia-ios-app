import Foundation

/// On-device ambient soundscape options for Abide stillness sessions.
nonisolated enum StillnessSoundscape: String, CaseIterable, Codable, Identifiable, Sendable {
    case softRain
    case stillnessDrone
    case silence

    var id: String { rawValue }

    var title: String {
        switch self {
        case .softRain: "Soft rain"
        case .stillnessDrone: "Stillness"
        case .silence: "Silence"
        }
    }

    var symbol: String {
        switch self {
        case .softRain: "cloud.rain"
        case .stillnessDrone: "waveform"
        case .silence: "speaker.slash"
        }
    }
}

/// Standard duration presets for Abide stillness sessions.
nonisolated enum StillnessDuration: Int, CaseIterable, Codable, Identifiable, Sendable {
    case five = 5
    case ten = 10
    case twenty = 20
    case thirty = 30

    var id: Int { rawValue }

    var shortLabel: String { "\(rawValue) min" }
}

/// User preferences for Abide stillness sessions, stored locally on-device.
nonisolated struct StillnessPreferences: Codable, Hashable, Sendable {
    var durationMinutes: Int = StillnessDuration.ten.rawValue
    var soundscape: StillnessSoundscape = .softRain
    var hapticBreathing: Bool = true
}

/// One completed stillness session, stored locally on-device.
nonisolated struct StillnessEntry: Identifiable, Codable, Hashable, Sendable {
    let id: UUID
    let completedAt: Date
    let minutes: Int
    let anchorTitle: String
    let verseReference: String
    let soundscape: StillnessSoundscape

    init(
        id: UUID = UUID(),
        completedAt: Date = Date(),
        minutes: Int,
        anchorTitle: String,
        verseReference: String,
        soundscape: StillnessSoundscape
    ) {
        self.id = id
        self.completedAt = completedAt
        self.minutes = minutes
        self.anchorTitle = anchorTitle
        self.verseReference = verseReference
        self.soundscape = soundscape
    }
}

/// Local memory progress for a single verse in Hold the Word.
nonisolated struct VerseMemoryProgress: Identifiable, Codable, Hashable, Sendable {
    let id: String
    var practiceCount: Int
    /// 0 = read, 1...3 = word fade stages, 4 = first letters.
    var highestStage: Int
    var isHeldInHeart: Bool
    var lastPractisedAt: Date
}

/// A verse paired with its display category and tag for Hold the Word and Abide pickers.
nonisolated struct ScriptureCatalogItem: Identifiable, Hashable, Sendable {
    let verse: Verse
    let category: String
    let tag: String

    var id: String { verse.id }
}
