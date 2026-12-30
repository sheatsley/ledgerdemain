import Foundation
import Testing
@testable import LedgerKit

private final class FakeKeychain: SignInKeychain {
    struct Refused: DescribedError { var description: String { "refused" } }
    var items: [String: String] = [:]
    var refusesToDelete: Set<String> = []

    func save(_ signIn: String, for server: String) throws { items[server] = signIn }
    func delete(for server: String) throws {
        if refusesToDelete.contains(server) { throw Refused() }
        items[server] = nil
    }
}

@Suite struct SignInTests {
    private let keychain = FakeKeychain()
    private let folder = NSTemporaryDirectory() + "ledgerdemain-" + UUID().uuidString
    private var path: String { folder + "/config.toml" }
    private var signIns: SignIns { SignIns(path: path, keychain: keychain) }

    private let old = Source(service: .gitea, server: "https://old.example", label: "l", exclude: ["x"])
    private let new = Source(service: .gitea, server: "https://new.example", label: "l", exclude: ["x"])
    private let gitHub = Source(service: .github, label: "l")

    /// A config on disk with these sources, each with a sign-in.
    private func setUp(_ sources: Source...) throws -> Config {
        let config = Config(sources: sources)
        try config.save(path: path)
        for source in sources { keychain.items[source.server] = "stored" }
        return config
    }

    @Test func aSignInBelongsToItsServer() {
        var relabeled = old
        relabeled.label = "other"
        #expect(relabeled.keepsSignIn(of: old))
        #expect(!new.keepsSignIn(of: old))
        #expect(!gitHub.keepsSignIn(of: old))
    }

    @Test func aSourceWithOwnersStaysOnItsServer() throws {
        defer { try? FileManager.default.removeItem(atPath: folder) }
        var owned = old, moved = new, relabeled = old
        owned.owners = ["me"]
        moved.owners = ["me"]
        relabeled.owners = ["me"]
        relabeled.label = "other"
        let config = try signIns.save(owned, signIn: "a", in: Config())
        #expect(throws: Source.OwnersStay.self) { try signIns.save(moved, replacing: owned, signIn: "b", in: config) }
        #expect(throws: Source.OwnersStay.self) { try new.checkMove(from: owned) }
        #expect(keychain.items == [old.server: "a"])
        #expect(try Config.load(path: path) == config)
        #expect(try signIns.save(relabeled, replacing: owned, signIn: nil, in: config).sources == [relabeled])
    }

    @Test func addsAndReplaces() throws {
        defer { try? FileManager.default.removeItem(atPath: folder) }
        var config = try signIns.save(old, signIn: "a", in: Config())
        #expect(keychain.items == [old.server: "a"])
        config = try signIns.save(gitHub, signIn: "g", in: config)

        // The same server, without a new sign-in: the stored one is not touched
        var relabeled = old
        relabeled.label = "other"
        config = try signIns.save(relabeled, replacing: old, signIn: nil, in: config)
        #expect(keychain.items == [old.server: "a", gitHub.server: "g"])

        // Another server: the old sign-in goes, the place in the list stays
        config = try signIns.save(new, replacing: relabeled, signIn: "b", in: config)
        #expect(config.sources == [new, gitHub])
        #expect(keychain.items == [new.server: "b", gitHub.server: "g"])
        #expect(try Config.load(path: path) == config)
    }

    @Test func undoesAChangeOfServerWhenTheOldSignInStays() throws {
        defer { try? FileManager.default.removeItem(atPath: folder) }
        let config = try setUp(old)
        keychain.refusesToDelete = [old.server]
        #expect(throws: SignInError.notRemoved(server: old.server, reason: "refused")) {
            try signIns.save(new, replacing: old, signIn: "b", in: config)
        }
        #expect(keychain.items == [old.server: "stored"])
        #expect(try Config.load(path: path) == config)
    }

    @Test func storesNoSignInWhenTheConfigCannotBeWritten() throws {
        // A file where the folder should be
        try "".write(toFile: folder, atomically: true, encoding: .utf8)
        defer { try? FileManager.default.removeItem(atPath: folder) }
        #expect(throws: (any Error).self) { try signIns.save(new, signIn: "b", in: Config()) }
        #expect(keychain.items.isEmpty)
    }

    @Test func removes() throws {
        defer { try? FileManager.default.removeItem(atPath: folder) }
        let config = try setUp(old, gitHub)
        keychain.refusesToDelete = [old.server]
        #expect(throws: SignInError.self) { try signIns.remove(old, from: config) }
        #expect(try Config.load(path: path) == config)

        keychain.refusesToDelete = []
        #expect(try signIns.remove(old, from: config).sources == [gitHub])
        #expect(try Config.load(path: path).sources == [gitHub])
        #expect(keychain.items == [gitHub.server: "stored"])
    }

    @Test func storesARenewedSignInOnlyWhileItsServerIsSetUp() throws {
        defer { try? FileManager.default.removeItem(atPath: folder) }
        let config = try setUp(gitHub)
        try signIns.storeRenewed("renewed", for: gitHub.server)
        #expect(keychain.items == [gitHub.server: "renewed"])

        _ = try signIns.remove(gitHub, from: config)
        #expect(throws: SignInError.notSetUp(server: gitHub.server)) { try signIns.storeRenewed("again", for: gitHub.server) }
        #expect(keychain.items.isEmpty)

        // A file that can't be read doesn't lose the only working sign-in
        try "nonsense".write(toFile: path, atomically: true, encoding: .utf8)
        try signIns.storeRenewed("kept", for: gitHub.server)
        #expect(keychain.items == [gitHub.server: "kept"])
    }

    @Test func theEnvironmentTokenIsForOneServer() {
        let environment = ["LEDGERDEMAIN_TOKEN": "t", "LEDGERDEMAIN_SERVER": "https://Old.example/"]
        #expect(environmentToken(for: old.server, environment: environment) == "t")
        #expect(environmentToken(for: new.server, environment: environment) == nil)
        #expect(environmentToken(for: old.server, environment: ["LEDGERDEMAIN_TOKEN": "t"]) == nil)
        #expect(environmentToken(for: old.server, environment: ["LEDGERDEMAIN_SERVER": old.server]) == nil)
    }
}
