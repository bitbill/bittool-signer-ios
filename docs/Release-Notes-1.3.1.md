# BitTool Signer for iOS 1.3.1 (build 7)

## Check swaps and approvals before signing

For supported operations on Ethereum, Base, Arbitrum One, BNB Smart Chain, TRON and Solana, review the input, minimum output or maximum spend, recipient and permissions. Check every step, including conditional and undecoded actions. Quotes and limits come from the transaction. Actual settlement depends on execution. See [Clear Signing](Clear-Signing.md) for coverage.

Review and Activity now put critical risks and warnings first. Known contracts use an information icon. Tap **Additional information** for routine offline checks and fee explanations. Recognizing an address does not establish that an action is safe.

## Identify tokens and NFTs in Activity

Open a supported transfer in Activity to copy the token contract or Solana mint. Listed tokens show their symbol and name from the offline registry. For NFTs, check the full token ID or Solana asset identifier. These [details](Compatibility.md#asset-identification-in-activity) are available while the original request is stored and can be verified.

## Pair a Bitcoin multisig account and verify change

The wallet-level QR stays at v2 and adds a `btc-ms` entry to `accounts`. Its `xpub` is the native BIP48 P2WSH cosigner key shown under **BTC Multisig**. The identity signature still covers only the fixed identity message.

Personal Bitcoin outputs and supported multisig outputs can return to either address branch. Supply `btcMsXpubs` in the PSBT to enable group verification. The signer checks all funding scripts and reads their threshold. Give each change output a BIP32 derivation so the signer can check any non-hardened index directly. Without paths the search covers 0–99 on both branches. [Integration guide and example](Bitcoin-Change.md).

## Generate a recovery phrase with physical dice

For [issue #3](https://github.com/bitbill/bittool-signer-ios/issues/3), choose **Physical Dice (Advanced)** when creating a wallet. Enter 50 independent rolls for 12 words or 99 for 24. The result depends only on the sequence. The fixed buttons record physical rolls. A pattern warning asks for confirmation before generation if the sequence shows unusually long repeats, a dominant face or a short cycle. **Random (Recommended)** remains the default. See [the conversion and offline checks](Dice.md) and [public test vectors](dice-test-vectors.json).

Use **Learn More** above the generation buttons to compare both methods. The animated guide shows how to read each throw and tap the matching number once. **View Demo** reopens the guide without changing your entries.

Screenshot warnings now follow the selected app language, including on the verification screen.

Keep the rolls private. Switching apps hides the rolls and keeps your progress while the setup session stays in memory. Going back or taking a screenshot during entry clears the rolls. Once the phrase is generated, you can return to the same step while the app stays in memory. The words are hidden again and you must re-enter any verification answers and wallet password.

The eye icon shows whether rolls, passphrases and passwords are visible. A slashed eye means the text is hidden.

## Check for a network before handling secrets

For [issue #5](https://github.com/bitbill/bittool-signer-ios/issues/5), a banner warns when iOS reports an available network path. Disconnect Wi-Fi, cellular data and wired networks first. When the path is available or unknown, the app asks before generation, import and each signature. Cancel to stop the operation. The [monitor](Security.md#local-network-warning) uses local OS status only and makes no network requests. Always verify isolation yourself.

## Scan a missing previous transaction

Some wallets shorten Bitcoin PSBTs for QR display. In particular, [Sparrow 2.5.7](https://github.com/sparrowwallet/sparrow/blob/2.5.7/src/main/java/com/sparrowwallet/sparrow/transaction/HeadersController.java#L1171-L1178) leaves out the previous transaction for a single native SegWit input, even when a saved PSBT file includes it. This is the case reported in [issue #6](https://github.com/bitbill/bittool-signer-ios/issues/6).

1. Scan the PSBT as usual. A complete request goes straight to review.
2. If the scanner shows a transaction ID, find the **previous transaction that paid the input** in the other wallet. Compare its ID with the one on screen.
3. Show the QR code for that transaction and scan it. Sparrow's [transaction display](https://github.com/sparrowwallet/sparrow/blob/2.5.7/src/main/java/com/sparrowwallet/sparrow/transaction/HeadersController.java#L1587-L1598) supports raw transaction data. A QR containing only the ID cannot supply the missing bytes.
4. Review the completed request, including all outputs and the fee, before authorizing it.

This second scan applies to a single SegWit v0 input with a witness UTXO. It checks the transaction ID, output index, amount and script. A mismatch stops the scan. For multiple inputs with missing previous transactions, or if the other wallet cannot display the funding transaction, export a complete PSBT with the previous transactions included and use **Scan → Import File** via offline transfer. Repeating the compact PSBT cannot restore omitted data.

## Make signed Bitcoin QR codes easier to scan

On the signature screen or in **Activity → Show QR Code**, open **QR format**. For a single code, try **Animated QR**. For a lower-resolution camera, choose **Low-density QR**. With multiple frames you can pause, resume or change playback to 0.5×, 1× or 1.5×. Select **Original** to restore the initial frames.

Switching the display preserves the signed PSBT and requires no new signature. The exported file and saved record remain unchanged. This addresses [issue #7](https://github.com/bitbill/bittool-signer-ios/issues/7).

The two-scan flow and signed bytes have been tested with synthetic transactions. A physical iPhone and Sparrow camera round trip is still pending.
