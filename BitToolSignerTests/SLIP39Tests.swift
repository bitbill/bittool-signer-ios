import Foundation
import CryptoKit
import Testing
@testable import BitToolSigner

/// SLIP-39 backups with a single share (Trezor), checked against the official
/// SLIP-0039 test vectors (passphrase "TREZOR"): decoding, the master secret that
/// is the wallet's BIP32 seed, and the import as the app performs it.
struct SLIP39Tests {
    /// Vectors 1 and 2 (128 and 256 bits) and their extendable counterparts.
    static let vectors: [(name: String, words: String, secret: String)] = [
        ("20 words", "duckling enlarge academic academic agency result length solution fridge kidney coal piece deal husband erode duke ajar critical decision keyboard",
         "bb54aac4b89dc868ba37d9cc21b2cece"),
        ("33 words", "theory painting academic academic armed sweater year military elder discuss acne wildlife boring employer fused large satoshi bundle carbon diagnose anatomy hamster leaves tracks paces beyond phantom capital marvel lips brave detect luck",
         "989baf9dcaad5b10ca33dfd8cc75e42477025dce88ae83e75a230086a0e00e92"),
        ("20 words, extendable", "testify swimming academic academic column loyalty smear include exotic bedroom exotic wrist lobe cover grief golden smart junior estimate learn",
         "1679b4516e0ee5954351d288a838f45e"),
        ("33 words, extendable", "impulse calcium academic academic alcohol sugar lyrics pajamas column facility finance tension extend space birthday rainbow swimming purple syndrome facility trial warn duration snapshot shadow hormone rhyme public spine counter easy hawk album",
         "8340611602fe91af634a5f4608377b5235fa2d757c51d720c0c7656249a3035f"),
    ]
    static let bip39 = "abandon abandon abandon abandon abandon abandon abandon abandon abandon abandon abandon about"
    private let password = "Strong-Password1"

    @Test func theWordlistIsTheOfficialOne() {
        #expect(SLIP39.words.count == 1024)
        let digest = SHA256.hash(data: Data(SLIP39.words.joined(separator: " ").utf8)).map { String(format: "%02x", $0) }.joined()
        #expect(digest == "b19efd8b03b0b388c8ffd0dbff50b468b3daeb454666bebbe20d5cc9006a3620")
    }

    @Test func theOfficialVectorsGiveTheirMasterSecret() throws {
        for vector in Self.vectors {
            #expect(RecoveryPhraseKind.of(vector.words) == .slip39, "\(vector.name)")
            #expect(try SLIP39.seedHex(mnemonic: vector.words, passphrase: "TREZOR") == vector.secret, "\(vector.name)")
            #expect(try WalletSeed.hex(mnemonic: vector.words, passphrase: "TREZOR") == vector.secret, "\(vector.name)")
        }
        // Typed loosely: capitals, doubled spaces, a line break.
        let loose = "  DUCKLING enlarge  academic\nacademic " + Self.vectors[0].words.split(separator: " ").dropFirst(4).joined(separator: " ")
        #expect(SLIP39.canonicalSingleShare(loose) == Self.vectors[0].words)
        #expect(try SLIP39.seedHex(mnemonic: loose, passphrase: "TREZOR") == Self.vectors[0].secret)
        // The passphrase selects the wallet: none gives another secret.
        #expect(try SLIP39.seedHex(mnemonic: Self.vectors[0].words, passphrase: "") != Self.vectors[0].secret)
    }

    @Test func aBIP39PhraseIsNeverTakenForSLIP39() throws {
        #expect(RecoveryPhraseKind.of(Self.bip39) == .bip39)
        #expect(SLIP39.canonicalSingleShare(Self.bip39) == nil)
        #expect(SLIP39.problem(Self.bip39) == .invalidWords(["abandon", "about"]))
        // And it still gives the published BIP39 seed.
        #expect(try WalletSeed.hex(mnemonic: Self.bip39, passphrase: "").hasPrefix("5eb00bbddcf069084889a8ab9155568165f5c453ccb85e70811aaed6f6da5fc1"))
    }

    @Test func eachProblemIsReported() {
        var words = Self.vectors[0].words.split(separator: " ").map(String.init)
        words[5] = "acid"
        #expect(SLIP39.problem(words.joined(separator: " ")) == .checksum, "one wrong word")
        #expect(SLIP39.problem(Self.vectors[0].words + " zebra") == .invalidWords(["zebra"]))
        #expect(SLIP39.problem(words.dropLast().joined(separator: " ")) == .wordCount(19))
        // One share of a 2-of-n backup, checksum and all: it cannot restore anything alone.
        let share = Self.share(of: Self.vectors[0].words, memberThreshold: 2)
        #expect(SLIP39.problem(share) == .multiShare)
        #expect(RecoveryPhraseKind.of(share) == .bip39, "not a single share, so not decoded as one")
        #expect(throws: SLIP39.SeedError.notASingleShare) { try SLIP39.seedHex(mnemonic: share, passphrase: "") }
    }

