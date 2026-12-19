# Bitcoin change verification in BitTool Signer 1.3.1

The [wallet-level QR](Wallet-Pairing-v2.md) stays at version 2. Find the entry with `chain: "btc-ms"` in `accounts` and read its `xpub`. It represents one mainnet P2WSH cosigner at `m/48'/0'/0'/2'`. The signer appends this eighth account after the original seven. Older v2 codes may omit it. The nine first-address checks stay the same because a cosigner key cannot produce a shared address on its own.

Check the full key independently on the signer before adding it to a group. The existing `khSig` verifies the fixed text `OwnbitAuth:v2:epoch=N` under the BIP44 identity key. Its message contains neither the BIP48 key nor a hash of the pairing payload. Replacing a valid cosigner key with another valid key leaves this signature valid.

## Sending a policy with a PSBT

Collect one account public key per signer. These are sensitive watch-only data that link the group's addresses. Share the PSBT only with the intended participants. Never include private keys.

For an internal engine request, pass `{chain: "bitcoin", psbt: "<base64>", btcMsXpubs: [keyA, keyB, keyC]}`. The optional `btcMsOrder` is `multi` by default. For a QR, paste or file put the same policy **inside** the PSBT. The app accepts the usual Bitcoin transports, including crypto-psbt and BBQR. Do not wrap the PSBT in a JSON QR or change the UR type.

Use a single [BIP174 global proprietary record](https://bips.dev/174/) in PSBT v0 or v2. The following namespace and JSON value are specific to BitTool. The BIP32 path fields are standard PSBT records.

| Component | Encoding |
|---|---|
| Full key bytes | `fc 07 62 69 74 74 6f 6f 6c 01` |
| Key length on the wire | CompactSize `0a`, followed by the ten key bytes above |
| Proprietary suffix for libraries that supply type `fc` | `07626974746f6f6c01`, identifier `bittool`, subtype 1, empty keydata |
| Value | CompactSize byte length followed by UTF-8 JSON, at most 4,096 value bytes |
| Example value with placeholders | `{"btcMsXpubs":["xpubA…","xpubB…","xpubC…"],"btcMsOrder":"multi"}` |

Supply 2–16 distinct mainnet BIP48 native P2WSH account keys. Valid `Zpub` keys are normalized to standard `xpub`. A decoded public key must have a valid checksum, curve point, depth 4 and final child number `2'`. These bytes alone do not prove the entire hardened origin. The signer checks membership against its own account and reconstructs every funding script. An empty array, conflicting internal and wire metadata, unknown policy fields, bad keys or inconsistent inputs invalidate the request. Unrelated PSBT fields are preserved.

Read M from each input's CHECKMULTISIG witness script. N must equal the key count. Each input must have the same M and N, with 1 ≤ M ≤ N. No separate threshold fields or transaction-wide change index are needed.

## Address generation and matching

1. For a mainnet [BIP48](https://bips.dev/48/) account derive the non-hardened children `/branch/index` from **all** members at the same location. Branch 0 is receive and branch 1 is change. Check both because a wallet may reuse a receive address.
2. With `multi`, keep the array in the exact signing order, as in Ownbit BTC multisig v10. With explicit `sortedmulti`, sort the compressed 33-byte **child** keys lexicographically by bytes for each location per [BIP67](https://bips.dev/67/). Never sort xpub strings. Apply one rule throughout. Do not try alternate permutations until one matches.
3. Construct the witness script `OP_M <pub1> … <pubN> OP_N OP_CHECKMULTISIG`. Its native P2WSH scriptPubKey is `00 20 || SHA256(witnessScript)`. The mainnet SegWit v0 address is Bech32 with HRP `bc`.
4. Require the complete witness script and scriptPubKey to match **every** input's verified previous output. All SegWit v0 inputs require the full previous transaction before review. Mixed policies, unknown funding scripts and a local key absent from the policy cannot be signed. The decrypted wallet is checked again when signing.
5. For every output compare the reconstructed scriptPubKey byte for byte. Only a match is change. A transfer to an individual cosigner is a payment. With no policy the standard PSBT signing rules still apply and no shared output is assumed to be change. Unverified spendable outputs count toward the amount sent. OP_RETURN value remains a burn. All outputs and the fee stay visible.

## Paths and limits

Put `PSBT_IN_BIP32_DERIVATION` (0x06) on each input and `PSBT_OUT_BIP32_DERIVATION` (0x02) on **each** change or self-payment output. Include a record for each signer where possible. Use the compressed child public key as keydata, then that member's four-byte master fingerprint and full path (little-endian uint32 components, hardened bit set on the first four BIP48 levels) as the value. For example, two change outputs may use `m/48'/0'/0'/2'/0/23` and `m/48'/0'/0'/2'/1/100000`. The path only selects a candidate. The script decides ownership.

| Case | With a usable path | Without a path |
|---|---|---|
| Multisig inputs with policy | Direct verification | Search each branch at 0–99. Reject an unresolved input. |
| Multisig outputs with policy | Direct verification | Search each branch at 0–99. Count unresolved outputs as payments. |
| Personal BTC outputs | Direct verification | Search both branches at 0–99 under the matching registered account. A verified input path can also prove reuse of that same address. |
| Ordinary personal BTC inputs | Existing PSBT key matching | Existing fallback at `/0/0` only |

Direct paths accept non-hardened index 0 through 2,147,483,647 without iterating to the requested number. Personal account 0 uses BIP44 P2PKH, BIP49 P2SH-P2WPKH, BIP84 P2WPKH and BIP86 P2TR. Taproot uses the corresponding [BIP371](https://bips.dev/371/) x-only key derivation fields. The new group policy applies only to native BIP48 P2WSH. Existing support for other input scripts is unchanged without the policy.

## Reproducible example

[Public fixture](bitcoin-change-vector.json) uses synthetic outputs and a public test phrase. Never fund it. The 2-of-3 input is 46,000 sat at `/0/3`. The external payment is 5,000 sat. Two outputs of 20,000 sat each return to `/1/100000` by path and `/0/99` by search. The fee is 1,000 sat. Without the policy the review conservatively reports 45,000 sat sent. The signed PSBT retains the proprietary record and derivation data.

Run `node --test test/bitcoin-change.test.mjs test/wallet-pairing.test.mjs` from `engine/`. Tests include different signing orders, replaced cosigners, wrong thresholds, false output hints, both PSBT versions, partial signatures, large indexes and fee warnings.
