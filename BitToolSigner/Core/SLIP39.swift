import Foundation
import CommonCrypto
import Darwin

/// SLIP-39, Trezor's Shamir backup format, for one case: a backup that has a
/// **single share** (Trezor's "single-share backup", 20 or 33 words). Written
/// from Trezor's reference implementation, python-shamir-mnemonic (`share.py`,
/// `rs1024.py`, `cipher.py`), and checked against its published vectors.
///
/// - A share is: identifier (15 bits), extendable flag (1), iteration exponent
///   (4) in the first two words; group index, group threshold, group count,
///   member index and member threshold (4 bits each) in the next two; the share
///   value — the encrypted master secret, left-padded to a multiple of 10 bits;
///   and a 3-word RS1024 checksum. A 128-bit secret takes 20 words, 256 bits 33.
/// - One share restores the secret only when both thresholds are 1. The share
///   value is then the encrypted master secret itself, with no interpolation.
///   Backups that need several shares are refused: `multiShare`.
/// - Decryption is a four-round Feistel network whose round function is
///   PBKDF2-HMAC-SHA256 with the round number and the passphrase as password,
///   (10000 << e) / 4 iterations, and a salt of "shamir" + identifier — empty
///   for an extendable backup, Trezor's default since 2024.
/// - The 16- or 32-byte master secret **is** the BIP32 seed. It is not stretched
///   the BIP39 way, and every address is derived exactly as a Trezor derives it.
enum SLIP39 {
    /// Words in a share: 20 for a 128-bit master secret, 33 for 256 bits.
    static let validWordCounts: Set<Int> = [20, 33]

    static let words: [String] = wordlistText.split(separator: " ").map(String.init)
    private static let wordIndex: [String: Int] = Dictionary(uniqueKeysWithValues: words.enumerated().map { ($1, $0) })

    struct Share: Equatable {
        let identifier: Int
        let extendable: Bool
        let iterationExponent: Int
        let groupIndex: Int
        let groupThreshold: Int
        let groupCount: Int
        let memberIndex: Int
        let memberThreshold: Int
        /// The share value: the encrypted master secret when this is a single share.
        let value: [UInt8]

        /// This one share restores the secret on its own.
        var isSingleShare: Bool { groupThreshold == 1 && memberThreshold == 1 }
    }

    enum Problem: Error, Equatable {
        /// Words not in the SLIP-39 wordlist, in input order, without repeats.
        case invalidWords([String])
        case wordCount(Int)
        /// The checksum, the padding or the group parameters are wrong.
        case checksum
        /// One share of a backup that needs several.
        case multiShare
    }

    // MARK: Words

    /// Lowercased words, split on any whitespace (full-width spaces and line breaks included).
    static func normalizedWords(_ text: String) -> [String] {
        text.lowercased().replacingOccurrences(of: "\u{3000}", with: " ")
            .split(whereSeparator: { $0.isWhitespace || $0 == "\u{FEFF}" }).map(String.init)
    }

    static func isWord(_ word: String) -> Bool { wordIndex[word] != nil }

    /// Completions for a typed prefix. Every word's first four letters are unique.
    static func suggestions(prefix: String, limit: Int) -> [String] {
        let prefix = prefix.lowercased()
        guard !prefix.isEmpty else { return [] }
        return Array(words.lazy.filter { $0.hasPrefix(prefix) }.prefix(limit))
    }

    /// The share's normalized words when they form one share that restores the
    /// secret on its own; nil otherwise. No BIP39 phrase is ever one: BIP39 has
    /// 12 to 24 words from other lists.
    static func canonicalSingleShare(_ text: String) -> String? {
        let words = normalizedWords(text)
        guard case .success(let share) = decode(words: words), share.isSingleShare else { return nil }
        return words.joined(separator: " ")
    }

    static func isSingleShare(_ text: String) -> Bool { canonicalSingleShare(text) != nil }

    /// What is wrong with the words, if anything, for the import screen.
    static func problem(_ text: String) -> Problem? {
        switch decode(words: normalizedWords(text)) {
        case .success(let share): return share.isSingleShare ? nil : .multiShare
        case .failure(let problem): return problem
        }
    }

