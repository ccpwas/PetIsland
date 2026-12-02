import AppKit
import CoreAudio
import CoreGraphics
import CoreMedia
import Foundation
@preconcurrency import ScreenCaptureKit

/// Real-time PCM audio energy & onset/beat analyzer shared by ScreenCaptureKit and CoreAudio Process Tap.
final class LiveBeatAnalyzer: NSObject, SCStreamOutput, @unchecked Sendable {
    private let lock = NSLock()
    private var energyHistory: [Double] = []
    private var beatTimestamps: [TimeInterval] = []
    private var lastBeatTime: TimeInterval = 0
    private var smoothedBPM: Double = 108.0
    private var activeSoundFrames: Int = 0
    private var silentFrames: Int = 0

    var onBeatDetected: (@Sendable (Double, Double) -> Void)?
    var onAudioActivityChanged: (@Sendable (Bool) -> Void)?
    private var lastReportedActive: Bool = false

    func reset() {
        lock.lock()
        energyHistory.removeAll()
        beatTimestamps.removeAll()
        lastBeatTime = 0
        activeSoundFrames = 0
        silentFrames = 0
        lastReportedActive = false
        lock.unlock()
    }

    func processRMS(_ rms: Double) {
        let now = Date().timeIntervalSinceReferenceDate
        var fireBeat: (Double, Double)? = nil
        var activityChange: Bool? = nil

        lock.lock()
        if rms > 0.004 {
            activeSoundFrames += 1
            silentFrames = 0
            if activeSoundFrames >= 8 && !lastReportedActive {
                lastReportedActive = true
                activityChange = true
            }
        } else {
            silentFrames += 1
            activeSoundFrames = 0
            if silentFrames >= 45 && lastReportedActive {
                lastReportedActive = false
                activityChange = false
            }
        }

        energyHistory.append(rms)
        if energyHistory.count > 42 {
            energyHistory.removeFirst()
        }

        if energyHistory.count >= 12 {
            let avg = energyHistory.reduce(0, +) / Double(energyHistory.count)
            let minGap: TimeInterval = 0.27 // Up to ~220 BPM ceiling
            let threshold = max(0.011, avg * 1.36)

            if rms > threshold && (now - lastBeatTime) >= minGap {
                let intensity = min(1.0, (rms / max(avg, 0.001) - 1.0))
                lastBeatTime = now
                beatTimestamps.append(now)
                if beatTimestamps.count > 10 {
                    beatTimestamps.removeFirst()
                }

                if beatTimestamps.count >= 3 {
                    var intervals: [Double] = []
                    for i in 1..<beatTimestamps.count {
                        let dt = beatTimestamps[i] - beatTimestamps[i - 1]
                        if dt >= 0.28 && dt <= 1.50 {
                            intervals.append(dt)
                        }
                    }
                    if !intervals.isEmpty {
                        intervals.sort()
                        let medianIOI = intervals[intervals.count / 2]
                        let instantBPM = min(185.0, max(56.0, 60.0 / medianIOI))
                        smoothedBPM = smoothedBPM * 0.72 + instantBPM * 0.28
                    }
                }
                fireBeat = (smoothedBPM, intensity)
            }
        }
        lock.unlock()

        if let active = activityChange {
            onAudioActivityChanged?(active)
        }
        if let beat = fireBeat {
            onBeatDetected?(beat.0, beat.1)
        }
    }

    func stream(_ stream: SCStream, didOutputSampleBuffer sampleBuffer: CMSampleBuffer, of outputType: SCStreamOutputType) {
        guard outputType == .audio else { return }
        guard CMSampleBufferDataIsReady(sampleBuffer) else { return }
        guard let rms = Self.computeRMS(from: sampleBuffer) else { return }
        processRMS(rms)
    }

