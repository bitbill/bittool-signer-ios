import Foundation
import Testing
@testable import BitToolSigner

struct ActivityAssetTests {
    private let usdc = "0xa0b86991c6218b36c1d19d4a2e9eb0ce3606eb48"
    private let other = "0x1111111111111111111111111111111111111111"
    private let recipient = String(repeating: "0", count: 24) + String(repeating: "2", count: 40)
    private let one = String(repeating: "0", count: 63) + "1"

    private func review(_ to: String, _ calldata: String, chain: String = "1") async throws -> TransactionReview {
        let tx: [String: Any] = [
            "type": 2, "chainId": chain, "nonce": 0, "gasLimit": 100_000, "maxFeePerGas": 2_000_000_000,
            "maxPriorityFeePerGas": 1_000_000_000, "to": to, "value": "0", "data": calldata
        ]
        let request: [String: Any] = ["chain": "evm", "kind": "transaction", "transaction": tx]
        return TransactionReview(try await SigningEngine().run(operation: "review", parameters: ["request": request]))
    }

    @Test func tokenIdentityIsScopedToTheSigningNetwork() async throws {
        let calldata = "0xa9059cbb" + recipient + one
        let listed = try await review(usdc, calldata)
        let token = try #require(ActivityAsset(listed))
        #expect(token.isListed)
        #expect(token.token?.symbol == "USDC")
        #expect(token.address.lowercased() == usdc)
        let unknown = try await review(usdc, calldata, chain: "8453")
        let unlisted = try #require(ActivityAsset(unknown))
        #expect(!unlisted.isListed && unlisted.kind == .token)
        #expect(unlisted.address.lowercased() == usdc)
        #expect(unlisted.tokenID == nil)
        let native = try await review(other, "0x")
        #expect(ActivityAsset(native) == nil)
        let opaque = try await review(usdc, "0xdeadbeef")
        #expect(ActivityAsset(opaque) == nil)
    }

    @Test func nftIDsStayWholeAndAmbiguousSelectorsStayAmbiguous() async throws {
        let args = recipient + recipient + String(repeating: "f", count: 64)
        let nft = try await review(other, "0x42842e0e" + args)
        let item = try #require(ActivityAsset(nft))
        #expect(item.address == other)
        #expect(item.kind == .nft)
        #expect(item.tokenID == "115792089237316195423570985008687907853269984665640564039457584007913129639935")
        let ambiguous = try await review(other, "0x23b872dd" + recipient + recipient + one)
        let maybeNFT = try #require(ActivityAsset(ambiguous))
        #expect(maybeNFT.kind == .ambiguous && maybeNFT.tokenID == "1")
        let short = try await review(other, "0x42842e0e" + recipient + recipient + one)
        #expect(short.display?.summaryTokenID == nil)
        #expect(ActivityAsset(short)?.tokenID == "1")
    }

    @Test func erc1155BatchesKeepIDsAndQuantities() async throws {
        func word(_ n: Int) -> String {
            let hex = String(n, radix: 16)
            return String(repeating: "0", count: 64 - hex.count) + hex
        }
        let calldata = "0x2eb2c2d6" + recipient + recipient + [160, 256, 352, 2, 0, 7, 2, 3, 10, 0].map(word).joined()
        let tx = try await review(other, calldata)
        let batch = try #require(ActivityAsset(tx))
        #expect(batch.kind == .multiToken && batch.address == other)
        #expect(batch.items == "#0 × 3\n#7 × 10")
    }

    @Test func solanaNeverUsesTheProgramOrDestinationAsTheMint() throws {
        let address = "EPjFWdd5AufqSSqeM2qN1xzybapC8G4wEGGkZwyTDt1v"
        var raw: [String: Any] = ["chain": "solana", "contract": ["address": "11111111111111111111111111111111"],
                                  "fields": [["label": "Instruction 1 · Mint", "value": address],
                                             ["label": "Instruction 2 · Action", "value": "Transfer tokens"],
                                             ["label": "Instruction 2 · Destination token account", "value": address]]]
        #expect(ActivityAsset(TransactionReview(raw)) == nil)
        raw["fields"] = [["label": "Instruction 1 · Action", "value": "Send tokens"],
                         ["label": "Instruction 1 · Mint", "value": address]]
        let mint = try #require(ActivityAsset(TransactionReview(raw)))
        #expect(mint.address == address && mint.kind == .mint)
        raw["display"] = ["action": "Send Core NFT", "assetKind": "nft", "assetContractLabel": "Asset ID", "assetContract": address]
        let nft = try #require(ActivityAsset(TransactionReview(raw)))
        #expect(nft.kind == .assetID && nft.address == address && nft.tokenID == nil)
    }
}
