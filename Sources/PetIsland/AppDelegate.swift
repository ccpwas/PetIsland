import AppKit
import SwiftUI

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate {
    private var engine: PetEngine!
    private var windowController: NotchWindowController!
    private var desktopController: DesktopPetWindowController!
    private var statusItem: NSStatusItem!
    private var musicMenuItem: NSMenuItem?
    private let permissionFlow = MusicPermissionFlowController()

    func applicationDidFinishLaunching(_ notification: Notification) {
        NSApp.setActivationPolicy(.accessory)

        if let iconPath = Bundle.main.path(forResource: "AppIcon", ofType: "icns"),
           let iconImage = NSImage(contentsOfFile: iconPath) {
            NSApp.applicationIconImage = iconImage
        }

        engine = PetEngine()
        windowController = NotchWindowController(engine: engine)
        desktopController = DesktopPetWindowController(engine: engine, notchController: windowController)
        windowController.show()

        setupStatusBar()
        restoreMusicSettingOnLaunch()

        // Ensure state & settings are persisted on Mac sleep or power-off
        NSWorkspace.shared.notificationCenter.addObserver(
            forName: NSWorkspace.willSleepNotification,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            Task { @MainActor in
                self?.engine?.save()
            }
        }
        NSWorkspace.shared.notificationCenter.addObserver(
            forName: NSWorkspace.willPowerOffNotification,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            Task { @MainActor in
                self?.engine?.save()
            }
        }
    }

    func applicationWillResignActive(_ notification: Notification) {
        engine?.save()
    }

    func applicationWillTerminate(_ notification: Notification) {
        engine?.musicReactor.stop()
        engine?.save()
    }

    private func setupStatusBar() {
        statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
        if let button = statusItem.button {
            button.image = NSImage(systemSymbolName: "pawprint.fill", accessibilityDescription: "PetIsland")
            button.image?.isTemplate = true
        }

        let menu = NSMenu()

        let toggleItem = NSMenuItem(title: "Toggle Dynamic Island", action: #selector(toggleIsland), keyEquivalent: "")
        toggleItem.target = self
        menu.addItem(toggleItem)

        menu.addItem(NSMenuItem.separator())

        // Music Reaction (Live BPM) Toggle — OFF by default, remembers user setting
        let musicItem = NSMenuItem(title: "Music Reaction (Live BPM)", action: #selector(toggleMusicReaction), keyEquivalent: "")
        musicItem.target = self
        musicItem.state = engine.data.musicReactionEnabled ? .on : .off
        musicMenuItem = musicItem
        menu.addItem(musicItem)

        menu.addItem(NSMenuItem.separator())

        // Pet Breed Submenu
        let speciesMenuItem = NSMenuItem(title: "Select Pet", action: nil, keyEquivalent: "")
        let speciesSubmenu = NSMenu()
        for species in PetSpecies.allCases {
            let item = NSMenuItem(title: species.displayName, action: #selector(selectSpeciesFromMenu(_:)), keyEquivalent: "")
            item.target = self
            item.representedObject = species.rawValue
            speciesSubmenu.addItem(item)
        }
        speciesMenuItem.submenu = speciesSubmenu
        menu.addItem(speciesMenuItem)

        let birthDateItem = NSMenuItem(title: "Change Birth Date...", action: #selector(changeBirthDate), keyEquivalent: "")
        birthDateItem.target = self
        menu.addItem(birthDateItem)

        let resetItem = NSMenuItem(title: "Adopt New Pet...", action: #selector(startNewSetup), keyEquivalent: "")
        resetItem.target = self
        menu.addItem(resetItem)

        menu.addItem(NSMenuItem.separator())

        let quitItem = NSMenuItem(title: "Quit PetIsland", action: #selector(quitApp), keyEquivalent: "q")
        quitItem.target = self
        menu.addItem(quitItem)

        statusItem.menu = menu
    }

    private func restoreMusicSettingOnLaunch() {
        let wasEnabled = engine.data.musicReactionEnabled
        let wasAudioOnly = engine.data.musicAudioOnlyMode
        let wasPending = engine.data.pendingMusicPermission
        guard wasEnabled || wasPending else { return }

        if wasEnabled && wasAudioOnly {
            engine.setMusicReactionEnabled(true, audioOnlyMode: true, announce: false)
            musicMenuItem?.state = .on
            return
        }

        Task { @MainActor in
            let granted = await MusicReactor.verifyScreenCapturePermissionLive()
            if granted {
                engine.setMusicReactionEnabled(true, audioOnlyMode: false, announce: wasPending)
                musicMenuItem?.state = .on
            } else {
                // Permission not granted (or revoked while closed) -> cleanly revert toggle to OFF
                engine.setMusicReactionEnabled(false, audioOnlyMode: false, announce: false)
                musicMenuItem?.state = .off
            }
        }
    }

    @objc private func toggleMusicReaction() {
        if engine.data.musicReactionEnabled {
            engine.setMusicReactionEnabled(false)
            musicMenuItem?.state = .off
            return
        }

        // User wants to enable Music Reaction -> check permission live (no stale cache!)
        Task { @MainActor in
            if await MusicReactor.verifyScreenCapturePermissionLive() {
                engine.setMusicReactionEnabled(true, audioOnlyMode: false)
                musicMenuItem?.state = .on
            } else {
                // First time or permission denied -> guided follow-up flow until granted (or revert on cancel)
                engine.setPendingMusicPermission(true)
                musicMenuItem?.state = .off

                permissionFlow.onGrantedScreenCapture = { [weak self] in
                    guard let self else { return }
                    self.engine.setMusicReactionEnabled(true, audioOnlyMode: false)
                    self.musicMenuItem?.state = .on
                }
                permissionFlow.onGrantedAudioOnly = { [weak self] in
                    guard let self else { return }
                    self.engine.setMusicReactionEnabled(true, audioOnlyMode: true)
                    self.musicMenuItem?.state = .on
                }
                permissionFlow.onRequestRelaunch = { [weak self] in
                    self?.relaunchApp()
                }
                permissionFlow.onCancelled = { [weak self] in
                    guard let self else { return }
                    self.engine.setMusicReactionEnabled(false, audioOnlyMode: false, announce: false)
                    self.musicMenuItem?.state = .off
                }
                permissionFlow.beginFlow()
            }
        }
    }

    private func relaunchApp() {
        engine.setPendingMusicPermission(true)
        engine.save()
        let appURL = Bundle.main.bundleURL
        let config = NSWorkspace.OpenConfiguration()
        config.createsNewApplicationInstance = true
        NSWorkspace.shared.openApplication(at: appURL, configuration: config) { _, _ in
            Task { @MainActor in
                NSApp.terminate(nil)
            }
        }
    }

    @objc private func toggleIsland() {
        windowController.toggleExpanded()
    }

    @objc private func selectSpeciesFromMenu(_ sender: NSMenuItem) {
        if let raw = sender.representedObject as? String,
           let species = PetSpecies(rawValue: raw) {
            engine.selectSpecies(species)
        }
    }

    @objc private func changeBirthDate() {
        NSApp.activate(ignoringOtherApps: true)
        let alert = NSAlert()
        alert.messageText = "Set \(engine.data.name)'s Birth Date"
        alert.informativeText = "Your pet's size and aging grow day by day based on this date."
        alert.addButton(withTitle: "Save")
        alert.addButton(withTitle: "Born Today")
        alert.addButton(withTitle: "Cancel")

        let picker = NSDatePicker(frame: NSRect(x: 0, y: 0, width: 160, height: 26))
        picker.datePickerStyle = .textFieldAndStepper
        picker.datePickerElements = .yearMonthDay
        picker.maxDate = Date()
        picker.dateValue = engine.data.birthDate
        alert.accessoryView = picker

        let response = alert.runModal()
        if response == .alertFirstButtonReturn {
            engine.setBirthDate(picker.dateValue)
        } else if response == .alertSecondButtonReturn {
            engine.setBirthDate(Date())
        }
    }

    @objc private func startNewSetup() {
        NSApp.activate(ignoringOtherApps: true)
        let alert = NSAlert()
        alert.messageText = "Adopt a New Pet?"
        alert.informativeText = "This will open the first-launch setup to choose a new pet and birth date."
        alert.alertStyle = .warning
        alert.addButton(withTitle: "Continue")
        alert.addButton(withTitle: "Cancel")

        if alert.runModal() == .alertFirstButtonReturn {
            engine.startNewPetSetup()
            windowController.openForSetup()
        }
    }

    @objc private func quitApp() {
        engine.musicReactor.stop()
        engine.save()
        NSApp.terminate(nil)
    }
}