    private static func computeRMS(from sampleBuffer: CMSampleBuffer) -> Double? {
        var blockBuffer: CMBlockBuffer?
        var bufferListSize = 0
        let sizeStatus = CMSampleBufferGetAudioBufferListWithRetainedBlockBuffer(
            sampleBuffer,
            bufferListSizeNeededOut: &bufferListSize,
            bufferListOut: nil,
            bufferListSize: 0,
            blockBufferAllocator: nil,
            blockBufferMemoryAllocator: nil,
            flags: 0,
            blockBufferOut: nil
        )
        guard sizeStatus == noErr, bufferListSize > 0 else { return nil }

        let rawPtr = UnsafeMutableRawPointer.allocate(
            byteCount: bufferListSize,
            alignment: MemoryLayout<AudioBufferList>.alignment
        )
        defer { rawPtr.deallocate() }
        let ablPtr = rawPtr.assumingMemoryBound(to: AudioBufferList.self)

        let status = CMSampleBufferGetAudioBufferListWithRetainedBlockBuffer(
            sampleBuffer,
            bufferListSizeNeededOut: nil,
            bufferListOut: ablPtr,
            bufferListSize: bufferListSize,
            blockBufferAllocator: nil,
            blockBufferMemoryAllocator: nil,
            flags: kCMSampleBufferFlag_AudioBufferList_Assure16ByteAlignment,
            blockBufferOut: &blockBuffer
        )
        guard status == noErr else { return nil }

        return computeRMS(from: ablPtr)
    }

    static func computeRMS(from ablPtr: UnsafePointer<AudioBufferList>) -> Double? {
        let buffers = UnsafeMutableAudioBufferListPointer(UnsafeMutablePointer(mutating: ablPtr))
        var sumSquares: Double = 0
        var totalSamples: Int = 0

        for audioBuf in buffers {
            guard let dataPtr = audioBuf.mData, audioBuf.mDataByteSize >= 4 else { continue }
            let count = Int(audioBuf.mDataByteSize) / MemoryLayout<Float>.size
            let floats = dataPtr.assumingMemoryBound(to: Float.self)
            var i = 0
            while i < count {
                let s = Double(floats[i])
                if s.isFinite {
                    sumSquares += s * s
                    totalSamples += 1
                }
                i += 2
            }
        }

        guard totalSamples > 0 else { return nil }
        return sqrt(sumSquares / Double(totalSamples))
    }
}

/// Native macOS 14.2+ CoreAudio Process Tap — works with "System Audio Recording Only" permission
/// (no Screen Recording permission required!), tapping strictly the allowlisted native music apps.
@available(macOS 14.2, *)
final class CoreAudioBeatTap: @unchecked Sendable {
    private var tapID: AudioObjectID = kAudioObjectUnknown
    private var aggregateDeviceID: AudioObjectID = kAudioObjectUnknown
    private var ioProcID: AudioDeviceIOProcID?
    private let queue = DispatchQueue(label: "com.local.PetIsland.coreAudioTap", qos: .userInteractive)

    var isRunning: Bool {
        aggregateDeviceID != kAudioObjectUnknown
    }

