import Foundation
import Testing
@testable import PerchCore

/// The process logger is sill LogKit's family default for perch: the file
/// and the switch every perch doc, script and bug template names.
@Suite struct LoggingTests {
    @Test func processLoggerWritesThePerchLog() {
        #expect(log.path == "/tmp/perch.log")
    }

    /// `PERCH_DEBUG` is the switch, read once at launch; presence is the
    /// signal (there is no `--debug` flag).
    @Test func processLoggerIsSwitchedByPerchDebug() {
        let set = ProcessInfo.processInfo.environment["PERCH_DEBUG"] != nil
        #expect(log.debugEnabled == set)
    }
}
