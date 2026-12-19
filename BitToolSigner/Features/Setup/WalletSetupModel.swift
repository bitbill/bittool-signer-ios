import SwiftUI
import Combine

/// In-memory draft for one create/import flow. Secrets live only here, only
/// until the flow closes. Backgrounding clears passwords and backup answers;
/// dice entry and generated phrases survive only in this in-memory session.
@MainActor
final class WalletSetupModel: ObservableObject {
    enum Step: Hashable { case dice, backup, verify, password, done }

    let intent: SetupIntent
    @Published var path: [Step] = [] {
        didSet {
            // A sheet, screen lock or background transition can hide the view
            // without ending entry. Only discard the buffer on a real exit.
            if oldValue.contains(.dice), !path.contains(.dice) {
                rolls?.clear()
                rolls = nil
            }
        }
    }
    @Published var name: String
    @Published var wordCount = 24
    private(set) var rolls: DiceRolls?
    private var generation: WalletBackupFacts.Generation?
    var networkApproval: UUID?
    @Published var usePassphrase = false
    @Published var passphrase = ""
    @Published var passphraseConfirmation = ""
    @Published var phraseInput = ""
    /// What an imported backup is: a BIP39 phrase (the default) or a SLIP-39
    /// backup with a single share, as a Trezor makes. Chosen on the import screen.
    @Published var importFormat: RecoveryPhraseKind = .bip39
    @Published private(set) var mnemonic = ""
    /// Language of an imported phrase; generated phrases are English.
    @Published private(set) var importedLanguage: BIP39Language?
    /// Readings to choose from when typed words fit more than one language.
    @Published var languageChoices: [BIP39Mnemonic.Canonical] = []
    /// A phrase read from a QR code, taken with its exact spelling while unedited.
    private var scannedPhrase: String?
    @Published var hasRevealedBackup = false
    @Published var verification: BackupVerification?
    @Published var password = ""
    @Published var confirmation = ""
    @Published private(set) var busy = false
    @Published var error: String?
    @Published private(set) var created: VaultMetadata?
    /// The existing wallet this phrase and passphrase already belong to. The
    /// password step then offers to reset that wallet's password instead of
    /// refusing a duplicate: holding the phrase is what a reset is proof of.
    @Published private(set) var duplicateOf: UUID?
    @Published private(set) var didResetPassword = false
    private var operation = UUID()

    init(intent: SetupIntent, existingWallets: Int) {
        self.intent = intent
        name = existingWallets == 0 ? String(localized: "My Wallet", bundle: AppText.bundle)
                                    : String(localized: "Wallet \(existingWallets + 1)", bundle: AppText.bundle)
    }

    var words: [String] { mnemonic.split(separator: " ").map(String.init) }
    var hasDraftSecrets: Bool {
        created == nil && ((rolls?.count ?? 0) > 0 || !mnemonic.isEmpty || !phraseInput.isEmpty || !passphrase.isEmpty || !password.isEmpty)
    }
    var trimmedName: String { name.trimmingCharacters(in: .whitespacesAndNewlines) }
    var passwordValid: Bool { PasswordPolicy.evaluate(password).isValid && password == confirmation }
    var passphraseValid: Bool { !usePassphrase || (!passphrase.isEmpty && passphrase == passphraseConfirmation) }

    // MARK: Steps

    func beginDice() {
        guard !busy, !path.contains(.dice), validateOptions(), let length = DiceRolls.Length(rawValue: wordCount) else { return }
        rolls = DiceRolls(length: length)
        path = [.dice]
    }

    func startCreate(store: AppStore, dice: DiceRolls? = nil) {
        guard validateOptions() else { return }
        if let dice {
            guard dice === rolls, dice.canGenerate, dice.length.rawValue == wordCount else { return }
        }
        perform(store: store) { [self] token in
            if dice != nil || generation != .system || mnemonic.isEmpty || words.count != wordCount {
                let source = dice.map(AppStore.MnemonicSource.dice) ?? .system(wordCount: wordCount)
                let generated = try await store.generateMnemonic(from: source)
                guard operation == token else { return }
                if let dice {
                    guard dice.canGenerate, path == [.dice] else { return }
                }
                generation = dice == nil ? .system : .dice
                mnemonic = generated
                hasRevealedBackup = false; verification = nil; duplicateOf = nil
            }
            path = [.backup]
        }
    }

