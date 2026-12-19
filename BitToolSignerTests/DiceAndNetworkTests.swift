import Foundation
import Network
import Testing
@testable import BitToolSigner

@MainActor
struct DiceAndNetworkTests {
    // SeedSigner docs/dice_verification.md. The 50-roll example is a prefix.
    private let seedSignerRolls = "655152231316521321611331544441236164664431121534415633526456254462245546236542364246312613322234612"

    @Test func guideTapsTheRestingTopFaceOncePerThrow() {
        var counts: [Int] = []
        for tick in 0...180 {
            let frame = DiceDemoFrame(time: Double(tick) / 30)
            if counts.last != frame.count { counts.append(frame.count) }
            if frame.pointerOpacity > 0 {
                #expect(frame.roll == 1 && frame.lift == 0)
                #expect(GuideDie(frame: frame).topFace == frame.face)
            }
        }
        #expect(counts == [0, 1, 2])
        #expect(DiceDemoFrame(time: 2.3).face == 4)
        #expect(DiceDemoFrame(time: 5.3).face == 2)
    }

    @Test func seedSignerEntropyAndBoundaries() throws {
        for length in DiceRolls.Length.allCases {
            let input = DiceRolls(length: length)
            input.undo()
            for invalid in [-1, 0, 7, 10] { input.append(invalid) }
            #expect(input.count == 0)
            for digit in seedSignerRolls.prefix(length.target) {
                #expect(!input.isComplete)
                input.append(try #require(digit.wholeNumberValue))
            }
            let expected = length == .twelve ? "6cb09af855050dcde6fe2adc3181c250"
                : "51531761ec7a738946e0b9f46bb11320a695495430e345c14f01ad8b3b898a6d"
            #expect(!input.needsConfirmation && input.canGenerate)
            input.append(6)
            #expect(try input.entropyHex() == expected)
            #expect(input.review.replacingOccurrences(of: " ", with: "") == String(seedSignerRolls.prefix(length.target)))
            input.undo()
            #expect(!input.isComplete)
            #expect(throws: VaultError.self) { try input.entropyHex() }
            input.append(3)
            #expect(try input.entropyHex() != expected)
            input.clear()
            #expect(input.count == 0 && input.review.isEmpty)
            #expect(throws: VaultError.self) { try input.entropyHex() }
        }
    }

    @Test func patternedInputRequiresFreshConfirmationAfterEdits() throws {
        for length in DiceRolls.Length.allCases {
            let input = DiceRolls(length: length)
            for period in 1...6 {
                input.toggleConfirmation()
                #expect(!input.confirmedPhysicalRolls)
                for i in 0..<length.target { input.append(i % period + 1) }
                #expect(input.needsConfirmation && !input.canGenerate)
                #expect(throws: VaultError.self) { try input.entropyHex() }
                input.toggleConfirmation()
                let first = try input.entropyHex()
                input.undo()
                #expect(!input.confirmedPhysicalRolls && !input.canGenerate)
                input.append((length.target - 1) % period + 1)
                #expect(!input.canGenerate)
                input.toggleConfirmation()
                #expect(try input.entropyHex() == first)
                input.clear()
                #expect(!input.needsConfirmation && !input.confirmedPhysicalRolls)
            }
        }
    }

    @Test func longRunsAndDominantFacesWarnButShortRepeatsAreAllowed() {
        for length in DiceRolls.Length.allCases {
            let rolls = DiceRolls(length: length)
            for n in [9, 10] {
                for _ in 0..<n { rolls.append(6) }
                for i in n..<length.target { rolls.append(i % 5 + 1) }
                #expect(rolls.needsConfirmation == (n == 10))
                rolls.clear()
            }
            let half = (length.target + 1) / 2
            for n in [half - 1, half] {
                for i in 0..<length.target {
                    rolls.append(i.isMultiple(of: 2) && i / 2 < n ? 1 : 2 + i % 5)
                }
                #expect(rolls.needsConfirmation == (n == half))
                rolls.clear()
            }
        }
    }

    @Test func diceEntrySurvivesRepeatedSuspensionsUntilBackOrDiscard() throws {
        for length in DiceRolls.Length.allCases {
            let model = WalletSetupModel(intent: .create, existingWallets: 0)
            model.wordCount = length.rawValue
            model.beginDice()
            let rolls = try #require(model.rolls)
            for digit in seedSignerRolls.prefix(length.target) {
                rolls.append(try #require(digit.wholeNumberValue))
                model.suspend()
            }
            let entropy = try rolls.entropyHex()
            model.networkApproval = UUID()
            model.suspend()
            model.suspend() // Locking after the background grace period suspends again.
            #expect(model.path == [.dice] && model.rolls === rolls && model.hasDraftSecrets)
            #expect(model.networkApproval == nil)
            #expect(rolls.review.replacingOccurrences(of: " ", with: "") == String(seedSignerRolls.prefix(length.target)))
            #expect(rolls.canGenerate && rolls.count == length.target)
            #expect(try rolls.entropyHex() == entropy)

            model.path = []
            #expect(rolls.review.isEmpty && model.rolls == nil && !model.hasDraftSecrets)
            model.beginDice()
            let replacement = try #require(model.rolls)
            #expect(replacement.count == 0)
            replacement.append(2)
            model.clearSecrets()
            #expect(replacement.review.isEmpty && !model.hasDraftSecrets)
        }
    }

    @Test func diceBackupPreservesGeneratedPhraseAndChallengeButClearsInputsOnSuspend() async throws {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: directory) }
        let vault = WalletVault(directory: directory.appendingPathComponent("Vaults"), deviceKeys: SessionDeviceKeys())
        let store = AppStore(vault: vault, storageDirectory: directory)
        let model = WalletSetupModel(intent: .create, existingWallets: 0)
        for length in DiceRolls.Length.allCases {
            model.wordCount = length.rawValue
            model.beginDice()
            let rolls = try #require(model.rolls)
            rolls.append(5)
            model.startCreate(store: store, dice: rolls)
            #expect(!model.busy && model.mnemonic.isEmpty)
            model.suspend()
            #expect(rolls.count == 1 && rolls.review == "5")
            rolls.undo()
            // Predictable test-only sequences from docs/dice-test-vectors.json.
            for i in 0..<length.target { rolls.append(i % 6 + 1) }
            model.startCreate(store: store, dice: rolls)
            #expect(!model.busy && model.mnemonic.isEmpty)
            rolls.toggleConfirmation()
            model.suspend()
            #expect(rolls.isComplete && !rolls.canGenerate && !rolls.confirmedPhysicalRolls)
            rolls.toggleConfirmation()
            model.startCreate(store: store, dice: rolls)
            for _ in 0..<500 where model.busy { try await Task.sleep(for: .milliseconds(10)) }
            #expect(model.path == [.backup])
            #expect(!model.hasRevealedBackup && rolls.count == 0)
            let expected = length == .twelve ? "unveil nice picture region tragic fault cream strike tourist control recipe tourist"
                : "few educate sugar bless boring random strategy waste mutual cargo type hawk prefer denial scan abstract filter extend dignity balcony dust unusual correct bubble"
            #expect(model.mnemonic == expected)
            model.hasRevealedBackup = true
            model.confirmBackup()
            #expect(model.path == [.backup, .verify])
            let challenge = try #require(model.verification)
            model.place(chipID: challenge.chips[0].id)
            #expect(model.verification?.placements.count == 1)
            model.suspend()
            #expect(model.path == [.backup, .verify])
            #expect(model.mnemonic == expected && rolls.count == 0)
            #expect(model.verification?.positions == challenge.positions)
            #expect(model.verification?.chips == challenge.chips)
            #expect(model.verification?.placements.isEmpty == true)
            model.clearSecrets()
            #expect(model.mnemonic.isEmpty && model.verification == nil)
            #expect(store.wallets.isEmpty)
        }
    }