    /// Decodes one share without decrypting it, checking in the reference
    /// implementation's order: wordlist, length, padding length, checksum, group
    /// parameters, and that the padding bits are zero.
    static func decode(words input: [String]) -> Result<Share, Problem> {
        var invalid: [String] = []
        var indices: [Int] = []
        for word in input {
            if let index = wordIndex[word] { indices.append(index) } else if !invalid.contains(word) { invalid.append(word) }
        }
        guard invalid.isEmpty else { return .failure(.invalidWords(invalid)) }
        guard validWordCounts.contains(indices.count) else { return .failure(.wordCount(indices.count)) }
        let n = indices.count
        // The share value occupies 10 * (n - 7) bits; what exceeds a multiple of 16 is padding (2 or 4 bits).
        let paddingBits = (10 * (n - 7)) % 16
        guard paddingBits <= 8 else { return .failure(.checksum) }

        let first = indices[0] << 10 | indices[1]
        let identifier = first >> 5
        let extendable = (first >> 4) & 1 == 1
        let exponent = first & 0xF
        guard rs1024Verify(indices, customization: extendable ? "shamir_extendable" : "shamir") else { return .failure(.checksum) }

        let params = indices[2] << 10 | indices[3]
        let groupIndex = (params >> 16) & 0xF
        let groupThreshold = ((params >> 12) & 0xF) + 1
        let groupCount = ((params >> 8) & 0xF) + 1
        let memberIndex = (params >> 4) & 0xF
        let memberThreshold = (params & 0xF) + 1
        guard groupCount >= groupThreshold else { return .failure(.checksum) }

        var bits: [UInt8] = []
        for index in indices[4 ..< n - 3] {
            for shift in stride(from: 9, through: 0, by: -1) { bits.append(UInt8((index >> shift) & 1)) }
        }
        guard !bits.prefix(paddingBits).contains(1) else { return .failure(.checksum) }
        let payload = bits.dropFirst(paddingBits)
        guard payload.count % 8 == 0 else { return .failure(.checksum) }
        var value: [UInt8] = []
        var byte: UInt8 = 0
        for (offset, bit) in payload.enumerated() {
            byte = byte << 1 | bit
            if offset % 8 == 7 { value.append(byte); byte = 0 }
        }
        return .success(Share(identifier: identifier, extendable: extendable, iterationExponent: exponent,
                              groupIndex: groupIndex, groupThreshold: groupThreshold, groupCount: groupCount,
                              memberIndex: memberIndex, memberThreshold: memberThreshold, value: value))
    }

    // MARK: Master secret

    /// SLIP-39 recommends a passphrase of printable ASCII only, and it is used as
    /// UTF-8 bytes with no normalization. Keeping to ASCII means every
    /// implementation (Trezor, its reference code, other wallets) reads the same
    /// bytes, so the same backup always opens the same wallet.
    static func isAcceptablePassphrase(_ passphrase: String) -> Bool {
        passphrase.utf8.count <= 1024 && passphrase.unicodeScalars.allSatisfy { (0x20...0x7E).contains($0.value) }
    }

    enum SeedError: LocalizedError, Equatable {
        case notASingleShare
        case passphraseNotASCII

        var errorDescription: String? {
            switch self {
            case .notASingleShare:
                String(localized: "These words are not a SLIP-39 backup with a single share.", bundle: AppText.bundle)
            case .passphraseNotASCII:
                String(localized: "A SLIP-39 passphrase can use only English letters, digits, spaces and common symbols.", bundle: AppText.bundle)
            }
        }
    }

    /// The BIP32 seed of a single-share backup, as lowercase hex: the decrypted
    /// master secret, 16 or 32 bytes. The passphrase may be empty.
    static func seedHex(mnemonic: String, passphrase: String) throws -> String {
        guard case .success(let share) = decode(words: normalizedWords(mnemonic)), share.isSingleShare else {
            throw SeedError.notASingleShare
        }
        guard isAcceptablePassphrase(passphrase) else { throw SeedError.passphraseNotASCII }
        var secret = decrypt(share.value, passphrase: Array(passphrase.utf8), iterationExponent: share.iterationExponent,
                             identifier: share.identifier, extendable: share.extendable)
        defer { wipe(&secret) }
        return secret.map { String(format: "%02x", $0) }.joined()
    }

