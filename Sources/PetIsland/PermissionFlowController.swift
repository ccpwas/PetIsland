import AppKit
import SwiftUI

struct MusicPermissionGuideView: View {
    @ObservedObject var state: MusicPermissionGuideState
    let onOpenSettings: () -> Void
    let onVerifyNow: () -> Void
    let onUseAudioOnly: () -> Void
    let onRelaunch: () -> Void
    let onCancel: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack(spacing: 10) {
                Image(systemName: "music.note.list")
                    .font(.system(size: 22, weight: .bold))
                    .foregroundStyle(.yellow)
                VStack(alignment: .leading, spacing: 2) {
                    Text("Enable System Audio Permission")
                        .font(.system(size: 14, weight: .bold))
                    Text("Required for live BPM & music beat reactions")
                        .font(.system(size: 11))
                        .foregroundStyle(.secondary)
                }
            }

            VStack(alignment: .leading, spacing: 8) {
                stepRow(number: "1", text: "In System Settings → Privacy & Security → Screen & System Audio Recording, if an older \"PetIsland\" entry is already listed, select it and click \"–\" to remove the stale entry first.")
                stepRow(number: "2", text: "Click \"+\" to add PetIsland.app and turn it ON, then click \"Relaunch & Apply\" (macOS requires a restart to apply Screen Recording permission).")
                stepRow(number: "3", text: "Or, if you granted the bottom section (System Audio Recording Only), click \"I Granted Audio-Only\" below!")
            }
            .padding(10)
            .background(RoundedRectangle(cornerRadius: 8).fill(Color.primary.opacity(0.06)))

            HStack(spacing: 8) {
                if state.isChecking {
                    ProgressView()
                        .controlSize(.small)
                }
                Text(state.statusText)
                    .font(.system(size: 11))
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }

            HStack(spacing: 8) {
                Button("Open Settings") {
                    onOpenSettings()
                }
                Button("I Granted Audio-Only") {
                    onUseAudioOnly()
                }
                Spacer()
            }

            Divider()

            HStack {
                Button("Cancel") {
                    onCancel()
                }
                .keyboardShortcut(.cancelAction)

                Spacer()

                Button("Relaunch & Apply") {
                    onRelaunch()
                }

                Button("Check Again") {
                    onVerifyNow()
                }
                .buttonStyle(.borderedProminent)
            }
        }
        .padding(18)
        .frame(width: 430)
    }

    private func stepRow(number: String, text: String) -> some View {
        HStack(alignment: .top, spacing: 8) {
            Text(number)
                .font(.system(size: 10, weight: .heavy, design: .monospaced))
                .foregroundStyle(.black)
                .frame(width: 17, height: 17)
                .background(Circle().fill(Color.yellow))
            Text(text)
                .font(.system(size: 11.5))
                .fixedSize(horizontal: false, vertical: true)
        }
    }
}

@MainActor
final class MusicPermissionGuideState: ObservableObject {
    @Published var statusText: String = "Waiting for permission in System Settings..."
    @Published var isChecking: Bool = false
}

@MainActor
final class MusicPermissionFlowController: NSObject, NSWindowDelegate {
    private var window: NSWindow?
    private let state = MusicPermissionGuideState()
    private var isCompleted = false

    var onGrantedScreenCapture: (() -> Void)?
    var onGrantedAudioOnly: (() -> Void)?
    var onRequestRelaunch: (() -> Void)?
    var onCancelled: (() -> Void)?

    func beginFlow() {
        isCompleted = false
        state.isChecking = false
        state.statusText = "Waiting for permission in System Settings..."

        MusicReactor.requestAndOpenPermissionSettings()

        if let existing = window {
            existing.makeKeyAndOrderFront(nil)
            NSApp.activate(ignoringOtherApps: true)
            return
        }

        let guideView = MusicPermissionGuideView(
            state: state,
            onOpenSettings: { [weak self] in
                MusicReactor.requestAndOpenPermissionSettings()
                self?.state.statusText = "Opened System Settings — toggle PetIsland ON, then click Check Again or I Granted Audio-Only."
            },
            onVerifyNow: { [weak self] in
                Task { @MainActor in
                    await self?.checkPermissionNow()
                }
            },
            onUseAudioOnly: { [weak self] in
                self?.completeAudioOnly()
            },
            onRelaunch: { [weak self] in
                self?.triggerRelaunch()
            },
            onCancel: { [weak self] in
                self?.cancelFlow()
            }
        )

        let hosting = NSHostingController(rootView: guideView)
        let win = NSWindow(contentViewController: hosting)
        win.title = "PetIsland — Music Permission"
        win.styleMask = [.titled, .closable]
        win.level = .floating
        win.isReleasedWhenClosed = false
        win.center()
        win.delegate = self

        self.window = win
        NSApp.activate(ignoringOtherApps: true)
        win.makeKeyAndOrderFront(nil)
    }

    private func checkPermissionNow() async {
        guard !isCompleted else { return }
        state.isChecking = true
        state.statusText = "Checking permission with macOS..."

        let (granted, detail) = await MusicReactor.verifyScreenCapturePermissionWithDetail()
        state.isChecking = false

        if granted {
            isCompleted = true
            window?.orderOut(nil)
            onGrantedScreenCapture?()
        } else {
            let errInfo = detail ?? "Permission denied"
            state.statusText = "macOS reported: \(errInfo). Remove any old PetIsland entry with \"–\", re-add PetIsland.app, then click \"Relaunch & Apply\"."
        }
    }

    private func completeAudioOnly() {
        guard !isCompleted else { return }
        isCompleted = true
        window?.orderOut(nil)
        onGrantedAudioOnly?()
    }

    private func triggerRelaunch() {
        guard !isCompleted else { return }
        isCompleted = true
        window?.orderOut(nil)
        onRequestRelaunch?()
    }

    func cancelFlow() {
        guard !isCompleted else { return }
        isCompleted = true
        window?.orderOut(nil)
        onCancelled?()
    }

    func windowWillClose(_ notification: Notification) {
        if !isCompleted {
            cancelFlow()
        }
    }
}