    @Test func checklistOnlyChecksDiceForRecordedDiceCreation() throws {
        #expect(!BackupKindChecklist(backup: nil).diceChecked)
        let legacy = try #require(WalletBackupFacts(["format": "bip39", "hasPassphrase": false]))
        #expect(!BackupKindChecklist(backup: legacy).diceChecked)
        #expect(legacy.raw["generation"] == nil)
        for method in [WalletBackupFacts.Generation.system, .dice] {
            let facts = WalletBackupFacts(format: .bip39, hasPassphrase: true, generation: method)
            #expect(BackupKindChecklist(backup: WalletBackupFacts(facts.raw)).diceChecked == (method == .dice))
        }
    }

    @Test func generationIsLocalAndOptional() throws {
        let legacy: [String: Any] = ["format": "bip39", "hasPassphrase": true]
        let old = try #require(WalletBackupFacts(legacy))
        #expect(old.generation == nil && old.raw["generation"] == nil)
        var newer = legacy
        newer["generation"] = "future"
        #expect(WalletBackupFacts(newer) == old)
        newer["format"] = "slip39"
        newer["generation"] = "dice"
        let share = try #require(WalletBackupFacts(newer))
        #expect(share.format == .slip39 && share.generation == nil)
        #expect(!BackupKindChecklist(backup: share).diceChecked)
        for method in [WalletBackupFacts.Generation.system, .dice] {
            let facts = WalletBackupFacts(format: .bip39, hasPassphrase: true, generation: method)
            #expect(WalletBackupFacts(facts.raw) == facts)
            #expect(Set(facts.raw.keys) == ["format", "hasPassphrase", "generation"])
        }
    }

