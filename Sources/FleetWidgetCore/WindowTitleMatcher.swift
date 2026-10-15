import Foundation

/// Picks which of a terminal app's windows most likely holds a session, from the
/// session's working directory and the windows' titles.
///
/// Editors with an integrated terminal (Cursor, VS Code) title each window after
/// the open folder, as in `README.md — crm`. The session's directory may be that
/// folder or somewhere beneath it, so the directory's components are tried from
/// deepest to shallowest, and the deepest one that names a window wins.
public enum WindowTitleMatcher {
    /// Index into `titles` of the best window, or nil when none matches.
    public static func bestMatch(cwd: String, titles: [String], home: String = NSHomeDirectory()) -> Int? {
        let candidates = components(of: cwd, home: home).reversed()

        // First pass: a title segment that is exactly the folder name, which is
        // how the folder appears in an editor title. Second pass: anywhere in the
        // title, for apps that format titles differently.
        for name in candidates {
            if let index = titles.firstIndex(where: { segments(of: $0).contains(name) }) {
                return index
            }
        }
        for name in candidates {
            if let index = titles.firstIndex(where: { $0.contains(name) }) {
                return index
            }
        }
        return nil
    }

    /// Path components below the home directory, shallowest first. Components
    /// above it (`Users`, the account name) would match unrelated windows.
    static func components(of cwd: String, home: String) -> [String] {
        let path = (cwd as NSString).standardizingPath
        let homePath = (home as NSString).standardizingPath
        let relative: String
        if path.hasPrefix(homePath + "/") {
            relative = String(path.dropFirst(homePath.count + 1))
        } else {
            relative = path
        }
        return relative.split(separator: "/").map(String.init).filter { !$0.isEmpty }
    }

    /// A title split on the separators editors put between file and folder.
    static func segments(of title: String) -> [String] {
        return title
            .components(separatedBy: " — ")
            .flatMap { $0.components(separatedBy: " - ") }
            .map { $0.trimmingCharacters(in: .whitespaces) }
    }
}
