import SwiftUI
import VocalCore

/// Past sessions; opening one shows its report with the current thresholds.
struct HistoryView: View {
    let thresholds: Thresholds

    @Environment(\.dismiss) private var dismiss
    @State private var sessions: [Storage.SessionSummary] = []
    @State private var message: String?
    @State private var opened: SessionRecord?

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("Past sessions")
                .font(.title2.bold())
            if let message {
                Text(message)
                    .foregroundStyle(.orange)
            }
            List(sessions) { session in
                HStack {
                    Text(session.startedAt.formatted(date: .abbreviated, time: .shortened))
                    Text(session.exerciseName)
                        .foregroundStyle(.secondary)
                    Spacer()
                    Button("Open") { open(session) }
                }
            }
            HStack {
                Spacer()
                Button("Close") { dismiss() }
                    .keyboardShortcut(.cancelAction)
            }
        }
        .padding(20)
        .frame(width: 520, height: 420)
        .task { await load() }
        .sheet(item: $opened) { record in
            ReportView(session: record, thresholds: thresholds, canRetry: false, retry: { _ in })
        }
    }

    /// Off the main actor: every session file has to be parsed.
    private func load() async {
        do {
            let result = try await Task.detached { try Storage().sessionSummaries() }.value
            sessions = result.sessions
            if result.unreadable > 0 {
                message = "\(result.unreadable) session files could not be read."
            }
        } catch {
            message = "Cannot read past sessions: \(error.localizedDescription)"
        }
    }

    /// Off the main actor: a long session is megabytes of JSON.
    private func open(_ session: Storage.SessionSummary) {
        Task {
            do {
                opened = try await Task.detached { try Storage().loadSession(at: session.url) }.value
            } catch {
                message = "Cannot open the session: \(error.localizedDescription)"
            }
        }
    }
}