    @Test func generationFollowsTheSavedPhraseAcrossReloadAndRepair() async throws {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: directory) }
        let vault = WalletVault(directory: directory.appendingPathComponent("Vaults"), deviceKeys: SessionDeviceKeys())
        let store = AppStore(vault: vault, storageDirectory: directory)
        let password = "Strong-Password1"
        func waitForSetup(_ model: WalletSetupModel) async throws {
            for _ in 0..<1500 where model.busy { try await Task.sleep(for: .milliseconds(10)) }
            try #require(!model.busy && model.error == nil)
        }
        var dicePhrase: String?
        for method in [WalletBackupFacts.Generation.dice, .system] {
            let model = WalletSetupModel(intent: .create, existingWallets: store.wallets.count)
            model.wordCount = 12
            model.beginDice()
            let rolls = try #require(model.rolls)
            for face in seedSignerRolls.prefix(50) { rolls.append(try #require(face.wholeNumberValue)) }
            model.startCreate(store: store, dice: rolls)
            try await waitForSetup(model)
            if method == .system {
                // Back from the dice preview, then generate a fresh system phrase.
                model.path = []
                model.startCreate(store: store)
                try await waitForSetup(model)
            }
            model.password = password
            model.confirmation = password
            model.createWallet(store: store)
            try await waitForSetup(model)
            let id = try #require(model.created?.id)
            #expect(store.walletBackups[id]?.generation == method)
            let secret = try await store.reveal(walletID: id, password: password)
            try await store.renameWallet(walletID: id, name: method.rawValue)
            try await store.completeSetup(walletID: id, password: password)
            await store.reload()
            #expect(store.walletBackups[id]?.generation == method)
            #expect(BackupKindChecklist(backup: store.walletBackups[id]).diceChecked == (method == .dice))
            if method == .dice {
                dicePhrase = secret.mnemonic
                try await store.deleteWallet(walletID: id, password: password)
            }
        }
        // Even identical words imported into a new wallet have no local creation record.
        let imported = WalletSetupModel(intent: .restore, existingWallets: store.wallets.count)
        imported.phraseInput = try #require(dicePhrase)
        imported.startImport(store: store)
        imported.password = password
        imported.confirmation = password
        imported.createWallet(store: store)
        try await waitForSetup(imported)
        let id = try #require(imported.created?.id)
        let facts = try #require(store.walletBackups[id])
        #expect(facts.generation == nil)
        #expect(!BackupKindChecklist(backup: facts).diceChecked)
    }

    @Test func networkConfirmationIsScopedToOneObservation() {
        #expect(NetworkSafety.Status(.satisfied) == .connected)
        #expect(NetworkSafety.Status(.requiresConnection) == .unknown)
        #expect(NetworkSafety.Status(.unsatisfied) == .unavailable)
        let first = NetworkSafety.Snapshot(status: .connected)
        #expect(first.requiresConfirmation(previous: nil))
        #expect(!first.requiresConfirmation(previous: first.id))
        #expect(NetworkSafety.Snapshot(status: .connected).requiresConfirmation(previous: first.id))
        #expect(NetworkSafety.Snapshot(status: .unknown).requiresConfirmation(previous: nil))
        #expect(!NetworkSafety.Snapshot(status: .unavailable).requiresConfirmation(previous: nil))
    }

    // Exercise the OS callback itself without making a request or depending
    // on the simulator being connected. A new observation replaces the ID.
    @Test func systemPathMonitorCanStopAndRestart() async throws {
        let safety = NetworkSafety()
        defer { safety.stop() }
        for _ in 0..<2 {
            let initial = safety.snapshot.id
            #expect(safety.snapshot.status == .unknown)
            safety.start()
            for _ in 0..<200 {
                if safety.snapshot.id != initial { break }
                try await Task.sleep(for: .milliseconds(25))
            }
            #expect(safety.snapshot.id != initial)
            safety.stop()
            let stopped = safety.snapshot.id
            try await Task.sleep(for: .milliseconds(50))
            #expect(safety.snapshot.status == .unknown && safety.snapshot.id == stopped)
        }
    }
}
