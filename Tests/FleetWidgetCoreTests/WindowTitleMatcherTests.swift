import XCTest
@testable import FleetWidgetCore

final class WindowTitleMatcherTests: XCTestCase {
    private let home = "/Users/x"

    func testMatchesFolderNamedInEditorTitle() {
        let titles = ["notes.md — dapta-series-a-data-room", "SessionRegistry.swift — claude_widget"]
        XCTAssertEqual(WindowTitleMatcher.bestMatch(
            cwd: "/Users/x/Dev/claude_widget", titles: titles, home: home), 1)
    }

    func testDeepestMatchingFolderWins() {
        // The session sits in series-a/crm; one window has the repo root open,
        // another the crm folder itself. The closer one is the better guess.
        let titles = ["index.md — nico-os", "contacts.csv — crm"]
        XCTAssertEqual(WindowTitleMatcher.bestMatch(
            cwd: "/Users/x/nico-os/projects/series-a/crm", titles: titles, home: home), 1)
    }

    func testFallsBackToAncestorFolder() {
        let titles = ["index.md — nico-os"]
        XCTAssertEqual(WindowTitleMatcher.bestMatch(
            cwd: "/Users/x/nico-os/projects/series-a/crm", titles: titles, home: home), 0)
    }

    func testExactSegmentBeatsSubstring() {
        // "crm" appears inside "crm-archive", but only the second window is the
        // crm folder itself.
        let titles = ["a.md — crm-archive", "b.md — crm"]
        XCTAssertEqual(WindowTitleMatcher.bestMatch(
            cwd: "/Users/x/crm", titles: titles, home: home), 1)
    }

    func testIgnoresComponentsAboveHome() {
        // "x" is the account name; it must not match a window that happens to
        // contain the letter.
        XCTAssertNil(WindowTitleMatcher.bestMatch(
            cwd: "/Users/x/project", titles: ["xcode notes"], home: home))
    }

    func testNoWindowsYieldsNil() {
        XCTAssertNil(WindowTitleMatcher.bestMatch(cwd: "/Users/x/project", titles: [], home: home))
    }
}
