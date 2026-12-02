import Combine
import Foundation
import SwiftUI

@MainActor
final class PetEngine: ObservableObject {
    static let feedHungerThreshold: Double = 20.0          // Ceiling of Box 1 (<= 20%, 1 box)
    static let hungerDecayPerHour: Double = 12.5           // 100% -> 20% in ~6.4 hours (~2-3 meals/day)
    static let bathCleanlinessThreshold: Double = 40.0     // Ceiling of Box 2 (<= 40%, 2 boxes)
    static let cleanlinessDecayPerDay: Double = 6.0        // 100% -> 40% in ~10 days
    static let escapeDragThresholdSeconds: TimeInterval = 7.0

    @Published var data: PetSaveData
    @Published var animFrame: Int = 0
    @Published var localHourFloat: Double = PetEngine.currentLocalHourFloat()
    @Published var petX: CGFloat = 0.50         // Normalized 0.12 ... 0.88 inside habitat
    @Published var petDragY: CGFloat = 0        // Vertical air offset when dragged into the sky (<= 0)
    @Published var petHopY: CGFloat = 0         // Vertical hop offset
    @Published var facingRight: Bool = true
    @Published var isMoving: Bool = false
    @Published var isFacingUser: Bool = false
    @Published var actionAnim: PetActionAnimation = .none
    @Published var statusBanner: String? = nil
    @Published var particles: [FloatingParticle] = []

    // Native Music Player Reactivity (Live BPM & Mood)
    let musicReactor = MusicReactor()
    @Published var isVibingToMusic: Bool = false
    @Published var activeMusicMood: MusicMood = .chill
    @Published var activeMusicBPM: Double = 108.0
    @Published var isMusicPlaying: Bool = false
    private var vibeEndTime: Date = .distantPast
    private var nextVibeStartTime: Date = .distantPast
    private var musicBeatCounter: Int = 0

    // Dragging & 7-Second Easter Egg (Desktop Roaming)
    @Published var isDraggingInHabitat: Bool = false
    @Published var isFreeOnDesktop: Bool = false
    @Published var isDraggingOnDesktop: Bool = false
    @Published var desktopPos: CGPoint = CGPoint(x: 400, y: 240)
    var desktopBounds: CGSize = CGSize(width: 1440, height: 900)

    // Inline Star-Catch Minigame state
    @Published var isPlayingMiniGame: Bool = false
    @Published var miniGameStars: [FallingStar] = []
    @Published var miniGameScore: Int = 0
    @Published var miniGameTimeLeft: Double = 0

    private var simTimer: Timer?
    private var animTimer: Timer?
    private var wanderTargetX: CGFloat = 0.50
    private var wanderPauseTicks: Int = 24
    private var desktopTarget: CGPoint = CGPoint(x: 500, y: 320)
    private var desktopPauseTicks: Int = 20
    private var habitatDragStart: Date? = nil
    private var lastMiniGameMoveTime: Date = .distantPast
    private var lastHoverPetTime: Date = .distantPast
    private var autoWakeWhenRested: Bool = true
    private var actionClearTask: Task<Void, Never>?
    private var bannerClearTask: Task<Void, Never>?
    private var tickCount: Int = 0

    private let saveURL: URL
    private static let defaultsSaveKey = "PetIsland_SaveData_v1"

