# Offline Clear Signing in 1.3.1

The review card shows what the request asks for. For an exact-input swap compare the input amount, minimum output, token addresses, payer, recipient and any deadline. For exact output compare the desired output with the maximum spend. A quote is an estimate. A minimum of zero triggers a warning. A separate approval gives a spender permission to act and may outlive the swap.

For example, the Base test in `engine/test/clear-signing.test.mjs` asks SwapRouter02 to spend 100 USDC for at least 0.03 WETH. These figures come from the signed integers 100000000 and 30000000000000000 and locally registered decimals 6 and 18. No quote service participates.

## Coverage

| Network | Supported subset | Review boundaries |
| --- | --- | --- |
| Ethereum (1), Base (8453), Arbitrum One (42161), BNB Smart Chain (56) | Selected Uniswap and PancakeSwap V2/V3 routers, SwapRouter02 and Smart Router, multicalls and Universal Router commands. Base also includes Aerodrome V2 pools. | Exact input and output where supported, reversed V3 packed paths, recipients, limits, deadline, sweep, wrap, unwrap, refund and conditional execution. Unknown commands remain visible. |
| The same four chains | 1inch Aggregation Router V6 canonical `swap` with a fixed minimum | Shows input receiver, requested output recipient, executor, flags and limits. The executor remains an undecoded step. Partial fills, unknown flags, appended data and other methods stay opaque. |
| The same four chains | Existing token approvals and typed-data signing, plus registered-token allowance changes and EIP-2612 calls, Permit2 approvals, single and batch permits, transfers and lockdown | Show spender, asset, allowance, owner and expiry when present. An allowance delta cannot establish the resulting allowance offline. Permit2 distinguishes signature expiry from allowance expiry. |
| TRON | Selected SunSwap V2 and V3 swaps, SUN Universal Router commands and Permit2, TRC-20 permissions, JustLend jTRX, jUSDT, jBTC and jUSDD | Show Base58 addresses. Attached TRX and energy budget are separate. Redeeming shares and withdrawing an underlying amount have different units. jTRX self-repayment requires a matching call value. Network and current permissions remain unverified. |
| Solana | Jupiter v6 route, exact-out and shared route layouts including selected V2 variants, Raydium AMM v4, CPMM and CLMM, Orca Whirlpools, SPL and Token-2022 approvals | Jupiter quotes, slippage and platform fee parameters stay separate. Exact-in and exact-out pool swaps show their bounds. A token account does not establish the wallet that owns it. Every parsed swap remains partially decoded and high risk. |

The [deployment table](../engine/data/clear-signing.json) binds 59 EVM and 8 TRON deployments to parser profiles. Five Solana program IDs are pinned in [clear-solana.js](../engine/src/clear-solana.js). These counts are independent of the searchable [public contract directory](KnownContracts.md) and the 3,350-entry token registry. The directory update on 2026-12-19 brought the count to 1,725. A name match never selects a swap parser or reduces risk.

## Rules and limits

- The offline engine derives all fields from the original signing request. The app ships a small method and instruction subset. It never downloads an ABI or executes code from a QR. There is no live simulation, proxy implementation check, account-owner query, lookup-table fetch or execution guarantee.
- EVM matching uses chain ID, destination, profile, selector and canonical ABI encoding. Paths contain at most 16 hops. The protocol walker allows at most 32 visits, 32 displayed steps and five levels including the outer call. Some malformed encodings fail review. Unknown deployments and methods keep the existing opaque view. A direct delegatecall cannot borrow the deployment's parser.
- Universal Router supports canonical five-field V2/V3 swaps, selected Permit2, transfer, sweep, portion, native wrapping and sub-plan commands. It preserves the allow-failure bit. It leaves unsupported payloads such as V4 pool actions uninterpreted. An intermediary recipient, prepaid pair or dynamic router balance cannot establish a final settlement amount. The card never adds a native call value to an input funded by that value.
- Solana parsers check program, instruction tag, account layout, source and destination writability, transfer authority signature and argument length. Jupiter plan parsing accepts a bounded set of known Borsh variants and up to 32 steps. Unknown variants, unsupported remaining-account layouts and malformed bytes stay opaque. Unresolved addresses never supply token identity. CPI effects, Token-2022 extensions, mint ownership and pool state cannot be established from these arguments.
- Every newly recognized protocol transaction requires high-risk confirmation. An unknown child, dynamic amount, unregistered unit, conditional execution or multiple steps prevents a fully decoded swap summary. An entirely unknown plan remains opaque. Standard SPL approvals retain the existing permission warning. Exact calldata or instruction bytes and raw amounts remain in Details.
- Approval, transfer, burn, permission, EIP-7702 and unrecognized instruction warnings remain available alongside swaps. This release provides no general decoder for arbitrary DEXs, cross-chain bridges, arbitrary 1inch executors, Solana CPI or every command of a supported protocol.