    func startImport(store: AppStore) {
        guard validateOptions() else { return }
        generation = nil
        if importFormat == .slip39 { startSLIP39Import(); return }
        // A SLIP-39 share typed under BIP39 would only be "unknown words": say what it is.
        if SLIP39.isSingleShare(phraseInput) {
            error = String(localized: "These words are a SLIP-39 backup. Choose SLIP-39 above to import it.", bundle: AppText.bundle)
            return
        }
        // Any of the ten BIP39 languages. Words typed without accents, or Chinese
        // typed without spaces, become the canonical words the seed is derived
        // from. When that fits more than one language, the person chooses.
        // A scanned QR code carries the exact words, so an exact-spelling
        // reading wins without asking (for example an Italian phrase whose
        // unaccented words would also read as Spanish).
        if let scannedPhrase, scannedPhrase == phraseInput,
           let canonical = try? BIP39Mnemonic.validatedCanonical(scannedPhrase) {
            acceptImport(canonical)
            return
        }
        do {
            let readings = try BIP39Mnemonic.interpretations(phraseInput)
            if readings.count == 1 { acceptImport(readings[0]) } else { languageChoices = readings }
        } catch {
            self.error = error.localizedDescription
        }
    }

    /// A SLIP-39 backup with a single share: 20 or 33 words from the SLIP-39
    /// list and a valid checksum. Backups that need several shares are refused.
    private func startSLIP39Import() {
        guard let problem = SLIP39.problem(phraseInput) else {
            languageChoices = []
            mnemonic = SLIP39.normalizedWords(phraseInput).joined(separator: " ")
            importedLanguage = nil
            error = nil
            duplicateOf = nil
            path = [.password]
            return
        }
        if (try? BIP39Mnemonic.interpretations(phraseInput))?.isEmpty == false {
            error = String(localized: "These words are a BIP39 recovery phrase. Choose BIP39 above to import it.", bundle: AppText.bundle)
            return
        }
        switch problem {
        case .invalidWords(let words):
            let list = words.prefix(3).map { "“\($0)”" }.joined(separator: ", ")
            error = String(localized: "Not in the SLIP-39 wordlist: \(list)", bundle: AppText.bundle)
        case .wordCount(let count):
            error = String(localized: "A SLIP-39 backup with a single share has 20 or 33 words. These are \(count).", bundle: AppText.bundle)
        case .checksum:
            error = String(localized: "These words are not a valid SLIP-39 share. Check each word and their order.", bundle: AppText.bundle)
        case .multiShare:
            error = String(localized: "This is one share of a backup that needs several. Backups with more than one share can’t be imported yet.", bundle: AppText.bundle)
        }
    }

    func acceptImport(_ reading: BIP39Mnemonic.Canonical) {
        generation = nil
        languageChoices = []
        mnemonic = reading.phrase
        importedLanguage = reading.language
        error = nil
        // A different phrase is a different question: the password step asks again.
        duplicateOf = nil
        path = [.password]
    }

    /// Fills the import form from a scanned QR code (words or SeedQR).
    func applyScanned(phrase: String) {
        scannedPhrase = phrase
        phraseInput = phrase
        error = nil
    }

    /// "I've written down the words in order": starts the fill-in check.
    func confirmBackup() {
        guard hasRevealedBackup, !words.isEmpty else { return }
        do {
            verification = try BackupVerification(words: words)
            error = nil
            path.append(.verify)
        } catch {
            self.error = error.localizedDescription
        }
    }

    func place(chipID: Int) {
        _ = verification?.place(chipID: chipID)
        error = nil
    }

    func clear(position: Int) {
        verification?.clear(position: position)
        error = nil
    }

    func select(position: Int) {
        verification?.select(position: position)
    }

    func finishVerification() {
        guard verification?.isCorrect == true else {
            error = String(localized: "Some words don't match. Check your written backup and try again.", bundle: AppText.bundle)
            verification?.resetPlacements()
            return
        }
        error = nil
        path.append(.password)
    }

