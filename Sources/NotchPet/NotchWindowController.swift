import AppKit
import SwiftUI

final class NotchPanel: NSPanel {
    override var canBecomeKey: Bool { true }
    override var canBecomeMain: Bool { false }
}

final class NotchHostingView<Content: View>: NSHostingView<Content> {
    var activeRectProvider: (() -> CGRect)?

    override func hitTest(_ point: NSPoint) -> NSView? {
        if let activeRect = activeRectProvider?(), !activeRect.contains(point) {
            return nil
        }
        return super.hitTest(point)
    }
}

@MainActor
final class NotchWindowController {
    let panel: NotchPanel
    let engine: PetEngine
    let uiState: IslandUIState

    private let panelWidth: CGFloat = 470
    private let panelHeight: CGFloat = 250
    private var hoverTask: Task<Void, Never>?
    private var screenObserver: NSObjectProtocol?

    init(engine: PetEngine) {
        self.engine = engine
        self.uiState = IslandUIState()

        self.panel = NotchPanel(
            contentRect: NSRect(x: 0, y: 0, width: panelWidth, height: panelHeight),
            styleMask: [.borderless, .nonactivatingPanel, .fullSizeContentView],
            backing: .buffered,
            defer: false
        )

        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.hasShadow = false
        panel.isMovable = false
        panel.hidesOnDeactivate = false
        panel.level = NSWindow.Level(rawValue: Int(CGWindowLevelForKey(.mainMenuWindow)) + 3)
        panel.collectionBehavior = [.canJoinAllSpaces, .stationary, .ignoresCycle, .fullScreenAuxiliary]
        panel.acceptsMouseMovedEvents = true

        let rootView = NotchIslandView(
            engine: engine,
            uiState: uiState,
            onHoverChanged: { [weak self] hovering in
                self?.handleHover(hovering)
            },
            onRequestKeyboardFocus: { [weak self] in
                guard let self else { return }
                NSApp.activate(ignoringOtherApps: true)
                self.panel.makeKeyAndOrderFront(nil)
            }
        )

        let hostingView = NotchHostingView(rootView: rootView)
        hostingView.frame = NSRect(x: 0, y: 0, width: panelWidth, height: panelHeight)
        hostingView.activeRectProvider = { [weak self] in
            guard let self else { return .zero }
            let w = self.uiState.currentWidth + 8
            let h = self.uiState.currentHeight + 8
            let x = (self.panelWidth - w) / 2.0
            let y = self.panelHeight - h
            return CGRect(x: x, y: y, width: w, height: h)
        }

        panel.contentView = hostingView
        repositionToNotch()

        screenObserver = NotificationCenter.default.addObserver(
            forName: NSApplication.didChangeScreenParametersNotification,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            Task { @MainActor in
                self?.repositionToNotch()
            }
        }
    }

    func show() {
        repositionToNotch()
        panel.orderFrontRegardless()
        if !engine.data.hasCompletedSetup {
            uiState.isExpanded = true
            uiState.isPinned = true
        }
    }

    func toggleExpanded() {
        hoverTask?.cancel()
        withAnimation(.spring(response: 0.34, dampingFraction: 0.78)) {
            uiState.isExpanded.toggle()
            uiState.isPinned = uiState.isExpanded
        }
    }

    func openForSetup() {
        hoverTask?.cancel()
        withAnimation(.spring(response: 0.34, dampingFraction: 0.78)) {
            uiState.isExpanded = true
            uiState.isPinned = true
        }
        NSApp.activate(ignoringOtherApps: true)
        panel.makeKeyAndOrderFront(nil)
    }

    func expandTemporarilyForDrop() {
        hoverTask?.cancel()
        if !uiState.isExpanded {
            withAnimation(.spring(response: 0.30, dampingFraction: 0.80)) {
                uiState.isExpanded = true
            }
        }
    }

    /// Returns the visible Dynamic Island rect in SwiftUI top-left coordinates relative to `screenFrame`.
    func currentIslandTopLeftRect(in screenFrame: CGRect) -> CGRect {
        let w = uiState.currentWidth
        let h = uiState.currentHeight
        let x = (screenFrame.width - w) / 2.0
        return CGRect(x: x, y: 0, width: w, height: h)
    }

    func repositionToNotch() {
        guard let screen = bestTargetScreen() else { return }

        // Detect hardware MacBook notch geometry if available
        let topInset = screen.safeAreaInsets.top
        if topInset > 0,
           let leftArea = screen.auxiliaryTopLeftArea,
           let rightArea = screen.auxiliaryTopRightArea {
            let detectedWidth = max(120, screen.frame.width - leftArea.width - rightArea.width)
            uiState.hasHardwareNotch = true
            uiState.hardwareNotchWidth = detectedWidth
            uiState.hardwareNotchHeight = topInset
        } else {
            uiState.hasHardwareNotch = false
            uiState.hardwareNotchWidth = 170
            uiState.hardwareNotchHeight = 32
        }

        let x = screen.frame.midX - (panelWidth / 2.0)
        let y = screen.frame.maxY - panelHeight
        panel.setFrame(NSRect(x: round(x), y: round(y), width: panelWidth, height: panelHeight), display: true)
    }

    private func bestTargetScreen() -> NSScreen? {
        // Prefer a built-in notched display if present, otherwise main screen
        if let notched = NSScreen.screens.first(where: { $0.safeAreaInsets.top > 0 }) {
            return notched
        }
        return NSScreen.main ?? NSScreen.screens.first
    }

    private func handleHover(_ hovering: Bool) {
        hoverTask?.cancel()
        if hovering {
            guard !uiState.isExpanded else { return }
            hoverTask = Task {
                try? await Task.sleep(nanoseconds: 140_000_000)
                if !Task.isCancelled {
                    withAnimation(.spring(response: 0.34, dampingFraction: 0.78)) {
                        self.uiState.isExpanded = true
                    }
                }
            }
        } else {
            guard uiState.isExpanded, !uiState.isPinned, !uiState.isEditingName, !engine.isPlayingMiniGame, !engine.isDraggingInHabitat else { return }
            hoverTask = Task {
                try? await Task.sleep(nanoseconds: 340_000_000)
                if !Task.isCancelled && !self.uiState.isPinned && !self.uiState.isEditingName && !self.engine.isPlayingMiniGame && !self.engine.isDraggingInHabitat {
                    withAnimation(.spring(response: 0.32, dampingFraction: 0.82)) {
                        self.uiState.isExpanded = false
                    }
                }
            }
        }
    }
}