    func start(forPIDs pids: [pid_t], analyzer: LiveBeatAnalyzer) -> Bool {
        stop()

        let processObjectIDs = pids.compactMap { Self.audioObjectID(forPID: $0) }
        guard !processObjectIDs.isEmpty else { return false }

        let desc = CATapDescription(monoMixdownOfProcesses: processObjectIDs)
        desc.name = "PetIsland Music Tap"
        desc.isPrivate = true
        desc.muteBehavior = .unmuted

        var newTapID = AudioObjectID(kAudioObjectUnknown)
        let tapStatus = AudioHardwareCreateProcessTap(desc, &newTapID)
        guard tapStatus == noErr, newTapID != kAudioObjectUnknown else {
            return false
        }

        let tapUID = desc.uuid.uuidString
        let aggUID = "com.local.PetIsland.agg.\(UUID().uuidString)"
        let aggDict: [String: Any] = [
            kAudioAggregateDeviceNameKey: "PetIsland Music Tap Device",
            kAudioAggregateDeviceUIDKey: aggUID,
            kAudioAggregateDeviceIsPrivateKey: true,
            kAudioAggregateDeviceIsStackedKey: false,
            kAudioAggregateDeviceTapAutoStartKey: true,
            kAudioAggregateDeviceTapListKey: [
                [
                    kAudioSubTapUIDKey: tapUID,
                    kAudioSubTapDriftCompensationKey: true,
                ]
            ],
        ]

        var newAggID = AudioObjectID(kAudioObjectUnknown)
        let aggStatus = AudioHardwareCreateAggregateDevice(aggDict as CFDictionary, &newAggID)
        guard aggStatus == noErr, newAggID != kAudioObjectUnknown else {
            AudioHardwareDestroyProcessTap(newTapID)
            return false
        }

        var procID: AudioDeviceIOProcID?
        let ioStatus = AudioDeviceCreateIOProcIDWithBlock(&procID, newAggID, queue) { _, inInputData, _, _, _ in
            if let rms = LiveBeatAnalyzer.computeRMS(from: inInputData) {
                analyzer.processRMS(rms)
            }
        }
        guard ioStatus == noErr, let validProcID = procID else {
            AudioHardwareDestroyAggregateDevice(newAggID)
            AudioHardwareDestroyProcessTap(newTapID)
            return false
        }

        let startStatus = AudioDeviceStart(newAggID, validProcID)
        guard startStatus == noErr else {
            AudioDeviceDestroyIOProcID(newAggID, validProcID)
            AudioHardwareDestroyAggregateDevice(newAggID)
            AudioHardwareDestroyProcessTap(newTapID)
            return false
        }

        self.tapID = newTapID
        self.aggregateDeviceID = newAggID
        self.ioProcID = validProcID
        return true
    }

    func stop() {
        if aggregateDeviceID != kAudioObjectUnknown {
            if let procID = ioProcID {
                AudioDeviceStop(aggregateDeviceID, procID)
                AudioDeviceDestroyIOProcID(aggregateDeviceID, procID)
                ioProcID = nil
            }
            AudioHardwareDestroyAggregateDevice(aggregateDeviceID)
            aggregateDeviceID = kAudioObjectUnknown
        }
        if tapID != kAudioObjectUnknown {
            AudioHardwareDestroyProcessTap(tapID)
            tapID = kAudioObjectUnknown
        }
    }

    private static func audioObjectID(forPID pid: pid_t) -> AudioObjectID? {
        var address = AudioObjectPropertyAddress(
            mSelector: kAudioHardwarePropertyTranslatePIDToProcessObject,
            mScope: kAudioObjectPropertyScopeGlobal,
            mElement: kAudioObjectPropertyElementMain
        )
        var mutablePID = pid
        var objID = AudioObjectID(kAudioObjectUnknown)
        var outSize = UInt32(MemoryLayout<AudioObjectID>.size)
        let status = AudioObjectGetPropertyData(
            AudioObjectID(kAudioObjectSystemObject),
            &address,
            UInt32(MemoryLayout<pid_t>.size),
            &mutablePID,
            &outSize,
            &objID
        )
        guard status == noErr, objID != kAudioObjectUnknown else { return nil }
        return objID
    }
}

/// Detects native desktop music players ONLY (strictly excluding web browsers),
/// taps their live audio via ScreenCaptureKit OR CoreAudio Process Tap for real-time BPM & beat pulses,
/// and classifies song emotion/mood for the pet.
@MainActor
final class MusicReactor: ObservableObject {
    /// Strict allowlist of native macOS desktop music player bundle IDs (browsers excluded!).
    static let supportedPlayerBundleIDs: Set<String> = [
        "com.apple.Music",
        "com.spotify.client",
        "com.tidal.desktop",
        "com.netease.163music",
        "com.tencent.QQMusicMac",
        "com.coppertino.Vox",
        "com.swinsian.Swinsian",
        "com.deezer.deezer-desktop",
        "com.amazon.music",
        "com.roon.Roon",
        "com.qobuz.Qobuz",
        "org.videolan.vlc",
    ]

