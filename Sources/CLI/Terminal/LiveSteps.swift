// LiveSteps.swift
//
// A list of steps for long commands (vz up, vz image pull, vz down):
//
//   ✓ checksums  SHA512SUMS                    0.3s
//   ⠹ download   debian-13-genericcloud.tar.xz
//     ━━━━━━━━━━━━━━━━━━╸━━━━━━━━━  68%  241/354 MB  12 MB/s  9s left
//
// On a terminal the block redraws in place: a spinner while a step runs,
// then ✓ or ✗ with its time; progress bars disappear when their step ends.
// Without a terminal only finished steps are printed, one line each, so logs
// stay readable. Disabled (for --json) it prints nothing.

import Foundation
import Synchronization

final class LiveSteps: Sendable {
    enum Outcome: Sendable { case done, failed, warning }

    private enum Phase {
        case pending, running
        case finished(Outcome)
    }

    private struct Step {
        var id: String
        var label: String
        var detail = ""
        var phase = Phase.pending
        var started: ContinuousClock.Instant?
        var elapsed: Duration?
        var showTime = true
        /// 0...1 when the step knows how far it is.
        var fraction: Double?
        var progress = ""
        var printed = false
    }

    private struct Board {
        var steps: [Step] = []
        var drawnLines = 0
        var lastDraw = ContinuousClock.now - .seconds(1)
        var ended = false
    }

    private let enabled: Bool
    private let live: Bool
    private let board = Mutex(Board())

    init(enabled: Bool = true) {
        self.enabled = enabled
        self.live = enabled && TermStream.out.isTerminal
    }

    // MARK: Changing steps

    /// Adds a step that has not started yet, shown dim.
    func add(_ id: String, _ label: String, detail: String = "") {
        change(id, label: label) { step in
            step.detail = detail
        }
    }

    /// Starts a step (adding it if needed). Steps still running before it are not touched.
    func start(_ id: String, _ label: String? = nil, detail: String? = nil) {
        change(id, label: label ?? id) { step in
            if case .pending = step.phase {
                step.phase = .running
                step.started = .now
            }
            if let detail { step.detail = detail }
        }
    }

    /// New detail or progress for a running step.
    func update(_ id: String, detail: String? = nil, fraction: Double? = nil, progress: String? = nil) {
        change(id, label: id) { step in
            if case .pending = step.phase {
                step.phase = .running
                step.started = .now
            }
            if let detail { step.detail = detail }
            if let fraction { step.fraction = min(max(fraction, 0), 1) }
            if let progress { step.progress = progress }
        }
    }

    /// Ends a step: ✓, ✗ or !, with its time unless `time` is false.
    func finish(
        _ id: String,
        _ outcome: Outcome = .done,
        label: String? = nil,
        detail: String? = nil,
        time: Bool = true
    ) {
        change(id, label: label ?? id) { step in
            if case .finished = step.phase { return }
            step.elapsed = step.started.map { ContinuousClock.now - $0 }
            step.phase = .finished(outcome)
            step.showTime = time && step.elapsed != nil
            step.fraction = nil
            step.progress = ""
            if let label { step.label = label }
            if let detail { step.detail = detail }
        }
    }

    /// Ends every running step, for example when the command failed.
    func finishRunning(_ outcome: Outcome) {
        let running = board.withLock { board in
            board.steps.filter { if case .running = $0.phase { true } else { false } }.map(\.id)
        }
        for id in running { finish(id, outcome) }
    }

    func isFinished(_ id: String) -> Bool {
        board.withLock { board in
            guard let step = board.steps.first(where: { $0.id == id }) else { return false }
            if case .finished = step.phase { return true }
            return false
        }
    }

    /// Redraws the spinners. Cheap: at most one frame every 80 ms.
    func tick() {
        board.withLock { board in draw(&board, force: false) }
    }

    /// Final frame: steps that never started are dropped.
    func end() {
        guard enabled else { return }
        board.withLock { board in
            guard !board.ended else { return }
            board.steps.removeAll { if case .pending = $0.phase { true } else { false } }
            draw(&board, force: true)
            board.drawnLines = 0
            board.ended = true
        }
    }

    /// Runs `work` off the main actor while the spinner turns.
    func whileRunning<T: Sendable>(_ work: @escaping @Sendable () async throws -> T) async throws -> T {
        let ticker = Task { [self] in
            while !Task.isCancelled {
                tick()
                try? await Task.sleep(for: .milliseconds(80))
            }
        }
        defer { ticker.cancel() }
        return try await Task.detached { try await work() }.value
    }

    private func change(_ id: String, label: String, _ body: (inout Step) -> Void) {
        guard enabled else { return }
        board.withLock { board in
            if let index = board.steps.firstIndex(where: { $0.id == id }) {
                let before = phaseKey(board.steps[index].phase)
                body(&board.steps[index])
                draw(&board, force: before != phaseKey(board.steps[index].phase))
            } else {
                var step = Step(id: id, label: label)
                body(&step)
                board.steps.append(step)
                draw(&board, force: true)
            }
        }
    }

    private func phaseKey(_ phase: Phase) -> Int {
        switch phase {
        case .pending: 0
        case .running: 1
        case .finished: 2
        }
    }