    init() {
        let appSupport = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first!
        let dir = appSupport.appendingPathComponent("PetIsland", isDirectory: true)
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        self.saveURL = dir.appendingPathComponent("save.json")

        let rawData: Data? = (try? Data(contentsOf: saveURL)) ?? UserDefaults.standard.data(forKey: Self.defaultsSaveKey)

        if let raw = rawData,
           var loaded = try? JSONDecoder().decode(PetSaveData.self, from: raw) {
            let elapsed = max(0, Date().timeIntervalSince(loaded.lastUpdated))
            if !loaded.decayPaused && elapsed > 30 {
                let hours = min(elapsed / 3600.0, 24.0)
                loaded.hunger = max(0, loaded.hunger - hours * Self.hungerDecayPerHour)
                loaded.happiness = max(20, loaded.happiness - hours * 2.5)
                loaded.cleanliness = max(0, loaded.cleanliness - (elapsed / 86400.0) * Self.cleanlinessDecayPerDay)
                if loaded.isSleeping {
                    loaded.energy = min(100, loaded.energy + hours * 25.0)
                } else {
                    loaded.energy = max(10, loaded.energy - hours * 8.0)
                }
            }
            loaded.lastUpdated = Date()
            self.data = loaded
            self.petX = min(0.90, max(0.10, loaded.petX))
            self.wanderTargetX = self.petX
            self.facingRight = loaded.facingRight
            self.isFreeOnDesktop = loaded.isFreeOnDesktop
            self.desktopPos = CGPoint(x: loaded.desktopX, y: loaded.desktopY)
            self.desktopTarget = self.desktopPos
        } else {
            var fresh = PetSaveData()
            fresh.lastFeedDayKey = Self.dayKey(for: Date())
            self.data = fresh
        }

        checkDailyRollover()
        setupMusicCallbacks()
        save()
        startTimers()
    }

    // MARK: - Music Reactivity Wiring

    private func setupMusicCallbacks() {
        musicReactor.onTrackStarted = { [weak self] track, mood in
            guard let self else { return }
            self.isMusicPlaying = true
            self.activeMusicMood = mood
            self.startMusicVibeBurst(duration: Double.random(in: 10...14))
            if !track.title.isEmpty {
                self.showBanner("♪ \(track.title)")
            }
        }

        musicReactor.onLiveBeat = { [weak self] bpm, intensity, mood in
            guard let self else { return }
            self.isMusicPlaying = true
            self.activeMusicBPM = bpm
            self.activeMusicMood = mood
            self.handleLiveMusicBeat(bpm: bpm, intensity: intensity, mood: mood)
        }

        musicReactor.onPlaybackStopped = { [weak self] in
            guard let self else { return }
            self.isMusicPlaying = false
            self.isVibingToMusic = false
        }
    }

    func setMusicReactionEnabled(_ enabled: Bool, audioOnlyMode: Bool = false, announce: Bool = true) {
        data.musicReactionEnabled = enabled
        data.musicAudioOnlyMode = enabled ? audioOnlyMode : false
        data.pendingMusicPermission = false
        save()
        if enabled {
            musicReactor.start(audioOnlyMode: audioOnlyMode)
            if announce {
                showBanner(audioOnlyMode ? "Music Reaction ON (Audio-Only) ♪" : "Music Reaction ON ♪")
            }
        } else {
            musicReactor.stop()
            isMusicPlaying = false
            isVibingToMusic = false
            if announce {
                showBanner("Music Reaction OFF")
            }
        }
    }

    func setPendingMusicPermission(_ pending: Bool) {
        data.pendingMusicPermission = pending
        save()
    }

    private func startMusicVibeBurst(duration: TimeInterval) {
        let now = Date()
        isVibingToMusic = true
        vibeEndTime = now.addingTimeInterval(duration)
        nextVibeStartTime = vibeEndTime.addingTimeInterval(Double.random(in: 20...34))
        musicBeatCounter = 0
    }

    private func handleLiveMusicBeat(bpm: Double, intensity: Double, mood: MusicMood) {
        guard data.musicReactionEnabled, !data.isSleeping, !isPlayingMiniGame else {
            isVibingToMusic = false
            return
        }

        let now = Date()
        if now <= vibeEndTime {
            isVibingToMusic = true
        } else if now >= nextVibeStartTime {
            startMusicVibeBurst(duration: Double.random(in: 8...12))
        } else {
            isVibingToMusic = false
            return
        }

        musicBeatCounter += 1

        switch mood {
        case .upbeat:
            // Energetic bounce right on the beat!
            let boost = min(3.0, intensity * 3.0)
            petHopY = -CGFloat(5.5 + boost)
            if musicBeatCounter % 4 == 0 && !isDraggingInHabitat && !isDraggingOnDesktop {
                facingRight.toggle()
            }
            if musicBeatCounter % 2 == 0 {
                spawnParticles(musicBeatCounter % 4 == 0 ? .doubleNote : .musicNote, count: 1)
            }

        case .chill:
            // Gentle rhythmic bob with soft notes
            petHopY = -3.2
            if musicBeatCounter % 3 == 0 {
                spawnParticles(.doubleNote, count: 1)
            }

        case .emotional:
            // Sits facing the user, swaying softly with tender hearts & notes
            if !isDraggingInHabitat && !isDraggingOnDesktop {
                isMoving = false
                isFacingUser = true
            }
            petHopY = -1.8
            if musicBeatCounter % 4 == 0 {
                spawnParticles(musicBeatCounter % 8 == 0 ? .heart : .musicNote, count: 1)
            }
        }
    }