    @Published var isEnabled: Bool = false
    @Published var audioOnlyMode: Bool = false
    @Published var currentTrack: MusicTrackInfo = MusicTrackInfo()
    @Published var liveBPM: Double = 108.0
    @Published var currentMood: MusicMood = .chill

    var onLiveBeat: ((Double, Double, MusicMood) -> Void)?
    var onTrackStarted: ((MusicTrackInfo, MusicMood) -> Void)?
    var onPlaybackStopped: (() -> Void)?

    private var stream: SCStream?
    private var coreAudioTap: AnyObject?
    private var activeStreamPIDs: Set<pid_t> = []
    private let analyzer = LiveBeatAnalyzer()
    private let audioQueue = DispatchQueue(label: "com.local.PetIsland.audioBeatQueue", qos: .userInteractive)
    private var monitorTimer: Timer?
    private var distObservers: [NSObjectProtocol] = []
    private var audioStreamActive: Bool = false
    private var lastNotificationTrackTime: Date = .distantPast

    init() {
        analyzer.onBeatDetected = { [weak self] bpm, intensity in
            Task { @MainActor in
                self?.handleBeat(bpm: bpm, intensity: intensity)
            }
        }
        analyzer.onAudioActivityChanged = { [weak self] isAudible in
            Task { @MainActor in
                self?.handleAudioActivityChange(isAudible)
            }
        }
    }

    // MARK: - Live Permission Verification (No Stale CGPreflight Cache!)

    /// Queries ScreenCaptureKit live WITHOUT gating on the stale CGPreflightScreenCaptureAccess() cache.
    static func verifyScreenCapturePermissionLive() async -> Bool {
        let (granted, _) = await verifyScreenCapturePermissionWithDetail()
        return granted
    }

    static func verifyScreenCapturePermissionWithDetail() async -> (Bool, String?) {
        do {
            let content = try await SCShareableContent.excludingDesktopWindows(false, onScreenWindowsOnly: false)
            if !content.displays.isEmpty {
                return (true, nil)
            }
            return (false, "No displays returned by ScreenCaptureKit.")
        } catch {
            let nsErr = error as NSError
            return (false, "\(nsErr.domain) (\(nsErr.code)): \(nsErr.localizedDescription)")
        }
    }

    static func requestAndOpenPermissionSettings() {
        // Registers PetIsland in System Settings -> Privacy & Security -> Screen & System Audio Recording
        _ = CGRequestScreenCaptureAccess()
        if let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_ScreenCapture"),
           NSWorkspace.shared.open(url) {
            return
        }
        let settingsAppURL = URL(fileURLWithPath: "/System/Applications/System Settings.app")
        NSWorkspace.shared.openApplication(at: settingsAppURL, configuration: NSWorkspace.OpenConfiguration())
    }

    // MARK: - Start / Stop

    func start(audioOnlyMode: Bool = false) {
        self.audioOnlyMode = audioOnlyMode
        if isEnabled {
            stopAudioStream()
            Task {
                await syncAudioStreamWithRunningMusicApps()
            }
            return
        }

        isEnabled = true
        registerDistributedNotifications()
        pollInitialNativePlayers()

        monitorTimer?.invalidate()
        monitorTimer = Timer.scheduledTimer(withTimeInterval: 3.5, repeats: true) { [weak self] _ in
            Task { @MainActor in
                await self?.syncAudioStreamWithRunningMusicApps()
            }
        }

        Task {
            await syncAudioStreamWithRunningMusicApps()
        }
    }

    func stop() {
        isEnabled = false
        monitorTimer?.invalidate()
        monitorTimer = nil
        unregisterDistributedNotifications()
        stopAudioStream()
        currentTrack = MusicTrackInfo()
        audioStreamActive = false
        onPlaybackStopped?()
    }

