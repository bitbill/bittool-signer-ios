import Combine
import CryptoKit
import Foundation

/// The digits themselves are equivalent to the recovery phrase. Only this
/// buffer holds them between taps. Never put them in a text field or storage.
@MainActor
final class DiceRolls: ObservableObject {
    enum Length: Int, CaseIterable {
        case twelve = 12, twentyFour = 24

        var target: Int { self == .twelve ? 50 : 99 }
        var entropyBytes: Int { self == .twelve ? 16 : 32 }
    }

    let length: Length
    @Published private(set) var count = 0
    @Published private(set) var confirmedPhysicalRolls = false
    private var bytes: Data

    init(length: Length) {
        self.length = length
        bytes = Data(count: length.target)
    }

    var isComplete: Bool { count == length.target }

    /// A few obvious input mistakes, never a test or a score for randomness.
    /// Check the finished sequence only. Normal repeats must be recorded as rolled.
    var needsConfirmation: Bool {
        guard isComplete else { return false }
        var frequencies = [Int](repeating: 0, count: 6)
        var run = 0
        var last: UInt8 = 0
        for digit in bytes {
            let index = Int(digit - UInt8(ascii: "1"))
            frequencies[index] += 1
            run = digit == last ? run + 1 : 1
            if run >= 10 || frequencies[index] * 2 >= count { return true }
            last = digit
        }
        // Include a partial last cycle, e.g. 123456 repeated to 50 rolls.
        return (1...6).contains { period in
            bytes.dropFirst(period).elementsEqual(bytes.dropLast(period))
        }
    }

    var canGenerate: Bool { isComplete && (!needsConfirmation || confirmedPhysicalRolls) }

    func toggleConfirmation() {
        guard needsConfirmation else { return }
        confirmedPhysicalRolls.toggle()
    }

    func append(_ face: Int) {
        guard (1...6).contains(face), !isComplete else { return }
        bytes[count] = UInt8(48 + face)
        count += 1
    }

    func undo() {
        guard count > 0 else { return }
        revokeConfirmation()
        count -= 1
        bytes[count] = 0
    }

    func revokeConfirmation() {
        confirmedPhysicalRolls = false
    }

    func clear() {
        revokeConfirmation()
        count = 0
        bytes.resetBytes(in: bytes.indices)
    }

    /// Only requested during explicit visual review. Grouping is display-only.
    var review: String {
        stride(from: 0, to: count, by: 5).map { start in
            String(decoding: bytes[start..<min(start + 5, count)], as: UTF8.self)
        }.joined(separator: " ")
    }

    /// SeedSigner: SHA-256 over ASCII '1'...'6' in entry order, no delimiters.
    /// BIP39 checksum and word lookup are shared with system-generated wallets.
    func entropyHex() throws -> String {
        guard canGenerate else { throw VaultError.invalidSecret }
        return SHA256.hash(data: bytes).prefix(length.entropyBytes)
            .map { String(format: "%02x", $0) }.joined()
    }
}
