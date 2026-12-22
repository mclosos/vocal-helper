import AppKit
import SwiftUI
import VocalCore

/// Explains an audio problem the user can fix. Empty while stopped or running.
struct AudioStatusView: View {
    let state: AudioInputState
    /// Whether a particular input device is chosen in the app, rather than the system one.
    let hasChosenDevice: Bool
    let retry: () -> Void

    var body: some View {
        switch state {
        case .stopped, .running:
            EmptyView()
        case .permissionDenied:
            banner(
                "Vocal Helper cannot use the microphone. Allow it in System Settings → Privacy & Security → "
                    + "Microphone, then quit and reopen the app."
            ) {
                Button("Open Privacy Settings", action: openPrivacySettings)
            }
        case .noInputDevice:
            banner("No input device. Connect your microphone or audio interface") {
                Button("Retry", action: retry)
            }
        case let .deviceDisconnected(name) where hasChosenDevice:
            banner("\(name) is not connected. Reconnect it, or choose another input device under Audio.") {
                Button("Retry", action: retry)
            }
        case let .deviceDisconnected(name):
            banner(
                "\(name) was disconnected. Reconnect it and select it in System Settings → Sound → Input, "
                    + "or carry on with the current input."
            ) {
                Button("Use current input", action: retry)
            }
        case let .failed(message):
            banner("Audio error: \(message)") {
                Button("Retry", action: retry)
            }
        }
    }

    private func banner(_ message: String, @ViewBuilder action: () -> some View) -> some View {
        VStack(spacing: 8) {
            Label(message, systemImage: "exclamationmark.triangle.fill")
                .fixedSize(horizontal: false, vertical: true)
            action()
        }
        .padding(12)
        .frame(maxWidth: .infinity)
        .background(.yellow.opacity(0.15), in: RoundedRectangle(cornerRadius: 8))
    }

    private func openPrivacySettings() {
        let address = "x-apple.systempreferences:com.apple.preference.security?Privacy_Microphone"
        if let url = URL(string: address) {
            NSWorkspace.shared.open(url)
        }
    }
}
