import XCTest
@testable import FleetWidgetCore

final class EditorWindowsTests: XCTestCase {
    /// Trimmed from a real Cursor `storage.json`.
    private let storage = """
    {
      "windowsState": {
        "lastActiveWindow": { "folder": "file:///Users/x/Dev/0.%20Dapta/claude_widget" },
        "openedWindows": [
          { "folder": "file:///Users/x/Dev/0.%20Dapta/data-room" },
          { "folder": "file:///Users/x/nico-os/01%20-%20Dapta/projects/series-a/crm" },
          { "folder": "file:///Users/x/Dev/0.%20Dapta/claude_widget" },
          { "workspace": { "configPath": "file:///Users/x/team.code-workspace" } }
        ]
      }
    }
    """.data(using: .utf8)!

    func testParsesOpenFoldersDecodingPercentEscapes() {
        XCTAssertEqual(EditorWindows.openFolders(fromStorage: storage), [
            "/Users/x/Dev/0. Dapta/data-room",
            "/Users/x/nico-os/01 - Dapta/projects/series-a/crm",
            "/Users/x/Dev/0. Dapta/claude_widget",
        ])
    }

    func testUnreadableStorageYieldsNoFolders() {
        XCTAssertEqual(EditorWindows.openFolders(fromStorage: Data("not json".utf8)), [])
        XCTAssertEqual(EditorWindows.openFolders(fromStorage: Data("{}".utf8)), [])
    }

    func testExactFolderMatches() {
        let folders = EditorWindows.openFolders(fromStorage: storage)
        XCTAssertEqual(
            EditorWindows.folder(containing: "/Users/x/nico-os/01 - Dapta/projects/series-a/crm", among: folders),
            "/Users/x/nico-os/01 - Dapta/projects/series-a/crm")
    }

    func testSubdirectoryMatchesItsWindow() {
        let folders = ["/Users/x/repo", "/Users/x/repo/packages/api"]
        XCTAssertEqual(EditorWindows.folder(containing: "/Users/x/repo/packages/api/src", among: folders),
                       "/Users/x/repo/packages/api")
        XCTAssertEqual(EditorWindows.folder(containing: "/Users/x/repo/docs", among: folders),
                       "/Users/x/repo")
    }

    func testSiblingWithSharedPrefixDoesNotMatch() {
        XCTAssertNil(EditorWindows.folder(containing: "/Users/x/crm-archive", among: ["/Users/x/crm"]))
    }

    func testUnrelatedDirectoryHasNoWindow() {
        XCTAssertNil(EditorWindows.folder(containing: "/tmp/elsewhere", among: ["/Users/x/repo"]))
    }
}