    // MARK: - Distributed Notifications (Apple Music & Spotify)

    private func registerDistributedNotifications() {
        unregisterDistributedNotifications()
        let dnc = DistributedNotificationCenter.default()

        let musicObs = dnc.addObserver(
            forName: NSNotification.Name("com.apple.Music.playerInfo"),
            object: nil,
            queue: .main
        ) { [weak self] note in
            let info = note.userInfo ?? [:]
            let state = (info["Player State"] as? String) ?? ""
            let name = (info["Name"] as? String) ?? ""
            let artist = (info["Artist"] as? String) ?? ""
            let genre = (info["Genre"] as? String) ?? ""
            let bpmVal = (info["BPM"] as? NSNumber)?.doubleValue
            Task { @MainActor in
                self?.handlePlayerNotification(
                    bundleID: "com.apple.Music",
                    playerName: "Music",
                    isPlaying: state.lowercased() == "playing",
                    title: name,
                    artist: artist,
                    genre: genre,
                    metadataBPM: (bpmVal ?? 0) > 30 ? bpmVal : nil
                )
            }
        }

        let spotifyObs = dnc.addObserver(
            forName: NSNotification.Name("com.spotify.client.PlaybackStateChanged"),
            object: nil,
            queue: .main
        ) { [weak self] note in
            let info = note.userInfo ?? [:]
            let state = (info["Player State"] as? String) ?? ""
            let name = (info["Name"] as? String) ?? ""
            let artist = (info["Artist"] as? String) ?? ""
            let genre = (info["Genre"] as? String) ?? ""
            Task { @MainActor in
                self?.handlePlayerNotification(
                    bundleID: "com.spotify.client",
                    playerName: "Spotify",
                    isPlaying: state.lowercased() == "playing",
                    title: name,
                    artist: artist,
                    genre: genre,
                    metadataBPM: nil
                )
            }
        }

        distObservers = [musicObs, spotifyObs]
    }

    private func unregisterDistributedNotifications() {
        let dnc = DistributedNotificationCenter.default()
        for obs in distObservers {
            dnc.removeObserver(obs)
        }
        distObservers.removeAll()
    }

    private func handlePlayerNotification(
        bundleID: String,
        playerName: String,
        isPlaying: Bool,
        title: String,
        artist: String,
        genre: String,
        metadataBPM: Double?
    ) {
        guard isEnabled else { return }
        lastNotificationTrackTime = Date()

        let previousTitle = currentTrack.title
        let wasPlaying = currentTrack.isPlaying

        var track = MusicTrackInfo(
            title: title,
            artist: artist,
            genre: genre,
            playerName: playerName,
            playerBundleID: bundleID,
            isPlaying: isPlaying,
            metadataBPM: metadataBPM
        )
        if let metaBPM = metadataBPM {
            liveBPM = metaBPM
        }
        currentTrack = track
        currentMood = Self.classifyMood(track: track, bpm: liveBPM)

        if isPlaying {
            if !wasPlaying || previousTitle != title {
                analyzer.reset()
                onTrackStarted?(track, currentMood)
            }
            Task {
                await syncAudioStreamWithRunningMusicApps()
            }
        } else {
            track.isPlaying = false
            currentTrack = track
            onPlaybackStopped?()
        }
    }