    /// The reference implementation's `cipher.decrypt`: four Feistel rounds, run backwards.
    static func decrypt(_ encrypted: [UInt8], passphrase: [UInt8], iterationExponent: Int, identifier: Int, extendable: Bool) -> [UInt8] {
        let half = encrypted.count / 2
        var left = Array(encrypted[0 ..< half])
        var right = Array(encrypted[half...])
        let salt: [UInt8] = extendable ? [] : Array("shamir".utf8) + [UInt8((identifier >> 8) & 0xFF), UInt8(identifier & 0xFF)]
        let iterations = UInt32((10000 << iterationExponent) / 4)
        for round in stride(from: 3, through: 0, by: -1) {
            var password = [UInt8(round)] + passphrase
            var f = pbkdf2SHA256(password: password, salt: salt + right, iterations: iterations, length: right.count)
            let next = zip(left, f).map { $0 ^ $1 }
            wipe(&password); wipe(&f); wipe(&left)
            left = right
            right = next
        }
        defer { wipe(&left); wipe(&right) }
        return right + left
    }

    private static func pbkdf2SHA256(password: [UInt8], salt: [UInt8], iterations: UInt32, length: Int) -> [UInt8] {
        var out = [UInt8](repeating: 0, count: length)
        // The password starts with the round number, which may be 0: it is passed
        // by length, never as a C string. The salt is empty for an extendable backup.
        let saltBuffer = salt.isEmpty ? [UInt8(0)] : salt
        let status = password.withUnsafeBytes { passwordBuffer in
            saltBuffer.withUnsafeBufferPointer { saltPointer in
                out.withUnsafeMutableBufferPointer { output in
                    CCKeyDerivationPBKDF(CCPBKDFAlgorithm(kCCPBKDF2),
                                         passwordBuffer.baseAddress?.assumingMemoryBound(to: Int8.self), passwordBuffer.count,
                                         saltPointer.baseAddress, salt.count,
                                         CCPseudoRandomAlgorithm(kCCPRFHmacAlgSHA256), iterations,
                                         output.baseAddress, length)
                }
            }
        }
        precondition(status == kCCSuccess, "PBKDF2 failed")
        return out
    }

    private static func wipe(_ bytes: inout [UInt8]) {
        bytes.withUnsafeMutableBytes { if let base = $0.baseAddress { _ = memset_s(base, $0.count, 0, $0.count) } }
    }

    // MARK: RS1024

    private static let generator: [Int] = [0xE0E040, 0x1C1C080, 0x3838100, 0x7070200, 0xE0E0009,
                                           0x1C0C2412, 0x38086C24, 0x3090FC48, 0x21B1F890, 0x3F3F120]

    private static func polymod(_ values: [Int]) -> Int {
        var check = 1
        for value in values {
            let top = check >> 20
            check = (check & 0xFFFFF) << 10 ^ value
            for i in 0 ..< 10 where (top >> i) & 1 == 1 { check ^= generator[i] }
        }
        return check
    }

    static func rs1024Verify(_ data: [Int], customization: String) -> Bool {
        polymod(Array(customization.utf8).map(Int.init) + data) == 1
    }
}

/// Which kind of backup a recovery phrase is, told from the words themselves: a
/// SLIP-39 share is 20 or 33 words from its own list with a valid checksum; a
/// BIP39 phrase is 12 to 24 words. No phrase can be both, so the vault stores
/// the words as written and needs no separate record of the kind.
enum RecoveryPhraseKind: Hashable {
    case bip39, slip39

    static func of(_ phrase: String) -> RecoveryPhraseKind { SLIP39.isSingleShare(phrase) ? .slip39 : .bip39 }
}

/// The BIP32 seed a wallet's recovery phrase stands for, as the engine takes it.
enum WalletSeed {
    /// A SLIP-39 share gives its master secret (16 or 32 bytes); a BIP39 phrase
    /// its PBKDF2-stretched 64-byte seed.
    static func hex(mnemonic: String, passphrase: String) throws -> String {
        switch RecoveryPhraseKind.of(mnemonic) {
        case .slip39: try SLIP39.seedHex(mnemonic: mnemonic, passphrase: passphrase)
        case .bip39: try BIP39Seed.hex(mnemonic: mnemonic, passphrase: passphrase)
        }
    }
}