    // MARK: - Real-Life Age & Day-by-Day Growth

    var ageInDays: Int {
        let cal = Calendar.current
        let startBirth = cal.startOfDay(for: data.birthDate)
        let startToday = cal.startOfDay(for: Date())
        let days = cal.dateComponents([.day], from: startBirth, to: startToday).day ?? 0
        return max(0, days)
    }

    var ageBadgeText: String {
        let d = ageInDays
        if d == 0 { return "Day 1" }
        if d < 30 { return "\(d)d" }
        if d < 365 {
            let months = d / 30
            return "\(months)mo"
        }
        let years = d / 365
        let remMonths = (d % 365) / 30
        return remMonths > 0 ? "\(years)y \(remMonths)m" : "\(years)y"
    }

    var birthDateFormatted: String {
        let fmt = DateFormatter()
        fmt.dateStyle = .medium
        fmt.timeStyle = .none
        return fmt.string(from: data.birthDate)
    }

    var lifeStage: PetLifeStage {
        let d = ageInDays
        switch d {
        case 0...90: return .baby          // 0–3 months
        case 91...364: return .young       // 3–12 months
        case 365...2554: return .adult     // 1–6 years
        default: return .senior            // 7+ years
        }
    }

    /// Day-by-day realistic physical growth:
    /// - Days 0..90 (0–3 months): newborn baby size (1.55) growing smoothly to 2.05
    /// - Days 91..364 (3–12 months): growing smoothly from 2.05 to full adult size 2.70
    /// - 1+ year: full-grown adult size (2.70)
    var habitatPixelSize: CGFloat {
        let d = Double(ageInDays)
        if d <= 90 {
            return CGFloat(1.55 + (d / 90.0) * 0.50)
        } else if d < 365 {
            let t = (d - 90.0) / 275.0
            return CGFloat(2.05 + t * 0.65)
        } else {
            return 2.70
        }
    }

    /// Subtle aging silvering as pet grows old (7+ years).
    var agingLevel: Int {
        let years = Double(ageInDays) / 365.0
        switch years {
        case ..<7.0: return 0
        case 7.0..<10.0: return 1
        case 10.0..<13.0: return 2
        default: return 3
        }
    }

    var habitatPoops: [PetPoop] {
        data.poops.filter { !$0.isOnScreen }
    }

    var screenPoops: [PetPoop] {
        data.poops.filter { $0.isOnScreen }
    }

    // MARK: - First-Launch Setup & Birthday

    func completeSetup(name: String, species: PetSpecies, birthDate: Date) {
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        data.name = trimmed.isEmpty ? "Mochi" : String(trimmed.prefix(16))
        data.species = species
        data.birthDate = min(birthDate, Date())
        data.hasCompletedSetup = true
        data.lastFeedDayKey = Self.dayKey(for: Date())
        isFreeOnDesktop = false
        petX = 0.50
        isFacingUser = true
        triggerAction(.loved, duration: 1.4)
        spawnParticles(.heart, count: 4)
        spawnParticles(.sparkle, count: 3)
        showBanner("Welcome, \(data.name)! (\(ageBadgeText))")
        save()
    }

    func setBirthDate(_ date: Date) {
        data.birthDate = min(date, Date())
        showBanner("Birthday set to \(birthDateFormatted) (\(ageBadgeText))")
        save()
    }

    func startNewPetSetup() {
        isPlayingMiniGame = false
        isFreeOnDesktop = false
        miniGameStars = []
        let keepMusicEnabled = data.musicReactionEnabled
        let keepAudioOnly = data.musicAudioOnlyMode
        var fresh = PetSaveData(name: data.name, species: data.species, birthDate: Date(), hasCompletedSetup: false)
        fresh.lastFeedDayKey = Self.dayKey(for: Date())
        fresh.musicReactionEnabled = keepMusicEnabled
        fresh.musicAudioOnlyMode = keepAudioOnly
        data = fresh
        particles = []
        petX = 0.50
        petDragY = 0
        isMoving = false
        isFacingUser = true
        save()
    }