    func reviewPhraseAgain() {
        verification = nil; error = nil; duplicateOf = nil
        path = [.backup]
    }

    /// Asks, once the phrase is settled, whether some wallet on this device
    /// already has it. Nothing is written and no password is involved.
    func checkForExistingWallet(store: AppStore) {
        guard !mnemonic.isEmpty, created == nil, duplicateOf == nil, !busy else { return }
        let mnemonic = mnemonic, passphrase = usePassphrase ? passphrase : ""
        let token = operation, epoch = store.securityEpoch
        Task { @MainActor in
            // A failure here only means the question stays unanswered: the
            // create path refuses a duplicate on its own.
            guard let existing = try? await store.existingWallet(mnemonic: mnemonic, passphrase: passphrase),
                  operation == token, epoch == store.securityEpoch, created == nil else { return }
            duplicateOf = existing
        }
    }

    func resetPassword(store: AppStore) {
        guard let walletID = duplicateOf, passwordValid, !mnemonic.isEmpty else { return }
        let mnemonic = mnemonic, password = password
        let passphrase = usePassphrase ? passphrase : ""
        perform(store: store) { [self] _ in
            try await store.resetPassword(walletID: walletID, mnemonic: mnemonic, passphrase: passphrase, newPassword: password)
            created = store.wallet(walletID)
            didResetPassword = true
            clearSecrets()
            path.append(.done)
        }
    }

    func createWallet(store: AppStore) {
        guard passwordValid, !mnemonic.isEmpty else { return }
        let name = trimmedName, mnemonic = mnemonic, password = password
        let source = intent == .create ? generation : nil
        let passphrase = usePassphrase ? passphrase : ""
        perform(store: store) { [self] _ in
            // A committed wallet is the success boundary, even if the app was
            // backgrounded while saving: never invite a duplicate import.
            let wallet = try await store.createWallet(name: name, mnemonic: mnemonic, passphrase: passphrase, password: password,
                                                      generation: source)
            created = wallet
            clearSecrets()
            path.append(.done)
        }
    }

    // MARK: Lifecycle

    func suspend() {
        operation = UUID(); busy = false
        networkApproval = nil
        rolls?.revokeConfirmation()
        password = ""; confirmation = ""; error = nil
        verification?.resetPlacements()
    }

    func clearSecrets() {
        operation = UUID(); busy = false
        networkApproval = nil
        rolls?.clear()
        generation = nil
        mnemonic = ""; importedLanguage = nil; languageChoices = []; scannedPhrase = nil; phraseInput = ""; passphrase = ""; passphraseConfirmation = ""
        password = ""; confirmation = ""; verification = nil
        hasRevealedBackup = false
        duplicateOf = nil
    }

    private func validateOptions() -> Bool {
        guard !trimmedName.isEmpty else { error = String(localized: "Enter a wallet name.", bundle: AppText.bundle); return false }
        guard trimmedName.count <= 40 else { error = String(localized: "Use a wallet name of 40 characters or fewer.", bundle: AppText.bundle); return false }
        let slip39 = intent == .restore && importFormat == .slip39
        guard passphraseValid else {
            error = slip39 ? String(localized: "The passphrases must match and cannot be empty.", bundle: AppText.bundle)
                           : String(localized: "The BIP39 passphrases must match and cannot be empty.", bundle: AppText.bundle)
            return false
        }
        if slip39, usePassphrase, !SLIP39.isAcceptablePassphrase(passphrase) {
            error = SLIP39.SeedError.passphraseNotASCII.localizedDescription
            return false
        }
        error = nil
        return true
    }

    private func perform(store: AppStore, _ work: @escaping @MainActor (UUID) async throws -> Void) {
        guard !busy else { return }
        let id = UUID(), epoch = store.securityEpoch
        operation = id; busy = true; error = nil
        Task { @MainActor in
            do {
                guard epoch == store.securityEpoch else { throw CancellationError() }
                try await work(id)
            } catch {
                if operation == id, epoch == store.securityEpoch, !(error is CancellationError) {
                    self.error = error.localizedDescription
                }
            }
            if operation == id { busy = false }
        }
    }
}