## Interface

The optional `display.intents` array preserves the order of the presented steps. Each has an `action`, optional `conditional` and ordered `rows`. Each row carries `label` and `value` as strings. Optional `raw`, `asset` and `symbol` preserve the integer, token identity and unit. Translate a row value only if `valueKey` is true. Present `display.attached` separately and respect its label. If the field is absent, retain the existing review. Render the existing fees, warnings, decode status, raw details, contract notices and explicit consent independently.

Use `review` again with the same request during signing and history replay. Never trust a remote summary or alter a request to change the language. Preserve the request hash and existing signer checks. [ClearSigningTests.swift](../BitToolSignerTests/ClearSigningTests.swift) exercises the iOS bridge. Run `npm run build`, `npm test` and `node test/support/review-text-corpus.mjs` from `engine/` before the native suite.

## Review warning priorities

Signing and the decoded Activity view use the same `ReviewOverview`. `ReviewWarningGroups` classifies the engine's original sentences before translation, preserving order within each group. The original review, request fingerprint, signing checks and acknowledgement policy are unchanged.

| Presentation | Decision |
| --- | --- |
| Always visible, red | Engine markers `HIGH RISK`, `HIGH FEE`, `UNLIMITED` and the explicit warning about a swap with no minimum output. |
| Always visible, amber | Other actionable warnings, including sender mismatches, unresolved recipients, extra value sent, missing domain restrictions and any new or unclassified warning. |
| Always visible, neutral | A [known address](KnownContracts.md) has an information icon. Its identity does not change the transaction risk. |
| Additional information | Only the fixed background messages listed in `ReviewWarningGroups.swift`. The generic unlisted-contract explanation may collapse when its address and status remain visible. Spender and operator warnings stay open. |

For example, a TRON USDT transfer with a 150 TRX energy budget keeps that amount and the unknown total fee on the summary. The network, generic contract, energy and default permission explanations share one expandable row. An attached TRX payment is a separate effect. A high fee flagged by the engine stays red. On supported rollups the summary also states that L1 fees are extra.

## Reference material

The rules use published layouts and the local deployment snapshot. The snapshot date records the local review. It does not attest to present on-chain code.

- Uniswap [V2 deployments](https://developers.uniswap.org/docs/protocols/v2/deployments), [Base V3 deployments](https://developers.uniswap.org/docs/protocols/v3/deployments/v3-base-deployments), [V3 router](https://github.com/Uniswap/swap-router-contracts/blob/main/contracts/interfaces/IV3SwapRouter.sol), [Universal Router commands](https://developers.uniswap.org/docs/protocols/universal-router/concepts/commands), [Permit2 allowances](https://github.com/Uniswap/permit2/blob/main/src/interfaces/IAllowanceTransfer.sol).
- [PancakeSwap V3](https://github.com/pancakeswap/pancake-v3-contracts/blob/main/projects/v3-periphery/contracts/interfaces/ISwapRouter.sol), [Infinity dispatcher](https://github.com/pancakeswap/infinity-universal-router/blob/main/src/base/Dispatcher.sol), [Aerodrome router](https://github.com/aerodrome-finance/contracts/blob/main/contracts/interfaces/IRouter.sol), [1inch deployment](https://business.1inch.com/portal/documentation/apis/swap/classic-swap/quick-start) and [V6 source](https://www.codeslaw.app/contracts/ethereum/0x111111125421ca6dc452d289314280a0f8842a65).
- SUN [V2](https://docs.sun.io/protocols/sunswap-v2/reference/contract/), [V3](https://docs.sun.io/protocols/sunswap-v3/reference/contract/), [universal commands](https://docs.sun.io/protocols/universal-router/reference/functions-and-command/), JustLend [markets](https://docs.justlend.org/developers/deployed_contracts/), [ABIs](https://docs.justlend.org/developers/abis/) and [repayments](https://docs.justlend.org/developers/common_pitfalls/).
- Jupiter [IDL](https://github.com/jup-ag/instruction-parser/blob/main/src/idl/jupiter.ts), [V2 route](https://docs.rs/jupiter-solana-client/latest/src/jupiter_solana_client/generated/instructions/route_v2.rs.html) and [shared route](https://docs.rs/jupiter-aggregator-v6-sdk/latest/jupiter_aggregator_v6_sdk/generated/instructions/struct.SharedAccountsRouteV2Builder.html), Raydium [AMM](https://github.com/raydium-io/raydium-amm/blob/master/program/src/instruction.rs), [CPMM](https://github.com/raydium-io/raydium-cp-swap/blob/master/programs/cp-swap/src/instructions/swap_base_input.rs) and [CLMM](https://github.com/raydium-io/raydium-clmm/blob/master/programs/amm/src/instructions/swap_v2.rs), [Orca swap V2](https://github.com/orca-so/whirlpools/blob/main/programs/whirlpool/src/instructions/v2/swap.rs).