    private func pollInitialNativePlayers() {
        let runningIDs = Set(NSWorkspace.shared.runningApplications.compactMap { $0.bundleIdentifier })

        if runningIDs.contains("com.spotify.client") {
            let script = """
            tell application "Spotify"
                if player state is playing then
                    return "PLAYING||" & (name of current track) & "||" & (artist of current track)
                end if
            end tell
            return ""
            """
            if let out = runAppleScript(script), out.hasPrefix("PLAYING||") {
                let parts = out.components(separatedBy: "||")
                handlePlayerNotification(
                    bundleID: "com.spotify.client",
                    playerName: "Spotify",
                    isPlaying: true,
                    title: parts.count > 1 ? parts[1] : "",
                    artist: parts.count > 2 ? parts[2] : "",
                    genre: "",
                    metadataBPM: nil
                )
                return
            }
        }

        if runningIDs.contains("com.apple.Music") {
            let script = """
            tell application "Music"
                if player state is playing then
                    return "PLAYING||" & (name of current track) & "||" & (artist of current track) & "||" & (genre of current track) & "||" & (bpm of current track)
                end if
            end tell
            return ""
            """
            if let out = runAppleScript(script), out.hasPrefix("PLAYING||") {
                let parts = out.components(separatedBy: "||")
                let bpmVal = parts.count > 4 ? Double(parts[4]) : nil
                handlePlayerNotification(
                    bundleID: "com.apple.Music",
                    playerName: "Music",
                    isPlaying: true,
                    title: parts.count > 1 ? parts[1] : "",
                    artist: parts.count > 2 ? parts[2] : "",
                    genre: parts.count > 3 ? parts[3] : "",
                    metadataBPM: (bpmVal ?? 0) > 30 ? bpmVal : nil
                )
            }
        }
    }

    private func runAppleScript(_ source: String) -> String? {
        var errorDict: NSDictionary?
        guard let script = NSAppleScript(source: source) else { return nil }
        let descriptor = script.executeAndReturnError(&errorDict)
        if errorDict != nil { return nil }
        return descriptor.stringValue
    }

    // MARK: - Dual Audio Stream (CoreAudio Process Tap + ScreenCaptureKit)

    private func syncAudioStreamWithRunningMusicApps() async {
        guard isEnabled else {
            stopAudioStream()
            return
        }

        let runningMusicApps = NSWorkspace.shared.runningApplications.filter { app in
            guard let id = app.bundleIdentifier else { return false }
            return Self.supportedPlayerBundleIDs.contains(id)
        }
        let pids = Set(runningMusicApps.map { $0.processIdentifier })

        if pids.isEmpty {
            if currentTrack.isPlaying {
                currentTrack.isPlaying = false
                onPlaybackStopped?()
            }
            stopAudioStream()
            return
        }

        // Already tapping the exact same running music app PIDs
        let hasActiveTap: Bool = {
            if stream != nil { return true }
            if #available(macOS 14.2, *), let tap = coreAudioTap as? CoreAudioBeatTap {
                return tap.isRunning
            }
            return false
        }()
        if hasActiveTap && activeStreamPIDs == pids {
            return
        }

        stopAudioStream()

