import Foundation

/// What hosts a session: a terminal the user typed `claude` into, or a background
/// job Claude Code spawned on its own.
///
/// Observed `kind` values (Claude Code 2.1.296): `interactive` for a terminal
/// session and `bg` for a background job. A background job has no window to
/// switch to, so the widget presents it apart from terminals.
public enum SessionKind: Equatable {
    case terminal
    case background

    /// Normalizes a raw registry value. Only `bg` is treated as background;
    /// absent or unrecognized values fall back to `terminal`, the shape every
    /// record had before the field appeared.
    public init(raw: String?) {
        self = raw == "bg" ? .background : .terminal
    }
}
