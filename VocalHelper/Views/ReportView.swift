import SwiftUI
import VocalCore

struct ReportView: View {
    let session: SessionRecord
    let thresholds: Thresholds
    let canRetry: Bool
    /// Called with the index of the step to sing again.
    let retry: (Int) -> Void
    @Environment(\.dismiss) private var dismiss
    @State private var export: CSVDocument?
    @State private var exportError: String?
    /// Computed once, off the main actor: a long session takes a while, and the parent redraws often.
    @State private var report: SessionReport?
    @State private var isPreparingExport = false

    private struct Row: Identifiable {
        var id: UUID
        var index: Int
        var target: String
        var detected: String
        var signed: String
        var absolute: String
        var semitones: String
        var inTolerance: String
        var stableHit: String
        var coverage: String
        var attempts: Int
        var accuracy: Accuracy
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            Text("Report: \(session.exerciseName)")
                .font(.title2.bold())
            Text("Green ≤ \(Int(thresholds.green)) ¢, red > \(Int(thresholds.red)) ¢, A4 = \(tunings) Hz")
                .foregroundStyle(.secondary)

            if let report {
                content(report)
            } else {
                ProgressView("Calculating…")
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            }

            HStack {
                Button("Export CSV…") { prepareExport() }
                    .disabled(isPreparingExport)
                if isPreparingExport {
                    ProgressView()
                        .controlSize(.small)
                }
                if let exportError {
                    Text(exportError)
                        .foregroundStyle(.orange)
                }
                Spacer()
                Button("Close") { dismiss() }
                    .keyboardShortcut(.cancelAction)
            }
        }
        .padding(20)
        .frame(minWidth: 960, minHeight: 460)
        .task(id: thresholds) {
            report = await Task.detached { [session, thresholds] in
                session.report(thresholds: thresholds)
            }.value
        }
        .fileExporter(
            isPresented: Binding(get: { export != nil }, set: { if !$0 { export = nil } }),
            document: export,
            contentType: .commaSeparatedText,
            defaultFilename: "vocal-helper-\(session.startedAt.formatted(.iso8601.year().month().day()))"
        ) { result in
            if case let .failure(error) = result {
                exportError = "Cannot export: \(error.localizedDescription)"
            } else {
                exportError = nil
            }
        }
    }

    private var tunings: String {
        session.tunings.map { "\(Int($0))" }.joined(separator: ", ")
    }

    private func prepareExport() {
        isPreparingExport = true
        Task {
            let text = await Task.detached { [session] in CSVExporter.csv(session) }.value
            export = CSVDocument(text: text)
            isPreparingExport = false
        }
    }

    @ViewBuilder
    private func content(_ report: SessionReport) -> some View {
        aggregates(report)

        if let scale = report.scale {
            breakdown(scale)
        } else {
            stepTable(report)
        }
    }

    @ViewBuilder
    private func breakdown(_ scale: ScaleBreakdown) -> some View {
        Text("By target note, all attempts. Out of set: \(Self.percent(scale.outOfSetRatio)) of the time, "
            + "out of range: \(Self.percent(scale.outOfRangeRatio)).")
        Table(scale.notes) {
            TableColumn("Note") { (note: NoteReport) in Text(PitchMath.noteName(midi: note.midi)) }
            TableColumn("Time") { (note: NoteReport) in Text(Self.seconds(note.duration)) }
            TableColumn("Signed") { (note: NoteReport) in
                let accuracy = thresholds.classify(cents: note.medianSignedCents)
                Text("\(Self.signed(note.medianSignedCents)) \(accuracy.symbol)")
                    .foregroundStyle(accuracy.color)
            }
            TableColumn("Absolute") { (note: NoteReport) in Text(Self.absolute(note.medianAbsCents)) }
            TableColumn("In tolerance") { (note: NoteReport) in Text(Self.percent(note.inToleranceRatio)) }
        }
        .monospacedDigit()
    }

    private func stepTable(_ report: SessionReport) -> some View {
        Table(of: Row.self) {
            Group {
                TableColumn("Step") { (row: Row) in Text("\(row.index + 1)") }
                    .width(36)
                TableColumn("Target", value: \Row.target)
                TableColumn("Sung", value: \Row.detected)
                TableColumn("Signed") { (row: Row) in
                    Text("\(row.signed) \(row.accuracy.symbol)")
                        .foregroundStyle(row.accuracy.color)
                }
                TableColumn("Absolute", value: \Row.absolute)
                TableColumn("Wrong note", value: \Row.semitones)
            }
            Group {
                TableColumn("In tolerance", value: \Row.inTolerance)
                TableColumn("Stable hit", value: \Row.stableHit)
                TableColumn("Signal", value: \Row.coverage)
                TableColumn("Attempts") { (row: Row) in Text("\(row.attempts)") }
                TableColumn("") { (row: Row) in
                    Button("Retry") {
                        dismiss()
                        retry(row.index)
                    }
                    .disabled(!canRetry)
                }
            }
        } rows: {
            ForEach(rows(report)) { TableRow($0) }
        }
        .monospacedDigit()
    }

    private func aggregates(_ report: SessionReport) -> some View {
        let latest = report.latestAttempts
        let all = report.allAttempts
        let lines: [(String, (AggregateStats) -> String)] = [
            ("Attempts", { "\($0.attemptCount)" }),
            ("Median error, signed", { Self.signed($0.medianSignedCents) }),
            ("Median error, absolute", { Self.absolute($0.medianAbsCents) }),
            ("In tolerance", { Self.percent($0.inToleranceRatio) }),
            ("Signal coverage", { Self.percent($0.validCoverage) }),
            ("Stable hit, total", { Self.seconds($0.totalStableHit) }),
        ]
        return Grid(alignment: .leading, horizontalSpacing: 32, verticalSpacing: 4) {
            GridRow {
                Text("")
                Text("Latest attempts").bold()
                Text("All attempts").bold()
            }
            ForEach(lines, id: \.0) { title, value in
                GridRow {
                    Text(title)
                    Text(value(latest))
                    Text(value(all))
                }
            }
        }
        .monospacedDigit()
    }

    private func rows(_ report: SessionReport) -> [Row] {
        report.steps.enumerated().map { index, step in
            let stats = step.latestStats
            let target = TrainerModel.note(of: step.step).map { PitchMath.noteName(midi: $0) }
            return Row(
                id: step.step.id,
                index: index,
                target: target ?? "—",
                detected: stats?.detectedMidi.map { PitchMath.noteName(midi: $0) } ?? "—",
                signed: Self.signed(stats?.medianSignedCents),
                absolute: Self.absolute(stats?.medianAbsCents),
                semitones: Self.semitones(stats?.semitoneOffset),
                inTolerance: Self.percent(stats?.inToleranceRatio),
                stableHit: stats.map { Self.seconds($0.longestStableHit) } ?? "—",
                coverage: Self.percent(stats?.validCoverage),
                attempts: step.attemptCount,
                accuracy: thresholds.classify(cents: stats?.medianSignedCents)
            )
        }
    }

    private static func signed(_ cents: Double?) -> String {
        cents?.signedCents ?? "—"
    }

    private static func absolute(_ cents: Double?) -> String {
        cents.map { "\($0.formatted(.number.precision(.fractionLength(0)))) ¢" } ?? "—"
    }

    private static func percent(_ ratio: Double?) -> String {
        ratio?.formatted(.percent.precision(.fractionLength(0))) ?? "—"
    }

    private static func seconds(_ value: TimeInterval) -> String {
        "\(value.formatted(.number.precision(.fractionLength(2)))) s"
    }

    private static func semitones(_ offset: Int?) -> String {
        guard let offset, offset != 0 else { return "—" }
        return "\(offset.formatted(.number.sign(strategy: .always()))) semitones"
    }
}
