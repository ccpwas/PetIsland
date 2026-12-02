import AppKit
import Combine
import SwiftUI

final class DesktopOverlayPanel: NSPanel {
    override var canBecomeKey: Bool { false }
    override var canBecomeMain: Bool { false }
}

final class DesktopHostingView<Content: View>: NSHostingView<Content> {
    var hitRectsProvider: (() -> [CGRect])?

    override func hitTest(_ point: NSPoint) -> NSView? {
        guard let rects = hitRectsProvider?() else { return nil }
        for rect in rects {
            if rect.contains(point) {
                return super.hitTest(point)
            }
        }
        return nil
    }
}

struct DesktopPetOverlayView: View {
    @ObservedObject var engine: PetEngine
    let isInsideIsland: (CGPoint) -> Bool
    let onDragNearIsland: (Bool) -> Void

    @State private var dragStartPos: CGPoint? = nil
    @State private var didDragSignificantly: Bool = false

    var body: some View {
        let sprite = engine.currentSpriteKeyAndRows
        let pixelSize = engine.habitatPixelSize * 1.15

        ZStack {
            Color.clear

            // On-screen poops (click one by one to clean!)
            ForEach(engine.screenPoops) { poop in
                PixelSpriteView(key: "icon_poop", rows: PixelSprites.poopIcon, pixelSize: 2.8)
                    .shadow(color: .black.opacity(0.45), radius: 3, y: 2)
                    .position(x: poop.x, y: poop.y)
                    .onTapGesture {
                        engine.cleanPoop(id: poop.id)
                    }
                    .help("Click to clean!")
            }

            // Free-roaming desktop pet
            if engine.isFreeOnDesktop {
                ZStack(alignment: .top) {
                    PixelSpriteView(
                        key: sprite.0,
                        rows: sprite.1,
                        pixelSize: pixelSize,
                        flipped: !engine.facingRight,
                        agingLevel: engine.agingLevel
                    )
                    .shadow(color: .black.opacity(0.45), radius: 5, y: 3)
                    .onHover { hovering in
                        if hovering {
                            engine.hoverPet()
                        }
                    }

                    // Authentic pixel-art heart speech bubble on desktop!
                    if engine.actionAnim == .loved {
                        PixelSpriteView(
                            key: "icon_love_bubble",
                            rows: PixelSprites.loveBubbleIcon,
                            pixelSize: 2.2
                        )
                        .shadow(color: .black.opacity(0.35), radius: 3, y: 2)
                        .offset(y: -26)
                        .allowsHitTesting(false)
                        .transition(.scale.combined(with: .opacity))
                    } else if engine.isVibingToMusic {
                        PixelSpriteView(
                            key: engine.activeMusicMood == .chill ? "icon_double_note" : "icon_music_note",
                            rows: engine.activeMusicMood == .chill ? PixelSprites.doubleNoteIcon : PixelSprites.musicNoteIcon,
                            pixelSize: 2.2
                        )
                        .shadow(color: .black.opacity(0.35), radius: 3, y: 2)
                        .offset(x: 16, y: -20 + engine.petHopY * 0.4)
                        .allowsHitTesting(false)
                        .transition(.opacity)
                    }
                }
                .position(x: engine.desktopPos.x, y: engine.desktopPos.y + engine.petHopY)
                .gesture(
                    DragGesture(minimumDistance: 0)
                        .onChanged { value in
                            if dragStartPos == nil {
                                dragStartPos = engine.desktopPos
                                didDragSignificantly = false
                            }
                            if hypot(value.translation.width, value.translation.height) > 4 {
                                didDragSignificantly = true
                            }
                            if let base = dragStartPos, didDragSignificantly {
                                let nextPos = CGPoint(
                                    x: base.x + value.translation.width,
                                    y: base.y + value.translation.height
                                )
                                engine.updateDesktopDrag(to: nextPos)
                                onDragNearIsland(isInsideIsland(nextPos))
                            }
                        }
                        .onEnded { value in
                            if didDragSignificantly {
                                let finalPos = engine.desktopPos
                                let droppedInIsland = isInsideIsland(finalPos)
                                onDragNearIsland(false)
                                engine.endDesktopDrag(droppedInIsland: droppedInIsland)
                            } else {
                                engine.pet()
                            }
                            dragStartPos = nil
                            didDragSignificantly = false
                        }
                )
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}

@MainActor
final class DesktopPetWindowController {
    let panel: DesktopOverlayPanel
    let engine: PetEngine
    weak var notchController: NotchWindowController?

    private var cancellables = Set<AnyCancellable>()
    private var screenFrame: CGRect = .zero

    init(engine: PetEngine, notchController: NotchWindowController) {
        self.engine = engine
        self.notchController = notchController

        let screen = Self.targetScreen()
        self.screenFrame = screen?.frame ?? CGRect(x: 0, y: 0, width: 1440, height: 900)
        engine.desktopBounds = screenFrame.size

        self.panel = DesktopOverlayPanel(
            contentRect: screenFrame,
            styleMask: [.borderless, .nonactivatingPanel, .fullSizeContentView],
            backing: .buffered,
            defer: false
        )

        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.hasShadow = false
        panel.isMovable = false
        panel.hidesOnDeactivate = false
        panel.level = NSWindow.Level(rawValue: Int(CGWindowLevelForKey(.mainMenuWindow)) + 2)
        panel.collectionBehavior = [.canJoinAllSpaces, .stationary, .ignoresCycle, .fullScreenAuxiliary]
        panel.acceptsMouseMovedEvents = true

        let rootView = DesktopPetOverlayView(
            engine: engine,
            isInsideIsland: { [weak self] topLeftPoint in
                guard let self, let notch = self.notchController else { return false }
                let islandTopLeftRect = notch.currentIslandTopLeftRect(in: self.screenFrame)
                // Generous drop zone around the Dynamic Island
                return islandTopLeftRect.insetBy(dx: -16, dy: -16).contains(topLeftPoint)
            },
            onDragNearIsland: { [weak self] near in
                if near {
                    self?.notchController?.expandTemporarilyForDrop()
                }
            }
        )

        let hostingView = DesktopHostingView(rootView: rootView)
        hostingView.frame = CGRect(origin: .zero, size: screenFrame.size)
        hostingView.hitRectsProvider = { [weak self] in
            guard let self else { return [] }
            var rects: [CGRect] = []
            let h = self.screenFrame.height

            if self.engine.isFreeOnDesktop {
                let p = self.engine.desktopPos
                let w: CGFloat = 22.0 * self.engine.habitatPixelSize * 1.15 + 16
                let ph: CGFloat = 16.0 * self.engine.habitatPixelSize * 1.15 + 16
                // Convert SwiftUI top-left y to AppKit bottom-left y
                let appKitY = h - p.y
                rects.append(CGRect(x: p.x - w / 2, y: appKitY - ph / 2, width: w, height: ph))
            }

            for poop in self.engine.screenPoops {
                let appKitY = h - poop.y
                rects.append(CGRect(x: poop.x - 20, y: appKitY - 20, width: 40, height: 40))
            }

            return rects
        }

        panel.contentView = hostingView
        observeState()
        setupDesktopHoverMonitor()

        NotificationCenter.default.addObserver(
            forName: NSApplication.didChangeScreenParametersNotification,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            Task { @MainActor in
                self?.syncScreenFrame()
            }
        }
    }

    private func setupDesktopHoverMonitor() {
        NSEvent.addGlobalMonitorForEvents(matching: .mouseMoved) { [weak self] _ in
            Task { @MainActor in
                self?.checkDesktopCursorTouch()
            }
        }
        NSEvent.addLocalMonitorForEvents(matching: .mouseMoved) { [weak self] event in
            Task { @MainActor in
                self?.checkDesktopCursorTouch()
            }
            return event
        }
    }

    private func checkDesktopCursorTouch() {
        guard engine.isFreeOnDesktop && !engine.isDraggingOnDesktop else { return }
        let mouse = NSEvent.mouseLocation
        let topLeftX = mouse.x - screenFrame.minX
        let topLeftY = screenFrame.maxY - mouse.y
        let p = engine.desktopPos
        let halfW = (22.0 * engine.habitatPixelSize * 1.15) * 0.55
        let halfH = (16.0 * engine.habitatPixelSize * 1.15) * 0.60
        if abs(topLeftX - p.x) <= halfW && abs(topLeftY - p.y) <= halfH {
            engine.hoverPet()
        }
    }

    private func observeState() {
        engine.$isFreeOnDesktop
            .combineLatest(engine.$data)
            .receive(on: RunLoop.main)
            .sink { [weak self] isFree, data in
                guard let self else { return }
                let shouldShow = isFree || data.poops.contains(where: { $0.isOnScreen })
                if shouldShow {
                    self.syncScreenFrame()
                    self.panel.orderFrontRegardless()
                } else {
                    self.panel.orderOut(nil)
                }
            }
            .store(in: &cancellables)
    }

    private func syncScreenFrame() {
        guard let screen = Self.targetScreen() else { return }
        screenFrame = screen.frame
        engine.desktopBounds = screenFrame.size
        panel.setFrame(screenFrame, display: true)
        panel.contentView?.frame = CGRect(origin: .zero, size: screenFrame.size)
    }

    private static func targetScreen() -> NSScreen? {
        if let notched = NSScreen.screens.first(where: { $0.safeAreaInsets.top > 0 }) {
            return notched
        }
        return NSScreen.main ?? NSScreen.screens.first
    }
}