    // MARK: - Feed & Bath Availability

    var canFeedNow: Bool {
        data.hunger <= Self.feedHungerThreshold
    }

    var feedButtonTitle: String {
        "Feed"
    }

    var canBatheNow: Bool {
        data.cleanliness <= Self.bathCleanlinessThreshold
    }

    var bathButtonTitle: String {
        "Bath"
    }

    var mood: PetMood {
        if !data.poops.isEmpty { return .messy }
        if data.cleanliness <= Self.bathCleanlinessThreshold { return .dirty }
        if data.isSleeping || data.energy <= 20 { return .sleepy }
        if data.hunger <= Self.feedHungerThreshold { return .hungry }
        if data.happiness >= 75 && data.hunger >= 60 { return .happy }
        return .content
    }

    var currentSpriteKeyAndRows: (String, [String]) {
        let state: String
        if data.isSleeping {
            state = "sleep"
        } else if actionAnim == .happy || actionAnim == .loved || actionAnim == .eating || actionAnim == .bathing {
            state = "happy"
        } else if isVibingToMusic && activeMusicMood == .upbeat {
            state = "happy"
        } else if isVibingToMusic && activeMusicMood == .emotional {
            state = "front"
        } else if isMoving {
            state = (animFrame % 2 == 1) ? "idle2" : "idle1"
        } else if isFacingUser {
            state = "front"
        } else {
            state = "idle1"
        }
        return PixelSprites.petSprite(species: data.species, state: state)
    }

    // MARK: - Habitat Dragging & 7-Second Escape Easter Egg

    func updateHabitatDrag(normalizedX: CGFloat, airOffsetY: CGFloat, screenPoint: CGPoint) {
        guard !isPlayingMiniGame && !isFreeOnDesktop else { return }
        if !isDraggingInHabitat {
            isDraggingInHabitat = true
            habitatDragStart = Date()
            isMoving = false
            isFacingUser = false
        }

        let clamped = min(0.90, max(0.10, normalizedX))
        if abs(clamped - petX) > 0.004 {
            facingRight = clamped >= petX
        }
        petX = clamped
        petDragY = min(0, max(-44, airOffsetY))

        if let start = habitatDragStart, Date().timeIntervalSince(start) >= Self.escapeDragThresholdSeconds {
            triggerDesktopEscape(at: screenPoint)
        }
    }

    func endHabitatDrag() {
        isDraggingInHabitat = false
        habitatDragStart = nil
        wanderTargetX = petX
        wanderPauseTicks = 18
        isMoving = false
        save()
    }

    private func triggerDesktopEscape(at screenPoint: CGPoint) {
        isDraggingInHabitat = false
        habitatDragStart = nil
        petDragY = 0
        isFreeOnDesktop = true
        isDraggingOnDesktop = false
        data.isSleeping = false
        isMoving = false
        isFacingUser = true

        let safeX = min(max(60, screenPoint.x), max(120, desktopBounds.width - 60))
        let safeY = min(max(120, screenPoint.y), max(180, desktopBounds.height - 60))
        desktopPos = CGPoint(x: safeX, y: safeY)
        desktopTarget = CGPoint(
            x: CGFloat.random(in: 100...max(160, desktopBounds.width - 100)),
            y: CGFloat.random(in: 140...max(200, desktopBounds.height - 100))
        )
        desktopPauseTicks = 25
        triggerAction(.happy, duration: 1.2)
        showBanner("\(data.name) escaped onto your screen!")
        save()
    }

    // MARK: - Desktop Roaming Drag & Return to Island

    func updateDesktopDrag(to point: CGPoint) {
        guard isFreeOnDesktop else { return }
        isDraggingOnDesktop = true
        isMoving = false
        isFacingUser = false
        if abs(point.x - desktopPos.x) > 1.5 {
            facingRight = point.x >= desktopPos.x
        }
        desktopPos = CGPoint(
            x: min(max(30, point.x), max(80, desktopBounds.width - 30)),
            y: min(max(20, point.y), max(80, desktopBounds.height - 30))
        )
    }

