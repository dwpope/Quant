import XCTest

/// Guards the `nonisolated deinit` rule by reading the source (2026-12-04).
///
/// Every class in the app is on the main actor unless it says otherwise, and on iOS 26.2 releasing
/// one without `nonisolated deinit` from an XCTest method aborts the whole test run. Newer simulators
/// don't crash, so `DeviceStillnessService` passed on the Mac and failed five pushes on GitHub.
final class DeinitConventionTests: XCTestCase {

    func test_everyClassAppModelCanOwn_hasANonisolatedDeinit() throws {
        let app = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent()   // PostureLogicTests
            .deletingLastPathComponent()   // Tests
            .deletingLastPathComponent()   // PostureLogic
            .deletingLastPathComponent()   // repository root
            .appendingPathComponent("Quant")
        var files = [app.appendingPathComponent("AppModel.swift")]
        for folder in ["Models", "Services"] {
            files += try FileManager.default.contentsOfDirectory(at: app.appendingPathComponent(folder),
                                                                 includingPropertiesForKeys: nil)
                .filter { $0.pathExtension == "swift" }
        }

        var found = 0
        for file in files {
            let lines = try String(contentsOf: file, encoding: .utf8).components(separatedBy: "\n")
            let classes = lines.filter {
                $0.range(of: #"^\s*((public|private|fileprivate|final)\s+)*class [A-Z]"#,
                         options: .regularExpression) != nil
            }
            let deinits = lines.filter { $0.contains("nonisolated deinit") && !$0.contains("//") }
            found += classes.count
            XCTAssertEqual(classes.count, deinits.count,
                           "\(file.lastPathComponent): every class here needs `nonisolated deinit {}`")
        }
        XCTAssertGreaterThan(found, 10, "the classes weren't found")
    }
}
