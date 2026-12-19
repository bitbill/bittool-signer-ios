import CryptoKit
import Foundation
import Testing
@testable import BitToolSigner

@MainActor
struct BitcoinChangeTests {
    @Test func bundledEngineChecksBIP48BeforeReviewAndSigning() async throws {
        let url = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
            .appendingPathComponent("docs/bitcoin-change-vector.json")
        let fixture = try #require(JSONSerialization.jsonObject(with: Data(contentsOf: url)) as? [String: Any])
        let phrase = try #require(fixture["mnemonic"] as? String)
        let engine = SigningEngine()
        let index = try await engine.run(operation: "derivePublicIndex", parameters: ["mnemonic": phrase])
        let wallets: [[String: Any]] = [["localWalletId": "a", "publicIndex": index]]
        for key in ["psbtWithoutPolicy", "psbtBase64"] {
            let psbt = try #require(fixture[key] as? String)
            let decoded = try await engine.run(operation: "decodePayload", parameters: ["payload": psbt])
            let request = try #require(decoded["request"] as? [String: Any])
            let plan = try await engine.run(operation: "resolveSigningPlan", parameters: ["request": request, "wallets": wallets])
            #expect(plan["status"] as? String == "ready")
            let review = try #require(plan["review"] as? [String: Any])
            let fields = try #require(review["fields"] as? [[String: Any]])
            let changes = fields.filter { ($0["label"] as? String)?.hasSuffix(" ownership") == true }
            if key == "psbtWithoutPolicy" {
                #expect(changes.isEmpty)
                #expect(review["summary"] as? String == "Send 0.00045 BTC")
                continue
            }
            #expect(review["summary"] as? String == "Send 0.00005 BTC")
            #expect(changes.count == 2)
            let tasks = try #require(plan["tasks"] as? [[String: Any]])
            let task = try #require(tasks.first?["id"] as? String)
            let result = try await engine.run(operation: "signPlanTask", parameters: [
                "request": request, "plan": plan, "taskId": task, "mnemonic": phrase
            ])
            let signed = try #require(result["psbt"] as? String)
            let bytes = try #require(Data(base64Encoded: signed))
            let digest = SHA256.hash(data: bytes).map { String(format: "%02x", $0) }.joined()
            #expect(digest == fixture["firstSignedPSBTSHA256"] as? String)
        }
    }
}