    func endDesktopDrag(droppedInIsland: Bool) {
        isDraggingOnDesktop = false
        if droppedInIsland {
            returnToIslandFromDesktop()
        } else {
            desktopTarget = desktopPos
            desktopPauseTicks = 24
            save()
        }
    }

    func returnToIslandFromDesktop() {
        isFreeOnDesktop = false
        isDraggingOnDesktop = false
        petX = 0.50
        wanderTargetX = 0.50
        wanderPauseTicks = 20
        isMoving = false
        isFacingUser = true

        var broughtCount = 0
        for i in data.poops.indices where data.poops[i].isOnScreen {
            data.poops[i].isOnScreen = false
            data.poops[i].x = CGFloat.random(in: 0.14...0.86)
            data.poops[i].y = 0
            broughtCount += 1
        }

        triggerAction(.happy, duration: 1.0)
        spawnParticles(.sparkle, count: 4)
        if broughtCount > 0 {
            showBanner("Welcome back! (+\(broughtCount) mess brought in)")
        } else {
            showBanner("\(data.name) is back home!")
        }
        save()
    }

    // MARK: - Player Actions

    func feed() {
        guard !isPlayingMiniGame else { return }

        if data.isSleeping {
            showBanner("Shh... \(data.name) is sleeping!")
            return
        }
        guard data.hunger <= Self.feedHungerThreshold else {
            showBanner("Still full! Feed unlocks at 1 box (20%)")
            return
        }

        data.feedsToday += 1
        data.lastFeedDate = Date()
        data.lastFeedDayKey = Self.dayKey(for: Date())
        data.hunger = 100
        data.happiness = min(100, data.happiness + 8)
        data.totalFeeds += 1

        triggerAction(.eating, duration: 1.1)
        spawnParticles(.food, count: 2)
        spawnParticles(.heart, count: 1)
        showBanner("Full belly! Yum!")
        save()
    }

    func pet() {
        guard !isPlayingMiniGame else { return }
        if data.isSleeping {
            data.happiness = min(100, data.happiness + 4)
            spawnParticles(.heart, count: 2)
            showBanner("Sweet dreams...")
            save()
            return
        }

        data.happiness = min(100, data.happiness + 12)
        data.totalPets += 1
        triggerAction(.loved, duration: 1.4)
        spawnParticles(.heart, count: 4)
        showBanner("\(data.name) feels loved!")
        save()
    }

    func hoverPet() {
        guard !isPlayingMiniGame && !isDraggingInHabitat && !isDraggingOnDesktop else { return }
        let now = Date()
        guard now.timeIntervalSince(lastHoverPetTime) >= 1.8 else { return }
        lastHoverPetTime = now
        pet()
    }

    func bathe() {
        guard !isPlayingMiniGame else { return }
        if data.isSleeping {
            showBanner("Wake \(data.name) up for bath time!")
            return
        }
        guard data.cleanliness <= Self.bathCleanlinessThreshold else {
            showBanner("Still clean! Bath unlocks at 2 boxes (40%)")
            return
        }

        data.cleanliness = 100
        data.happiness = min(100, data.happiness + 12)
        triggerAction(.bathing, duration: 1.4)
        spawnParticles(.bubble, count: 6)
        spawnParticles(.sparkle, count: 3)
        showBanner("Squeaky clean! Bath time!")
        save()
    }

    func toggleSleep() {
        guard !isPlayingMiniGame else { return }
        data.isSleeping.toggle()
        if data.isSleeping {
            isMoving = false
            isFacingUser = false
            // Only auto-wake when full if she actually started the nap needing rest;
            // if already rested, let her enjoy a cozy nap until you click Wake!
            autoWakeWhenRested = data.energy < 95.0
            spawnParticles(.zzz, count: 2)
            showBanner(autoWakeWhenRested ? "Goodnight, \(data.name)..." : "\(data.name) is taking a cozy nap...")
        } else {
            autoWakeWhenRested = true
            triggerAction(.happy, duration: 0.8)
            showBanner("Good morning, \(data.name)!")
        }
        save()
    }

