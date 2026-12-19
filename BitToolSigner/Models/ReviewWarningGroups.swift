import Foundation

/// Presentation only. The engine's warnings, risk level and acknowledgement
/// requirement remain intact, including for requests replayed from Activity.
struct ReviewWarningGroups {
    private(set) var critical: [String] = []
    private(set) var warnings: [String] = []
    private(set) var notes: [String] = []

    init(_ review: TransactionReview) {
        for text in review.warnings {
            // The engine preserves these markers even in numbered calls and orders.
            // Classify before translation. An unfamiliar message stays visible.
            let upper = text.uppercased()
            if upper.hasPrefix("HIGH RISK") || upper.hasPrefix("HIGH FEE") ||
                upper.hasPrefix("UNLIMITED") || text == "No minimum output is set." {
                critical.append(text)
            } else if Self.backgroundNotes.contains(text) || Self.repeatsContractNotice(text, review.contract) {
                notes.append(text)
            } else {
                warnings.append(text)
            }
        }
    }

    // Keep the extra fee visible in the summary even with the explanation closed.
    static let additionalL1Fees = "Additional L1 data or rollup fees are not bound by gasLimit × gas price and cannot be calculated fully offline."

    // Match whole, fixed engine messages only. Never infer low impact from a
    // substring like "offline", an amount, a translated string or a risk level.
    private static let backgroundNotes: Set<String> = [
        // Common contract and swap context
        "Contract identity, current permissions and on-chain state are not verified offline.",
        "Amounts are transaction parameters. Actual settlement cannot be verified offline.",
        // TRON. Keep actual signer differences, active permissions and attached TRX visible.
        "TRON chain identity and current account permissions cannot be verified from transaction bytes offline. Verify the intended network in the hot wallet.",
        "The fee limit caps only the energy this transaction may burn. Bandwidth and any operation fee are charged on top of it, from account resources and chain parameters that cannot be read offline, so the total fee is not known here.",
        "This transaction sets no fee limit. Bandwidth and any operation fee are still charged, from account resources and chain parameters that cannot be read offline, so the total fee is not known here.",
        "Owner permission ID 0 may use weighted multisig members. Current membership, weights and threshold are unverified offline.",
        "Available staked resources, pending unfreezes and delegation state cannot be verified offline.",
        // EVM. Missing domain restrictions, unknown chains and delegation stay visible.
        additionalL1Fees,
        "The verifying contract, domain name and current chain state are not verified offline.",
        "Safe owners and threshold are not independently verified offline.",
        "This is one Safe owner signature. Current owner membership, threshold and nonce remain unverified offline.",
        // Solana. Keep missing recipients, unchecked mints and program effects visible.
        "Blockhash freshness, network identity, account state and base network fee cannot be verified offline.",
        "Token-account owners, mint metadata and decimals are not independently fetched or verified offline.",
        "Stake authorities, lockups, balances and validator status cannot be verified offline.",
        "If the Merkle proof is stale the transaction fails; it cannot affect any asset other than the asset ID shown.",
        // Bitcoin. Unresolved change ownership stays visible.
        "Every output is shown. Outputs marked as returning to your wallet were verified from the signing wallet’s own public keys.",
        "Change uses the same multisig accounts, threshold and ordering rule as the inputs. Verify every output.",
        "Input amounts are supplied by the coordinator. Taproot ALL/DEFAULT commits every input amount; incorrect values invalidate the signature.",
    ]

    // The address and its unlisted status must still be visible on a card.
    private static func repeatsContractNotice(_ text: String, _ contract: ReviewContract?) -> Bool {
        guard let contract, contract.role == .contract, !contract.known, contract.token == nil else { return false }
        return text == "This contract is not in the bundled list of known public contracts. That is normal for a new or private deployment; check the address against the project’s own documentation."
    }
}
