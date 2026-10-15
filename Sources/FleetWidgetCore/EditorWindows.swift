import Foundation

/// The folders a VS Code–family editor (Cursor, VS Code) has open, one per window.
///
/// The editor records them in `<Application Support>/<editor>/User/globalStorage/
/// storage.json` under `windowsState`. Opening one of those folders again makes
/// the editor focus the window that already has it, on whatever Space it is on,
/// which is how a session row reaches its window without Accessibility (which
/// only sees windows on the current Space).
///
/// This file is another app's internal state, read and never written. When it
/// is missing or its shape changes, the caller falls back to other strategies.
public enum EditorWindows {
    /// Open-window folder paths from a `storage.json` payload.
    public static func openFolders(fromStorage data: Data) -> [String] {
        guard let root = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any],
              let state = root["windowsState"] as? [String: Any] else { return [] }

        var windows = (state["openedWindows"] as? [[String: Any]]) ?? []
        if let last = state["lastActiveWindow"] as? [String: Any] { windows.append(last) }

        var seen = Set<String>()
        var folders: [String] = []
        for window in windows {
            guard let uri = window["folder"] as? String,
                  let url = URL(string: uri), url.isFileURL else { continue }
            let path = url.standardizedFileURL.path
            if seen.insert(path).inserted { folders.append(path) }
        }
        return folders
    }

    /// The deepest open folder that is `cwd` itself or one of its ancestors.
    public static func folder(containing cwd: String, among folders: [String]) -> String? {
        let target = (cwd as NSString).standardizingPath
        return folders
            .filter { folder in
                let base = (folder as NSString).standardizingPath
                return target == base || target.hasPrefix(base == "/" ? "/" : base + "/")
            }
            .max { $0.count < $1.count }
    }

    /// Where an editor keeps `storage.json`, given its Application Support folder
    /// name (`Cursor`, `Code`).
    public static func storageURL(supportFolder: String) -> URL {
        return FileManager.default.homeDirectoryForCurrentUser
            .appendingPathComponent("Library/Application Support", isDirectory: true)
            .appendingPathComponent(supportFolder, isDirectory: true)
            .appendingPathComponent("User/globalStorage/storage.json")
    }
}