    func cleanPoop(id: UUID) {
        guard let idx = data.poops.firstIndex(where: { $0.id == id }) else { return }
        let removed = data.poops.remove(at: idx)
        data.cleanliness = min(100, data.cleanliness + 8)
        data.happiness = min(100, data.happiness + 6)
        triggerAction(.happy, duration: 0.8)
        if !removed.isOnScreen {
            spawnParticleAt(kind: .sparkle, x: removed.x, y: 0.72)
            spawnParticleAt(kind: .sparkle, x: min(0.92, removed.x + 0.04), y: 0.65)
        }
        let remaining = data.poops.count
        showBanner(remaining > 0 ? "Cleaned 1! (\(remaining) left)" : "All spotless!")
        save()
    }

    func selectSpecies(_ species: PetSpecies) {
        data.species = species
        triggerAction(.happy, duration: 0.9)
        spawnParticles(.sparkle, count: 4)
        showBanner("Switched to \(species.displayName)!")
        save()
    }

    // MARK: - Inline Star-Catch Minigame

    func startMiniGame() {
        if isFreeOnDesktop {
            returnToIslandFromDesktop()
        }
        if data.isSleeping {
            showBanner("Wake \(data.name) up first!")
            return
        }
        if data.energy < 15 {
            showBanner("\(data.name) is too tired! Nap first.")
            return
        }

        isPlayingMiniGame = true
        isFacingUser = false
        miniGameStars = []
        miniGameScore = 0
        miniGameTimeLeft = 12.0
        showBanner("Catch the falling stars!")
    }

    func movePetInMiniGame(normalizedX: CGFloat) {
        guard isPlayingMiniGame else { return }
        let clamped = min(0.90, max(0.10, normalizedX))
        if abs(clamped - petX) > 0.004 {
            facingRight = clamped >= petX
            isMoving = true
            lastMiniGameMoveTime = Date()
        }
        petX = clamped
    }

    func catchStarDirectly(_ id: UUID) {
        guard isPlayingMiniGame else { return }
        if let idx = miniGameStars.firstIndex(where: { $0.id == id }) {
            let star = miniGameStars.remove(at: idx)
            scoreStar(star)
        }
    }

    private func scoreStar(_ star: FallingStar) {
        let pts = star.isGolden ? 2 : 1
        miniGameScore += pts
        petHopY = -7
        spawnParticleAt(kind: .sparkle, x: star.x, y: max(0.2, star.y))
    }

    private func finishMiniGame() {
        isPlayingMiniGame = false
        isMoving = false
        miniGameStars = []
        let happyGain = min(30.0, Double(miniGameScore * 4 + 8))
        data.energy = max(5, data.energy - 14)
        data.happiness = min(100, data.happiness + happyGain)
        if miniGameScore > data.bestMiniGameScore {
            data.bestMiniGameScore = miniGameScore
        }
        triggerAction(.happy, duration: 1.4)
        spawnParticles(.sparkle, count: 5)
        showBanner("Fun game! Score: \(miniGameScore)")
        save()
    }

    // MARK: - Utility Actions