    // MARK: Drawing

    private func draw(_ board: inout Board, force: Bool) {
        guard enabled, !board.ended else { return }
        if !live {
            // Pipes and files: each finished step once, as a plain line.
            let lines = lines(board.steps, printing: true)
            for index in board.steps.indices {
                if case .finished = board.steps[index].phase, !board.steps[index].printed {
                    board.steps[index].printed = true
                    Screen.print(lines[index])
                }
            }
            return
        }
        let now = ContinuousClock.now
        guard force || now - board.lastDraw >= .milliseconds(80) else { return }
        board.lastDraw = now
        let width = Screen.width - 1
        let frame = lines(board.steps, printing: false).flatMap { $0.split(separator: "\n").map(String.init) }
            .map { Ansi.truncate($0, width) }
        var text = ""
        if board.drawnLines > 0 {
            // Back to the first line of the block, then clear it to the end of the screen.
            text += "\u{1B}[\(board.drawnLines)F\u{1B}[J"
        }
        text += frame.map { $0 + "\n" }.joined()
        Screen.raw(text, endsLine: !frame.isEmpty)
        board.drawnLines = frame.count
    }

    /// One entry per step; a running step with progress has a second line for the bar.
    private func lines(_ steps: [Step], printing: Bool) -> [String] {
        let labelWidth = steps.map(\.label.count).max() ?? 0
        // Steps without a time (a long URL) do not push the times to the right.
        let detailWidth = steps.filter(\.showTime).map { Ansi.width($0.detail) }.max() ?? 0
        let frame = Int(ContinuousClock.now.durationSinceEpoch / .milliseconds(80)) % Glyph.spinner.count
        return steps.map { step in
            let glyph: String
            var label = Ansi.pad(step.label, labelWidth)
            var detail = step.detail
            switch step.phase {
            case .pending:
                glyph = Glyph.pending.dim
                label = label.dim
                detail = Ansi.strip(detail).dim
            case .running:
                glyph = Glyph.spinner[frame].cyan
            case .finished(.done):
                glyph = Glyph.ok.green
            case .finished(.failed):
                glyph = Glyph.fail.red.bold
                label = label.red
            case .finished(.warning):
                glyph = Glyph.warn.yellow.bold
            }
            var line = Term.indent + glyph + " " + label
            if !detail.isEmpty || step.showTime { line += "  " + Ansi.pad(detail, detailWidth) }
            if step.showTime, let elapsed = step.elapsed {
                line += "  " + Output.duration(elapsed).dim
            }
            while line.hasSuffix(" ") { line.removeLast() }
            if !printing, case .running = step.phase, step.fraction != nil || !step.progress.isEmpty {
                line += "\n" + Term.indent + "  " + Self.bar(step.fraction) + "  " + step.progress
            }
            return line
        }
    }

    /// ━━━━━━━━━╸━━━━━ in cyan over dim, or a sliding block when the total is unknown.
    static func bar(_ fraction: Double?, width: Int = 30) -> String {
        guard let fraction else {
            let position = Int(ContinuousClock.now.durationSinceEpoch / .milliseconds(60)) % width
            let cells = (0..<width).map { index in abs(index - position) < 3 ? "━".cyan : "━".dim }
            return cells.joined()
        }
        let filled = Int((fraction * Double(width)).rounded(.down))
        if filled >= width { return String(repeating: "━", count: width).cyan }
        let head = filled > 0 ? "╸" : ""
        let done = String(repeating: "━", count: filled)
        let rest = String(repeating: "━", count: width - filled - head.count)
        return (done + head).cyan + rest.dim
    }
}

extension ContinuousClock.Instant {
    /// Time since an arbitrary fixed point: enough to animate a spinner.
    fileprivate var durationSinceEpoch: Duration {
        self - ContinuousClock.Instant.reference
    }

    private static let reference = ContinuousClock.now
}

/// Byte counts and rates for progress lines.
enum Bytes {
    static func text(_ bytes: UInt64) -> String {
        let value = Double(bytes)
        if value >= 1e9 { return String(format: "%.1f GB", value / 1e9) }
        if value >= 1e6 { return String(format: "%.0f MB", value / 1e6) }
        if value >= 1e3 { return String(format: "%.0f kB", value / 1e3) }
        return "\(bytes) B"
    }

    /// "241/354 MB": both in the unit of the total.
    static func pair(_ done: UInt64, _ total: UInt64) -> String {
        let value = Double(total)
        let (divisor, unit) = value >= 1e9 ? (1e9, "GB") : value >= 1e6 ? (1e6, "MB") : (1e3, "kB")
        let format = divisor == 1e9 ? "%.1f/%.1f %@" : "%.0f/%.0f %@"
        return String(format: format, Double(done) / divisor, value / divisor, unit)
    }

    /// "9s left", "3 min left".
    static func remaining(_ seconds: Double) -> String {
        guard seconds.isFinite, seconds >= 0 else { return "" }
        if seconds < 60 { return "\(Int(seconds.rounded(.up)))s left" }
        return "\(Int((seconds / 60).rounded(.up))) min left"
    }
}
