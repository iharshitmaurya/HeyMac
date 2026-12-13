import Foundation
import Testing
@testable import HeyMacApp

struct InstanceLockTests {
    @Test func onlyOneConcurrentLauncherWins() throws {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: directory) }
        let results = NSLock()
        var owners = [InstanceLock]()
        var failures = [Error]()
        DispatchQueue.concurrentPerform(iterations: 16) { _ in
            do {
                if let owner = try InstanceLock(directory: directory) {
                    results.withLock { owners.append(owner) }
                }
            } catch {
                results.withLock { failures.append(error) }
            }
        }
        #expect(failures.isEmpty)
        #expect(owners.count == 1)
        #expect(try InstanceLock(directory: directory) == nil)
        owners.removeAll()
        #expect(try InstanceLock(directory: directory) != nil)
    }

    @Test func invalidDirectoryThrowsInsteadOfReportingAnotherInstance() throws {
        let file = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try Data().write(to: file)
        defer { try? FileManager.default.removeItem(at: file) }
        #expect(throws: (any Error).self) { try InstanceLock(directory: file) }
    }

    @Test func cleanQuitStopsRetriesUnlessTheAgentItselfIsQuitting() throws {
        let root = URL(fileURLWithPath: #filePath).deletingLastPathComponent()
            .deletingLastPathComponent().deletingLastPathComponent()
        let data = try Data(contentsOf: root.appendingPathComponent("packaging/com.heymac.app.agent.plist"))
        struct Agent: Decodable { let ProgramArguments: [String] }
        let arguments = try PropertyListDecoder().decode(Agent.self, from: data).ProgramArguments
        #expect(!AppLockAgent.shouldUnregisterOnQuit(appLockEnabled: true, arguments: arguments))
        #expect(AppLockAgent.shouldUnregisterOnQuit(appLockEnabled: true, arguments: ["HeyMac"]))
        #expect(AppLockAgent.shouldUnregisterOnQuit(appLockEnabled: false, arguments: arguments))
        #expect(AppLockAgent.shouldUnregisterOnQuit(appLockEnabled: false, arguments: ["HeyMac"]))
    }
}
