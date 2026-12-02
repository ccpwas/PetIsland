import Foundation

enum PetSpecies: String, Codable, CaseIterable, Identifiable, Sendable {
    case orangeCat
    case pomeranian
    case shibaInu
    case felisCatus

    var id: String { rawValue }

    var displayName: String {
        switch self {
        case .orangeCat: return "Orange Cat"
        case .pomeranian: return "Creamy Pomeranian"
        case .shibaInu: return "Shiba Inu"
        case .felisCatus: return "Felis catus"
        }
    }

    var shortName: String {
        switch self {
        case .orangeCat: return "Orange Cat"
        case .pomeranian: return "Pomeranian"
        case .shibaInu: return "Shiba Inu"
        case .felisCatus: return "Felis catus"
        }
    }
}

enum PetLifeStage: String, Sendable {
    case baby       // 0 ... 90 days (0–3 months)
    case young      // 91 ... 364 days (3–12 months)
    case adult      // 1 ... 6 years (full-grown prime)
    case senior     // 7+ years (growing old)

    var label: String {
        switch self {
        case .baby: return "Baby"
        case .young: return "Young"
        case .adult: return "Adult"
        case .senior: return "Senior"
        }
    }
}

enum PetMood: String, Sendable {
    case happy
    case content
    case hungry
    case sleepy
    case dirty
    case messy
}

enum MusicMood: String, Sendable {
    case upbeat     // High BPM / Pop, Dance, Rock, EDM, Hip-Hop -> energetic bounce on beat
    case chill      // Mid BPM / Lo-Fi, Jazz, R&B, Indie, Acoustic -> cozy rhythmic bob
    case emotional  // Slow BPM / Classical, Ballad, Ambient, Piano -> sits facing user, gentle sway
}

struct MusicTrackInfo: Equatable, Sendable {
    var title: String = ""
    var artist: String = ""
    var genre: String = ""
    var playerName: String = ""
    var playerBundleID: String = ""
    var isPlaying: Bool = false
    var metadataBPM: Double? = nil
}

enum PetActionAnimation: Equatable, Sendable {
    case none
    case happy
    case loved
    case eating
    case bathing
}

struct PetPoop: Identifiable, Codable, Equatable, Sendable {
    let id: UUID
    /// When `isOnScreen == false`, `x` is normalized `0.10...0.90` in habitat.
    /// When `isOnScreen == true`, `(x, y)` are screen coordinates (SwiftUI top-left origin inside screen frame).
    var x: CGFloat
    var y: CGFloat
    var isOnScreen: Bool

    init(id: UUID = UUID(), x: CGFloat, y: CGFloat = 0, isOnScreen: Bool = false) {
        self.id = id
        self.x = x
        self.y = y
        self.isOnScreen = isOnScreen
    }
}

struct PetSaveData: Codable, Sendable {
    var name: String = "Mochi"
    var species: PetSpecies = .shibaInu

    // Real-life birthday & first-launch setup flag
    var birthDate: Date = Date()
    var hasCompletedSetup: Bool = false

    // Core Stats (0...100)
    var hunger: Double = 80
    var happiness: Double = 85
    var energy: Double = 90
    var cleanliness: Double = 92

    // Daily Feed Rules: max 3/day, 6h cooldown, min 2/day
    var feedsToday: Int = 0
    var lastFeedDate: Date? = nil
    var lastFeedDayKey: String = ""

    // Settings (persisted across restarts & kills)
    var musicReactionEnabled: Bool = false
    var musicAudioOnlyMode: Bool = false
    var pendingMusicPermission: Bool = false

    // Live Position & Mode Persistence
    var petX: CGFloat = 0.50
    var facingRight: Bool = true
    var isFreeOnDesktop: Bool = false
    var desktopX: CGFloat = 400
    var desktopY: CGFloat = 240

