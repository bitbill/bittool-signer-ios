import Foundation
import Testing
import SwiftUI
@testable import BitToolSigner

struct ClearSigningTests {
    @Test func baseSwapThroughBundledEngine() async throws {
        let tx: [String: Any] = [
            "type": 2, "chainId": 8453, "nonce": 1, "gasLimit": 220000,
            "maxFeePerGas": 3000000000, "maxPriorityFeePerGas": 1000000000,
            "to": "0x2626664c2603336e57b271c5c0b26f421741e481", "value": "0",
            "data": "0x04e45aaf000000000000000000000000833589fcd6edb6e08f4c7c32d4f71b54bda02913000000000000000000000000420000000000000000000000000000000000000600000000000000000000000000000000000000000000000000000000000001f400000000000000000000000011111111111111111111111111111111111111110000000000000000000000000000000000000000000000000000000005f5e100000000000000000000000000000000000000000000000000006a94d74f4300000000000000000000000000000000000000000000000000000000000000000000"
        ]
        let request: [String: Any] = ["chain": "evm", "kind": "transaction", "transaction": tx]
        let result = try await SigningEngine().run(operation: "review", parameters: ["request": request])
        let review = TransactionReview(result)
        #expect(review.requiresAcknowledgement)
        #expect(review.riskLevel == .high)
        let display = try #require(review.display)
        #expect(display.action == "Swap")
        #expect(display.intents.count == 1)
        let step = try #require(display.intents.first)
        #expect(step.rows.first?.shownValue == "100 USDC")
        #expect(step.rows.first?.raw == "100000000")
        let minimum = try #require(step.rows.first { $0.label == "Minimum output" })
        #expect(minimum.shownValue == "0.03 WETH")
        #expect(minimum.asset == "0x4200000000000000000000000000000000000006")
        #expect(display.counterparty == "0x1111111111111111111111111111111111111111")
        #expect(review.fields.contains { $0.label == "Exact calldata" })
    }

    @Test func conditionalAndAttachedAmountsStaySeparate() throws {
        let valid: [String: Any] = [
            "action": "Transfer", "conditional": true,
            "rows": [["label": "Amount", "value": "9007199254740993", "symbol": "USDC"]]
        ]
        var data: [String: Any] = [
            "action": "Batch Transaction", "intents": [valid],
            "attached": ["label": "Attached amount", "value": "1", "symbol": "TRX"]
        ]
        let display = try #require(ReviewDisplay(data))
        #expect(display.intents.first?.conditional == true)
        #expect(display.intents.first?.rows.first?.shownValue == "9007199254740993 USDC")
        #expect(display.attached?.shownValue == "1 TRX")
        data["intents"] = [valid, ["action": "Swap"]]
        #expect(ReviewDisplay(data) == nil)
    }

    @MainActor @Test func summaryGrowsForEachStepOnNarrowScreens() {
        let step: [String: Any] = [
            "action": "Swap", "conditional": true,
            "rows": [
                ["label": "Input amount", "value": String(repeating: "9", count: 78), "symbol": "raw units"],
                ["label": "Recipient", "value": "0x1111111111111111111111111111111111111111"]
            ]
        ]
        func height(_ count: Int, _ direction: LayoutDirection) -> CGFloat {
            let review = TransactionReview([
                "chain": "evm", "decodeStatus": "partiallyDecoded", "riskLevel": "high",
                "display": ["action": "Batch Transaction", "intents": Array(repeating: step, count: count)] as [String: Any]
            ])
            let view = ReviewSummaryCard(review: review)
                .environment(\.layoutDirection, direction)
                .environment(\.dynamicTypeSize, .xxxLarge)
            let controller = UIHostingController(rootView: view)
            let size = controller.sizeThatFits(in: CGSize(width: 320, height: 6000))
            #expect(size.width <= 321)
            return size.height
        }
        for direction in [LayoutDirection.leftToRight, .rightToLeft] {
            let one = height(1, direction)
            let two = height(2, direction)
            #expect(two > one + 120)
        }
    }

    @Test func localizeOnlyEngineLabelsAndValues() {
        let lookup: ReviewText.Lookup = { ["Caller": "调用方", "Swap": "兑换"][$0] }
        #expect(ReviewText.detailValue(label: "Call 1: Recipient", value: "Caller", translate: lookup) == "调用方")
        #expect(ReviewText.detailValue(label: "Instruction 1 · Action", value: "Swap", translate: lookup) == "兑换")
        #expect(ReviewText.detailValue(label: "Message", value: "Swap", translate: lookup) == "Swap")
    }
}
