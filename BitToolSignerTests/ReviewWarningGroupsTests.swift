import SwiftUI
import Testing
@testable import BitToolSigner

struct ReviewWarningGroupsTests {
    // Public fixture wallet, TRC20 USDT transfer. Only the fee_limit varint changes.
    @Test(arguments: [150, 1000, 1001])
    func energyBudgetDoesNotDetermineVisibilityOfTheFeeExplanation(_ budget: Int) async throws {
        let raw = "0a0200012208000000000000000040e0f4f4c2b1345aae01081f12a9010a31747970652e676f6f676c65617069732e636f6d2f70726f746f636f6c2e54726967676572536d617274436f6e747261637412740a1541c8599111f29c1e1e061265b4af93ea1f274ad78a121541a614f803b6fd780986a42c78ec9c7f77e6ded13c2244a9059cbb00000000000000000000000011111111111111111111111111111111111111110000000000000000000000000000000000000000000000000000000000bc614e7080a0f1c2b1349001"
        let limits = [150: "80a3c347", 1000: "8094ebdc03", 1001: "c098a8dd03"]
        let request: [String: Any] = [
            "chain": "tron", "kind": "transaction",
            "transaction": ["raw_data_hex": raw + (try #require(limits[budget]))]
        ]
        let result = try await SigningEngine().run(operation: "review", parameters: ["request": request])
        let review = TransactionReview(result)
        let groups = ReviewWarningGroups(review)
        #expect(review.contract?.known == true)
        #expect(review.display?.feeKind == "energyBudget")
        #expect(review.display?.fee == "\(budget) TRX")
        #expect(groups.warnings.isEmpty)
        #expect(groups.notes.count == 4)
        #expect(groups.notes == Array(review.warnings.suffix(4)))
        #expect(groups.critical.count == (budget > 1000 ? 1 : 0))
        #expect(review.requiresAcknowledgement == (budget > 1000))
        if budget > 1000 {
            #expect(groups.critical.first?.hasPrefix("HIGH FEE:") == true)
        }
    }

    @Test func criticalMarkersSurviveBatchLabelsAndUnknownWarningsStayVisible() {
        let background = "Contract identity, current permissions and on-chain state are not verified offline."
        let important = ["Final recipient unverified", "This call also sends 150 TRX to the contract.",
                         "Some new effect cannot be verified offline.", background + " Check approval."]
        let critical = ["HIGH RISK: Order 2: You receive nothing for the items you give.",
                        "UNLIMITED spending approval (Call 3).", "No minimum output is set.", "HIGH FEE: Test"]
        let source = important + [background] + critical
        let review = TransactionReview(["chain": "evm", "warnings": source, "riskLevel": "high",
                                        "decodeStatus": "fullyDecoded"])
        let groups = ReviewWarningGroups(review)
        #expect(groups.critical == critical)
        #expect(groups.warnings == important)
        #expect(groups.notes == [background])
        #expect(review.warnings == source)
        #expect(review.requiresAcknowledgement)
    }

    @Test func specificRisksStayVisibleBesideRoutineContext() {
        for (chain, note, warning) in [
            ("bitcoin", "Every output is shown. Outputs marked as returning to your wallet were verified from the signing wallet’s own public keys.", "Every output is shown. Change ownership and the intended multisig policy are not inferred from untrusted PSBT labels."),
            ("evm", "The verifying contract, domain name and current chain state are not verified offline.", "Network context not included in the signed domain; this signature may be reusable on other networks."),
            ("tron", "Owner permission ID 0 may use weighted multisig members. Current membership, weights and threshold are unverified offline.", "Owner permission (ID 0): the requested signer differs from the account address. Current owner membership, weights and threshold are unverified offline. This adds one member signature only; the coordinator must verify membership and sufficient total weight before broadcast."),
            ("solana", "Blockhash freshness, network identity, account state and base network fee cannot be verified offline.", "The recipient wallet is not included in this transaction, only its token account. Make sure the destination token account belongs to the intended recipient.")
        ] {
            let review = TransactionReview(["chain": chain, "warnings": [note, warning],
                                            "riskLevel": "warning", "decodeStatus": "partiallyDecoded"])
            let groups = ReviewWarningGroups(review)
            #expect(groups.notes == [note])
            #expect(groups.warnings == [warning])
            #expect(review.requiresAcknowledgement)
        }
    }

    @Test func unlistedAddressRequiresAnIndependentVisibleNotice() {
        let text = "This contract is not in the bundled list of known public contracts. That is normal for a new or private deployment; check the address against the project’s own documentation."
        for role in ["contract", "spender", "operator", "absent"] {
            let review = TransactionReview([
                "warnings": [text], "contract": ["address": role == "absent" ? "" : "0x123", "role": role, "known": false]
            ])
            let groups = ReviewWarningGroups(review)
            #expect(groups.notes == (role == "contract" ? [text] : []))
            #expect(groups.warnings == (role == "contract" ? [] : [text]))
        }
    }

    @Test @MainActor func narrowAndRightToLeftLayoutsKeepReviewWithinThePage() {
        let review = TransactionReview(["chain": "solana", "warnings": [
            "Blockhash freshness, network identity, account state and base network fee cannot be verified offline.", "Final recipient unverified", "HIGH RISK: Test"
        ]])
        for direction in [LayoutDirection.leftToRight, .rightToLeft] {
            let view = ReviewOverview(review: review)
                .environment(\.layoutDirection, direction)
                .environment(\.dynamicTypeSize, .xxxLarge)
            let controller = UIHostingController(rootView: view)
            let size = controller.sizeThatFits(in: CGSize(width: 320, height: 6000))
            #expect(size.width <= 321)
            #expect(size.height > 150)
        }
    }
}