    // State
    var isSleeping: Bool = false
    var poops: [PetPoop] = []
    var totalPets: Int = 0
    var totalFeeds: Int = 0
    var bestMiniGameScore: Int = 0
    var lastUpdated: Date = Date()
    var decayPaused: Bool = false

    init() {}

    init(name: String, species: PetSpecies, birthDate: Date = Date(), hasCompletedSetup: Bool = false) {
        self.name = name
        self.species = species
        self.birthDate = birthDate
        self.hasCompletedSetup = hasCompletedSetup
    }

    // Resilient decoder: missing or newly-added keys NEVER wipe existing pet progress!
    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        name = try c.decodeIfPresent(String.self, forKey: .name) ?? "Mochi"
        species = try c.decodeIfPresent(PetSpecies.self, forKey: .species) ?? .shibaInu
        birthDate = try c.decodeIfPresent(Date.self, forKey: .birthDate) ?? Date()
        hasCompletedSetup = try c.decodeIfPresent(Bool.self, forKey: .hasCompletedSetup) ?? false
        hunger = try c.decodeIfPresent(Double.self, forKey: .hunger) ?? 80
        happiness = try c.decodeIfPresent(Double.self, forKey: .happiness) ?? 85
        energy = try c.decodeIfPresent(Double.self, forKey: .energy) ?? 90
        cleanliness = try c.decodeIfPresent(Double.self, forKey: .cleanliness) ?? 92
        feedsToday = try c.decodeIfPresent(Int.self, forKey: .feedsToday) ?? 0
        lastFeedDate = try c.decodeIfPresent(Date.self, forKey: .lastFeedDate)
        lastFeedDayKey = try c.decodeIfPresent(String.self, forKey: .lastFeedDayKey) ?? ""
        musicReactionEnabled = try c.decodeIfPresent(Bool.self, forKey: .musicReactionEnabled) ?? false
        musicAudioOnlyMode = try c.decodeIfPresent(Bool.self, forKey: .musicAudioOnlyMode) ?? false
        pendingMusicPermission = try c.decodeIfPresent(Bool.self, forKey: .pendingMusicPermission) ?? false
        petX = try c.decodeIfPresent(CGFloat.self, forKey: .petX) ?? 0.50
        facingRight = try c.decodeIfPresent(Bool.self, forKey: .facingRight) ?? true
        isFreeOnDesktop = try c.decodeIfPresent(Bool.self, forKey: .isFreeOnDesktop) ?? false
        desktopX = try c.decodeIfPresent(CGFloat.self, forKey: .desktopX) ?? 400
        desktopY = try c.decodeIfPresent(CGFloat.self, forKey: .desktopY) ?? 240
        isSleeping = try c.decodeIfPresent(Bool.self, forKey: .isSleeping) ?? false
        poops = try c.decodeIfPresent([PetPoop].self, forKey: .poops) ?? []
        totalPets = try c.decodeIfPresent(Int.self, forKey: .totalPets) ?? 0
        totalFeeds = try c.decodeIfPresent(Int.self, forKey: .totalFeeds) ?? 0
        bestMiniGameScore = try c.decodeIfPresent(Int.self, forKey: .bestMiniGameScore) ?? 0
        lastUpdated = try c.decodeIfPresent(Date.self, forKey: .lastUpdated) ?? Date()
        decayPaused = try c.decodeIfPresent(Bool.self, forKey: .decayPaused) ?? false
    }
}

enum ParticleKind: Sendable {
    case heart
    case sparkle
    case food
    case bubble
    case zzz
    case star
    case musicNote
    case doubleNote
}

struct FloatingParticle: Identifiable, Sendable {
    let id = UUID()
    let kind: ParticleKind
    var x: CGFloat
    var y: CGFloat
    var opacity: Double = 1.0
    var age: Double = 0
}

struct FallingStar: Identifiable, Sendable {
    let id = UUID()
    var x: CGFloat
    var y: CGFloat
    var speed: CGFloat
    var isGolden: Bool
}
