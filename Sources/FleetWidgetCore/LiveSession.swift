import Foundation

/// A Claude Code session confirmed live at poll time, normalized for display.
public struct LiveSession: Equatable {
    public let pid: Int32
    public let sessionId: String
    public let label: String
    public let cwd: String
    public let status: SessionStatus
    /// Terminal session or background job.
    public let kind: SessionKind
    /// The process running inside the terminal tab that shows this session, used
    /// to find that terminal's window. Usually `pid`; for a background job a
    /// terminal is attached to, the attached terminal's pid; nil for a job with
    /// no terminal at all.
    public let terminalPid: Int32?
    /// Why the session is blocked, when `status == .waiting`.
    ///
    /// Claude Code's vocabulary (2.1.240): "sandbox request", "input needed",
    /// "worker request", "dialog open", or the text of the topmost dialog.
    public let waitingFor: String?
    public let statusChangedAt: Date?
    public let startedAt: Date?

    public init(
        pid: Int32,
        sessionId: String,
        label: String,
        cwd: String,
        status: SessionStatus,
        kind: SessionKind = .terminal,
        terminalPid: Int32? = nil,
        waitingFor: String?,
        statusChangedAt: Date?,
        startedAt: Date?
    ) {
        self.pid = pid
        self.sessionId = sessionId
        self.label = label
        self.cwd = cwd
        self.status = status
        self.kind = kind
        self.terminalPid = terminalPid ?? (kind == .terminal ? pid : nil)
        self.waitingFor = waitingFor
        self.statusChangedAt = statusChangedAt
        self.startedAt = startedAt
    }

    /// `attachedTerminalPid` marks a background job that a terminal is attached
    /// to: the job is then presented as a terminal session hosted by that pid.
    public init(record: SessionRecord, attachedTerminalPid: Int32? = nil) {
        self.init(
            pid: record.pid,
            sessionId: record.sessionId,
            label: record.displayLabel,
            cwd: record.cwd,
            status: SessionStatus(raw: record.status),
            kind: attachedTerminalPid == nil ? SessionKind(raw: record.kind) : .terminal,
            terminalPid: attachedTerminalPid,
            waitingFor: record.waitingFor,
            statusChangedAt: record.statusChangedAt,
            startedAt: record.startedDate
        )
    }

    /// Seconds spent in the current status, or nil when the source timestamp is
    /// unavailable. Never reports zero to stand in for "unknown".
    public func elapsedInStatus(at now: Date) -> TimeInterval? {
        guard let changed = statusChangedAt else { return nil }
        let elapsed = now.timeIntervalSince(changed)
        return elapsed < 0 ? 0 : elapsed
    }
}
