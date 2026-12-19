import Foundation

/// Asset identity for a locally decoded receipt. A known contract can be a
/// router, spender or program. Only the token registry supplies a ticker.
struct ActivityAsset: Hashable {
    enum Kind: Hashable { case token, nft, multiToken, ambiguous, mint, nftMint, assetID }
    let kind: Kind
    let address: String
    var token: ReviewAsset?
    var tokenID: String?
    var items: String?
    var isListed: Bool { token != nil }

    init?(_ review: TransactionReview) {
        guard review.chain != .bitcoin else { return nil }
        if let display = review.display, let assetKind = display.assetKind,
           let contract = display.assetContract, AddressFormatter.looksLikeAddress(contract) {
            address = contract
            if review.chain == .solana {
                // The mint or asset accounts identify Solana NFTs themselves.
                kind = display.assetContractLabel == "Asset ID" ? .assetID : .nftMint
            } else {
                switch assetKind {
                case .nft, .nftOrder: kind = .nft
                case .nftOrToken: kind = .ambiguous
                case .multiToken:
                    kind = .multiToken
                    // The headline only lists the first two distinct identifiers.
                    items = review.fields.first { $0.label == "Items" || $0.label.hasSuffix(": Items") }?.value
                }
                tokenID = display.tokenId
            }
            return
        }

        if let asset = review.asset {
            guard asset.chainFamily == review.chain.rawValue,
                  review.chain != .evm || (asset.chainId != nil && asset.chainId == review.network?.chainID),
                  AddressFormatter.looksLikeAddress(asset.assetAddress) else { return nil }
            kind = review.chain == .solana ? .mint : .token
            address = asset.assetAddress
            token = asset
            return
        }

        // Unknown fungible transfers don't carry review.asset. Require the
        // engine's exact transfer fields in the same call/instruction. Do not
        // infer a token from the title, the recipient or the displayed units.
        let fields = review.fields
        switch review.chain {
        case .evm, .tron:
            let methods = fields.filter { $0.value == "transfer(address,uint256)" &&
                ($0.label == "Method" || $0.label.hasSuffix(": Method")) }
            guard methods.count == 1, let method = methods.first else { return nil }
            let prefix = String(method.label.dropLast("Method".count))
            let target = review.chain == .tron ? "Contract" : "Recipient / contract"
            guard fields.contains(where: { $0.label == prefix + "Token amount (raw units)" }),
                  !fields.contains(where: { $0.label == prefix + "Asset" }),
                  let contract = fields.first(where: { $0.label == prefix + target })?.value,
                  AddressFormatter.looksLikeAddress(contract) else { return nil }
            kind = .token
            address = contract
        case .solana:
            let transfers = fields.filter { $0.shortLabel == "Action" && $0.value == "Send tokens" }
            guard transfers.count == 1, let group = transfers.first?.group,
                  !fields.contains(where: { $0.group == group && $0.shortLabel == "Asset" }),
                  let mint = fields.first(where: { $0.group == group && $0.shortLabel == "Mint" })?.value,
                  AddressFormatter.looksLikeAddress(mint) else { return nil }
            kind = .mint
            address = mint
        case .bitcoin:
            return nil
        }
    }
}