    func rename(to newName: String) {
        let trimmed = newName.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }
        data.name = String(trimmed.prefix(16))
        save()
    }

    func toggleDecayPaused() {
        data.decayPaused.toggle()
        showBanner(data.decayPaused ? "Care decay paused" : "Care decay resumed")
        save()
    }

    // MARK: - Daily Rollover

    private func checkDailyRollover() {
        let today = Self.dayKey(for: Date())
        if data.lastFeedDayKey.isEmpty {
            data.lastFeedDayKey = today
            return
        }
        if data.lastFeedDayKey != today {
            data.feedsToday = 0
            data.lastFeedDayKey = today
            save()
        }
    }

    private static func dayKey(for date: Date) -> String {
        let cal = Calendar.current
        let c = cal.dateComponents([.year, .month, .day], from: date)
        return String(format: "%04d-%02d-%02d", c.year ?? 0, c.month ?? 0, c.day ?? 0)
    }

    static func currentLocalHourFloat(for date: Date = Date()) -> Double {
        let cal = Calendar.current
        let c = cal.dateComponents([.hour, .minute, .second], from: date)
        let h = Double(c.hour ?? 12)
        let m = Double(c.minute ?? 0)
        let s = Double(c.second ?? 0)
        return h + (m / 60.0) + (s / 3600.0)
    }

    // MARK: - Timers & Simulation Loop

    private func startTimers() {
        simTimer = Timer.scheduledTimer(withTimeInterval: 1.0, repeats: true) { [weak self] _ in
            Task { @MainActor in
                self?.simulationTick()
            }
        }

        animTimer = Timer.scheduledTimer(withTimeInterval: 0.08, repeats: true) { [weak self] _ in
            Task { @MainActor in
                self?.animationTick()
            }
        }
    }

    private func simulationTick() {
        tickCount += 1
        data.lastUpdated = Date()

        if isVibingToMusic && Date() > vibeEndTime {
            isVibingToMusic = false
        }

        if tickCount % 30 == 0 {
            localHourFloat = Self.currentLocalHourFloat()
        }

        if tickCount % 60 == 0 {
            checkDailyRollover()
            objectWillChange.send() // Refresh real-life day-by-day age across midnight
        }

        if !data.decayPaused && data.hasCompletedSetup && !isPlayingMiniGame {
            let baseHungerDecay = Self.hungerDecayPerHour / 3600.0
            if data.isSleeping {
                data.energy = min(100, data.energy + 2.2)
                data.hunger = max(0, data.hunger - baseHungerDecay * 0.5)
                if tickCount % 3 == 0 {
                    spawnParticles(.zzz, count: 1)
                }
                if autoWakeWhenRested && data.energy >= 100 {
                    data.isSleeping = false
                    showBanner("\(data.name) woke up rested!")
                }
            } else {
                data.hunger = max(0, data.hunger - baseHungerDecay)
                data.energy = max(0, data.energy - 0.035)
                let poopPenalty = Double(data.poops.count) * 0.08
                let baseCleanDecay = Self.cleanlinessDecayPerDay / 86400.0
                data.cleanliness = max(0, data.cleanliness - (baseCleanDecay + poopPenalty * 0.25))
                data.happiness = max(0, data.happiness - (0.05 + poopPenalty))

                let poopInterval = isFreeOnDesktop ? 75 : 220
                if tickCount % poopInterval == 0 && data.poops.count < 5 && data.hunger > 30 {
                    if isFreeOnDesktop {
                        let p = PetPoop(
                            x: desktopPos.x,
                            y: desktopPos.y + 14,
                            isOnScreen: true
                        )
                        data.poops.append(p)
                    } else {
                        let p = PetPoop(
                            x: min(0.88, max(0.12, petX + CGFloat.random(in: -0.06...0.06))),
                            y: 0,
                            isOnScreen: false
                        )
                        data.poops.append(p)
                        showBanner("Oops! Click the mess to clean.")
                    }
                    save()
                }
            }
        }

        if tickCount % 30 == 0 {
            save()
        }
    }

    private func animationTick() {
        let frameRate = lifeStage == .senior ? 2.8 : 4.2
        let nextFrame = Int(Date().timeIntervalSinceReferenceDate * frameRate)
        if nextFrame != animFrame {
            animFrame = nextFrame
        }

        if petHopY < 0 {
            petHopY = min(0, petHopY + 1.4)
        }

        if !isDraggingInHabitat && petDragY < 0 {
            petDragY = min(0, petDragY + 3.6)
        }

        for i in particles.indices {
            particles[i].y -= 0.025
            particles[i].age += 0.08
            particles[i].opacity = max(0, 1.0 - particles[i].age / 1.4)
        }
        particles.removeAll { $0.opacity <= 0.02 }

        if isPlayingMiniGame {
            if Date().timeIntervalSince(lastMiniGameMoveTime) > 0.16 {
                isMoving = false
            }

            miniGameTimeLeft = max(0, miniGameTimeLeft - 0.08)
            if miniGameTimeLeft <= 0 {
                finishMiniGame()
                return
            }

            if Double.random(in: 0...1) < 0.16 && miniGameStars.count < 5 {
                let star = FallingStar(
                    x: CGFloat.random(in: 0.12...0.88),
                    y: 0.05,
                    speed: CGFloat.random(in: 0.024...0.042),
                    isGolden: Double.random(in: 0...1) < 0.25
                )
                miniGameStars.append(star)
            }

            var remaining: [FallingStar] = []
            for var star in miniGameStars {
                star.y += star.speed
                let caught = star.y >= 0.70 && star.y <= 0.96 && abs(star.x - petX) < 0.14
                if caught {
                    scoreStar(star)
                } else if star.y < 1.05 {
                    remaining.append(star)
                }
            }
            miniGameStars = remaining
            return
        }

        if isFreeOnDesktop {
            if data.isSleeping || isDraggingOnDesktop {
                isMoving = false
                return
            }
            if desktopPauseTicks > 0 {
                desktopPauseTicks -= 1
                isMoving = false
            } else {
                let dx = desktopTarget.x - desktopPos.x
                let dy = desktopTarget.y - desktopPos.y
                let dist = hypot(dx, dy)
                if dist < 4.0 {
                    isMoving = false
                    desktopPauseTicks = Int.random(in: 24...65)
                    isFacingUser = Double.random(in: 0...1) < 0.42
                    desktopTarget = CGPoint(
                        x: CGFloat.random(in: 80...max(140, desktopBounds.width - 80)),
                        y: CGFloat.random(in: 120...max(180, desktopBounds.height - 80))
                    )
                } else {
                    let speed: CGFloat = lifeStage == .senior ? 2.2 : 3.5
                    isFacingUser = false
                    isMoving = true
                    if abs(dx) > 0.5 {
                        facingRight = dx > 0
                    }
                    desktopPos.x += (dx / dist) * speed
                    desktopPos.y += (dy / dist) * speed
                }
            }
            return
        }

        if data.isSleeping || isDraggingInHabitat {
            isMoving = false
            return
        }

        if wanderPauseTicks > 0 {
            wanderPauseTicks -= 1
            isMoving = false
        } else {
            let dx = wanderTargetX - petX
            if abs(dx) < 0.012 {
                isMoving = false
                wanderPauseTicks = Int.random(in: 26...64)
                isFacingUser = Double.random(in: 0...1) < 0.42
                wanderTargetX = CGFloat.random(in: 0.14...0.86)
            } else {
                let step: CGFloat = lifeStage == .senior ? 0.005 : 0.0085
                isFacingUser = false
                isMoving = true
                facingRight = dx > 0
                petX += dx > 0 ? step : -step
                if lifeStage != .senior && Int.random(in: 0...32) == 0 && petHopY == 0 {
                    petHopY = -4
                }
            }
        }
    }

    // MARK: - Helpers

    private func triggerAction(_ anim: PetActionAnimation, duration: TimeInterval) {
        actionAnim = anim
        petHopY = -7
        actionClearTask?.cancel()
        actionClearTask = Task {
            try? await Task.sleep(nanoseconds: UInt64(duration * 1_000_000_000))
            if !Task.isCancelled {
                actionAnim = .none
            }
        }
    }

    private func showBanner(_ message: String) {
        statusBanner = message
        bannerClearTask?.cancel()
        bannerClearTask = Task {
            try? await Task.sleep(nanoseconds: 2_800_000_000)
            if !Task.isCancelled {
                statusBanner = nil
            }
        }
    }

    private func spawnParticles(_ kind: ParticleKind, count: Int) {
        for _ in 0..<count {
            let jitterX = CGFloat.random(in: -0.09...0.09)
            let jitterY = CGFloat.random(in: -0.08...0.04)
            spawnParticleAt(kind: kind, x: min(0.92, max(0.08, petX + jitterX)), y: 0.56 + jitterY)
        }
    }

    private func spawnParticleAt(kind: ParticleKind, x: CGFloat, y: CGFloat) {
        particles.append(FloatingParticle(kind: kind, x: x, y: y))
    }

    func save() {
        data.petX = petX
        data.facingRight = facingRight
        data.isFreeOnDesktop = isFreeOnDesktop
        data.desktopX = desktopPos.x
        data.desktopY = desktopPos.y
        data.lastUpdated = Date()
        if let encoded = try? JSONEncoder().encode(data) {
            try? encoded.write(to: saveURL, options: .atomic)
            UserDefaults.standard.set(encoded, forKey: Self.defaultsSaveKey)
        }
    }
}