    @Test func aSLIP39PassphraseIsPrintableASCII() throws {
        #expect(SLIP39.isAcceptablePassphrase("TREZOR"))
        #expect(SLIP39.isAcceptablePassphrase("a b ~ !"))
        #expect(!SLIP39.isAcceptablePassphrase("café"))
        #expect(!SLIP39.isAcceptablePassphrase("tab\there"))
        #expect(throws: SLIP39.SeedError.passphraseNotASCII) {
            try SLIP39.seedHex(mnemonic: Self.vectors[0].words, passphrase: "密码")
        }
    }

    @MainActor
    @Test func aSLIP39BackupImportsAsAWallet() async throws {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString, isDirectory: true)
        defer { try? FileManager.default.removeItem(at: directory) }
        let keys = SLIP39TestKeys()
        let store = AppStore(vault: WalletVault(directory: directory.appendingPathComponent("Vaults"), deviceKeys: keys),
                             storageDirectory: directory)
        let words = Self.vectors[0].words

        // The import screen: BIP39 is the default tab, and a share typed there is named.
        let wrongTab = WalletSetupModel(intent: .restore, existingWallets: 0)
        #expect(wrongTab.importFormat == .bip39)
        wrongTab.phraseInput = words
        wrongTab.startImport(store: store)
        #expect(wrongTab.path.isEmpty)
        #expect(wrongTab.error?.contains("SLIP-39") == true)
        // And a BIP39 phrase typed under SLIP-39.
        let otherWay = WalletSetupModel(intent: .restore, existingWallets: 0)
        otherWay.importFormat = .slip39
        otherWay.phraseInput = Self.bip39
        otherWay.startImport(store: store)
        #expect(otherWay.path.isEmpty)
        #expect(otherWay.error?.contains("BIP39") == true)
        // Under SLIP-39 the share goes on to the password step, normalized.
        let model = WalletSetupModel(intent: .restore, existingWallets: 0)
        model.importFormat = .slip39
        model.phraseInput = words.uppercased()
        model.usePassphrase = true
        model.passphrase = "TREZOR"; model.passphraseConfirmation = "TREZOR"
        model.startImport(store: store)
        #expect(model.path == [.password])
        #expect(model.mnemonic == words)
        // A non-ASCII passphrase is refused before anything is derived.
        let accented = WalletSetupModel(intent: .restore, existingWallets: 0)
        accented.importFormat = .slip39
        accented.phraseInput = words
        accented.usePassphrase = true
        accented.passphrase = "café"; accented.passphraseConfirmation = "café"
        accented.startImport(store: store)
        #expect(accented.path.isEmpty)
        #expect(accented.error == SLIP39.SeedError.passphraseNotASCII.localizedDescription)

        // The wallet: its fingerprint is the vector's master key's.
        let wallet = try await store.createWallet(name: "Trezor", mnemonic: model.mnemonic, passphrase: "TREZOR", password: password)
        #expect(store.fingerprint(for: wallet.id) == "828ECAB2")
        #expect(store.walletIdentities[wallet.id] != nil, "the identity signature for the wallet-level pairing code")
        // The same share and passphrase are recognized as this wallet; another passphrase is another wallet.
        #expect(try await store.existingWallet(mnemonic: words, passphrase: "TREZOR") == wallet.id)
        #expect(try await store.existingWallet(mnemonic: words, passphrase: "") == nil)
        await #expect(throws: (any Error).self) {
            try await store.createWallet(name: "Again", mnemonic: words, passphrase: "TREZOR", password: password)
        }
        // The share resets a forgotten password, and the wallet still opens with the new one.
        try await store.resetPassword(walletID: wallet.id, mnemonic: words, passphrase: "TREZOR", newPassword: "Another-Password2")
        let secret = try await WalletVault(directory: directory.appendingPathComponent("Vaults"), deviceKeys: keys)
            .unlock(id: wallet.id, password: "Another-Password2")
        #expect(secret.mnemonic == words)
    }

    /// The ticks under Show Recovery Phrase: BIP39 or SLIP-39, and Passphrase,
    /// recorded with the public data when a wallet is saved, kept when its index
    /// is rebuilt, and filled in for an older wallet once its password is entered.
    @MainActor
    @Test func theBackupKindIsRecordedWithThePublicData() async throws {
        #expect(WalletBackupFacts(mnemonic: Self.vectors[0].words, passphrase: "TREZOR") == WalletBackupFacts(format: .slip39, hasPassphrase: true))
        #expect(WalletBackupFacts(mnemonic: Self.bip39, passphrase: "") == WalletBackupFacts(format: .bip39, hasPassphrase: false))
        for facts in [WalletBackupFacts(format: .slip39, hasPassphrase: true), WalletBackupFacts(format: .bip39, hasPassphrase: false)] {
            #expect(WalletBackupFacts(facts.raw) == facts)
        }
        #expect(WalletBackupFacts(["format": "electrum", "hasPassphrase": false]) == nil)
        #expect(WalletBackupFacts(["format": "bip39"]) == nil)

        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString, isDirectory: true)
        defer { try? FileManager.default.removeItem(at: directory) }
        let keys = SLIP39TestKeys()
        let vault = WalletVault(directory: directory.appendingPathComponent("Vaults"), deviceKeys: keys)
        let store = AppStore(vault: vault, storageDirectory: directory)

        // Saved by 1.3.0: recorded at once, and kept when the index is rebuilt.
        let trezor = try await store.createWallet(name: "Trezor", mnemonic: Self.vectors[0].words, passphrase: "TREZOR", password: password)
        #expect(store.walletBackups[trezor.id] == WalletBackupFacts(format: .slip39, hasPassphrase: true))
        let key = try #require(try await vault.publicDataKey(createIfMissing: false))
        let index = try #require(store.publicMetadata(for: trezor.id))
        try await store.publicRepository.save(index, walletID: trezor.id, key: key)
        await store.reload()
        #expect(store.walletBackups[trezor.id] == WalletBackupFacts(format: .slip39, hasPassphrase: true))

        // Saved before 1.3.0: a vault and a sidecar without the facts.
        let legacyID = UUID()
        let seed = try WalletSeed.hex(mnemonic: Self.bip39, passphrase: "")
        let legacyIndex = try WalletPublicMetadata(try await SigningEngine().run(operation: "derivePublicIndex", parameters: ["seed": seed]))
        try await store.publicRepository.save(legacyIndex, walletID: legacyID, displayName: "Old", key: key)
        _ = try await vault.create(name: "Old", mnemonic: Self.bip39, password: password, id: legacyID)
        await store.reload()
        #expect(store.walletBackups[legacyID] == nil, "not known until the password is entered")
        _ = try await store.reveal(walletID: legacyID, password: password)
        #expect(store.walletBackups[legacyID] == WalletBackupFacts(format: .bip39, hasPassphrase: false))
        await store.reload()
        #expect(store.walletBackups[legacyID] == WalletBackupFacts(format: .bip39, hasPassphrase: false), "and it was written")
    }

    /// A share of the same backup with another member threshold and a valid
    /// checksum: what one share of a multi-share backup looks like.
    static func share(of words: String, memberThreshold: Int) -> String {
        var indices = words.split(separator: " ").map { SLIP39.words.firstIndex(of: String($0))! }
        let params = (indices[2] << 10 | indices[3]) & ~0xF | (memberThreshold - 1)
        indices[2] = params >> 10; indices[3] = params & 0x3FF
        let data = Array(indices.dropLast(3))
        let customization = (indices[0] << 10 | indices[1]) >> 4 & 1 == 1 ? "shamir_extendable" : "shamir"
        let check = polymod(Array(customization.utf8).map(Int.init) + data + [0, 0, 0]) ^ 1
        return (data + [check >> 20 & 0x3FF, check >> 10 & 0x3FF, check & 0x3FF]).map { SLIP39.words[$0] }.joined(separator: " ")
    }

    private static func polymod(_ values: [Int]) -> Int {
        let generator = [0xE0E040, 0x1C1C080, 0x3838100, 0x7070200, 0xE0E0009, 0x1C0C2412, 0x38086C24, 0x3090FC48, 0x21B1F890, 0x3F3F120]
        var check = 1
        for value in values {
            let top = check >> 20
            check = (check & 0xFFFFF) << 10 ^ value
            for i in 0 ..< 10 where (top >> i) & 1 == 1 { check ^= generator[i] }
        }
        return check
    }
}

final class SLIP39TestKeys: DeviceKeyStore, @unchecked Sendable {
    private let lock = NSLock()
    private var keys: [UUID: Data] = [:]
    func create(id: UUID, key: Data) throws { lock.lock(); defer { lock.unlock() }; keys[id] = key }
    func read(id: UUID) throws -> Data {
        lock.lock(); defer { lock.unlock() }
        guard let key = keys[id] else { throw VaultError.deviceKeyUnavailable }
        return key
    }
    func delete(id: UUID) throws { lock.lock(); defer { lock.unlock() }; keys[id] = nil }
}