        // Path 1: Audio-Only CoreAudio Process Tap (works with "System Audio Recording Only" OR "Screen & System Audio Recording"!)
        if audioOnlyMode {
            if #available(macOS 14.2, *) {
                let tap = CoreAudioBeatTap()
                if tap.start(forPIDs: Array(pids), analyzer: analyzer) {
                    self.coreAudioTap = tap
                    self.activeStreamPIDs = pids
                    return
                }
            }
        }

        // Path 2: ScreenCaptureKit SCStream (works with "Screen & System Audio Recording")
        if await Self.verifyScreenCapturePermissionLive() {
            do {
                let content = try await SCShareableContent.excludingDesktopWindows(false, onScreenWindowsOnly: false)
                guard let display = content.displays.first else { return }

                let scMusicApps = content.applications.filter {
                    Self.supportedPlayerBundleIDs.contains($0.bundleIdentifier)
                }
                guard !scMusicApps.isEmpty else { return }

                let filter = SCContentFilter(display: display, including: scMusicApps, exceptingWindows: [])
                let config = SCStreamConfiguration()
                config.capturesAudio = true
                config.excludesCurrentProcessAudio = true
                config.sampleRate = 48000
                config.channelCount = 2
                config.width = 2
                config.height = 2
                config.minimumFrameInterval = CMTime(value: 1, timescale: 1)

                let newStream = SCStream(filter: filter, configuration: config, delegate: nil)
                try newStream.addStreamOutput(analyzer, type: .audio, sampleHandlerQueue: audioQueue)
                try await newStream.startCapture()

                self.stream = newStream
                self.activeStreamPIDs = pids
                return
            } catch {
                stopAudioStream()
            }
        }

        // Fallback: Try CoreAudio Process Tap automatically if SCStream wasn't granted
        if #available(macOS 14.2, *) {
            let tap = CoreAudioBeatTap()
            if tap.start(forPIDs: Array(pids), analyzer: analyzer) {
                self.coreAudioTap = tap
                self.activeStreamPIDs = pids
            }
        }
    }

    private func stopAudioStream() {
        if let existing = stream {
            stream = nil
            Task {
                try? await existing.stopCapture()
            }
        }
        if #available(macOS 14.2, *), let tap = coreAudioTap as? CoreAudioBeatTap {
            tap.stop()
            coreAudioTap = nil
        }
        activeStreamPIDs = []
        analyzer.reset()
    }

    // MARK: - Live Beat & Audio Activity Handlers

    private func handleAudioActivityChange(_ isAudible: Bool) {
        guard isEnabled else { return }
        audioStreamActive = isAudible

        let recentNotif = Date().timeIntervalSince(lastNotificationTrackTime) < 6.0
        if isAudible {
            if !currentTrack.isPlaying {
                let firstApp = NSWorkspace.shared.runningApplications.first { app in
                    guard let id = app.bundleIdentifier else { return false }
                    return Self.supportedPlayerBundleIDs.contains(id)
                }
                currentTrack.playerName = firstApp?.localizedName ?? "Music"
                currentTrack.playerBundleID = firstApp?.bundleIdentifier ?? ""
                currentTrack.isPlaying = true
                currentMood = Self.classifyMood(track: currentTrack, bpm: liveBPM)
                onTrackStarted?(currentTrack, currentMood)
            }
        } else if !recentNotif && currentTrack.isPlaying {
            currentTrack.isPlaying = false
            onPlaybackStopped?()
        }
    }

    private func handleBeat(bpm: Double, intensity: Double) {
        guard isEnabled else { return }
        liveBPM = bpm
        currentMood = Self.classifyMood(track: currentTrack, bpm: liveBPM)

        if currentTrack.isPlaying || audioStreamActive {
            onLiveBeat?(liveBPM, intensity, currentMood)
        }
    }

    // MARK: - Mood / Emotion Classifier

    static func classifyMood(track: MusicTrackInfo, bpm: Double) -> MusicMood {
        let text = "\(track.genre) \(track.title)".lowercased()

        let emotionalKeywords = [
            "ballad", "classical", "piano", "ambient", "sad", "soundtrack",
            "orchestral", "blues", "melancholy", "lullaby", "sleep", "slow", "cry", "tears"
        ]
        if emotionalKeywords.contains(where: { text.contains($0) }) {
            return .emotional
        }

        let chillKeywords = [
            "lo-fi", "lofi", "jazz", "r&b", "rnb", "soul", "indie",
            "chill", "acoustic", "folk", "bossa", "reggae", "dream", "soft"
        ]
        if chillKeywords.contains(where: { text.contains($0) }) {
            return bpm >= 134 ? .upbeat : .chill
        }

        let upbeatKeywords = [
            "pop", "dance", "edm", "electronic", "house", "techno", "rock",
            "hip-hop", "hip hop", "rap", "funk", "disco", "punk", "metal", "k-pop", "party"
        ]
        if upbeatKeywords.contains(where: { text.contains($0) }) {
            return bpm <= 74 ? .chill : .upbeat
        }

        if bpm >= 118 {
            return .upbeat
        } else if bpm <= 82 {
            return .emotional
        } else {
            return .chill
        }
    }
}
