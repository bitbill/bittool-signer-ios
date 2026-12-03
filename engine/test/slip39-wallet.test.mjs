// A wallet restored from a SLIP-39 backup (Trezor's Shamir format, single share).
// SLIP-39 uses the decrypted master secret — 16 or 32 bytes — as the BIP32 seed, with
// no BIP39 stretching. The app decodes the backup natively and hands the engine that
// seed; from there everything is the same as for a BIP39 wallet: the public index, the
// wallet-level pairing code BitTool Wallet scans, and signing on every chain, from the
// same QR requests BitTool Wallet sends. Seeds are the master secrets of the official
// SLIP-0039 test vectors (passphrase "TREZOR"); public and unfunded.
import test from 'node:test';
import assert from 'node:assert/strict';
import { createHmac, createPrivateKey, createPublicKey } from 'node:crypto';
import { HDKey } from '@scure/bip32';
import { Transaction as BitcoinTx, p2wpkh, p2pkh } from '@scure/btc-signer';
import { base58, base58check } from '@scure/base';
import { sha256 } from '@noble/hashes/sha2.js';
import { secp256k1 } from '@noble/curves/secp256k1.js';
import { ed25519 } from '@noble/curves/ed25519.js';
import { Transaction, getBytes, recoverAddress, Signature, verifyMessage } from 'ethers';
import { UR, UREncoder } from '@ngraveio/bc-ur';
import { derivePublicIndex, derivePublicKeyAt } from '../src/public-index.js';
import { signKhV2 } from '../src/kh2.js';
import { resolveSigningPlan, signPlanTask } from '../src/resolver.js';
import { createWalletPairing, decodeWalletPairing, decodeQR, encodeQR, encodeResponse } from '../protocols.js';

// Official SLIP-0039 vectors 1 (128-bit) and 2 (256-bit) without sharing. The
// 128-bit root key is the vector's own xprv; the 256-bit one is checked through
// an independent BIP32 derivation of its master secret.
const V128 = { secret: 'bb54aac4b89dc868ba37d9cc21b2cece',
  xprv: 'xprv9s21ZrQH143K4QViKpwKCpS2zVbz8GrZgpEchMDg6KME9HZtjfL7iThE9w5muQA4YPHKN1u5VM1w8D4pvnjxa2BmpGMfXr7hnRrRHZ93awZ' };
const V256 = { secret: '989baf9dcaad5b10ca33dfd8cc75e42477025dce88ae83e75a230086a0e00e92' };
const buf = hex => Buffer.from(hex, 'hex');
const fp = n => n.toString(16).padStart(8, '0');

/** Independent SLIP-0010 Ed25519 derivation with Node's crypto. */
function solanaAddress(seedHex, path) {
  const hmac = (key, data) => createHmac('sha512', key).update(data).digest();
  let I = hmac('ed25519 seed', buf(seedHex));
  for (const part of path.split('/').slice(1)) {
    const index = Buffer.alloc(4); index.writeUInt32BE(Number(part.slice(0, -1)) + 0x80000000);
    I = hmac(I.subarray(32), Buffer.concat([Buffer.from([0]), I.subarray(0, 32), index]));
  }
  const key = createPrivateKey({ key: Buffer.concat([Buffer.from('302e020100300506032b657004220420', 'hex'), I.subarray(0, 32)]), format: 'der', type: 'pkcs8' });
  return base58.encode(createPublicKey(key).export({ format: 'der', type: 'spki' }).subarray(-32));
}

test('A SLIP-39 master secret is the BIP32 seed: the public index matches the vector', () => {
  for (const { secret, xprv } of [V128, V256]) {
    const root = xprv ? HDKey.fromExtendedKey(xprv) : HDKey.fromMasterSeed(buf(secret));
    const index = derivePublicIndex({ seed: secret });
    assert.equal(index.masterFingerprint, fp(root.fingerprint));
    for (const node of index.bitcoinPublicNodes) assert.equal(node.xpub, root.derive(node.accountPath).publicExtendedKey, node.accountPath);
    assert.equal(index.evmAccountNode.xpub, root.derive("m/44'/60'/0'").publicExtendedKey);
    for (const key of index.solanaPublicKeys) assert.equal(key.address, solanaAddress(secret, key.path), key.path);
  }
});

test('Seeds of 16, 32 and 64 bytes are accepted, and nothing else', () => {
  for (const bytes of [16, 32, 64]) assert.ok(derivePublicIndex({ seed: 'ab'.repeat(bytes) }).walletKeyId);
  for (const bytes of [0, 8, 20, 48, 63, 65]) assert.throws(() => derivePublicIndex({ seed: 'ab'.repeat(bytes) }), /Invalid wallet seed/, String(bytes));
  // A seed and a phrase together are still refused.
  assert.throws(() => derivePublicIndex({ seed: V128.secret, mnemonic: 'abandon' }), /either a seed or a recovery phrase/);
});

test('BitTool Wallet reads a SLIP-39 wallet’s pairing code like any other', () => {
  const index = derivePublicIndex({ seed: V128.secret });
  const identity = signKhV2({ seed: V128.secret, epoch: 1 });
  const qr = createWalletPairing({ publicIndex: index, khSig: identity.signature });
  // The decoder BitTool Wallet follows refuses a code whose identity signature
  // its own public keys do not verify, so decoding is the check.
  const pairing = decodeWalletPairing({ frames: qr.frames });
  assert.deepEqual([pairing.masterFingerprint, pairing.khEpoch, pairing.khSig], [index.masterFingerprint, 1, identity.signature]);
  const root = HDKey.fromExtendedKey(V128.xprv);
  assert.deepEqual(pairing.accounts.filter(a => a.chain === 'btc').map(a => a.xpub),
    ["m/84'/0'/0'", "m/86'/0'/0'", "m/49'/0'/0'", "m/44'/0'/0'"].map(p => root.derive(p).publicExtendedKey));
  assert.equal(pairing.accounts.find(a => a.chain === 'evm').xpub, root.derive("m/44'/60'/0'").publicExtendedKey);
  assert.equal(pairing.accounts.find(a => a.chain === 'tron').xpub, root.derive("m/44'/195'/0'").publicExtendedKey);
  assert.equal(qr.verify.find(v => v.address.startsWith('0x')).address, derivePublicKeyAt(index, 'evm', "m/44'/60'/0'/0/0").address);
});

test('A SLIP-39 wallet signs BitTool Wallet’s requests on Bitcoin, EVM, TRON and Solana', () => {
  const seed = V128.secret, index = derivePublicIndex({ seed });
  const wallets = [{ localWalletId: 'slip39', publicIndex: index }];
  const xfp = parseInt(index.masterFingerprint, 16);
  // Minimal CBOR for the request maps, as BitTool Wallet writes them.
  const head = (major, n) => n < 24 ? Buffer.from([major * 32 + n]) : n < 256 ? Buffer.from([major * 32 + 24, n])
    : (b => (b[0] = major * 32 + 25, b.writeUInt16BE(n, 1), b))(Buffer.alloc(3));
  const cbor = v => Buffer.isBuffer(v) ? Buffer.concat([head(2, v.length), v]) : typeof v === 'string' ? Buffer.concat([head(3, Buffer.byteLength(v)), Buffer.from(v)])
    : typeof v === 'number' ? (v < 65536 ? head(0, v) : Buffer.concat([Buffer.from([26]), (b => (b.writeUInt32BE(v), b))(Buffer.alloc(4))]))
    : typeof v === 'boolean' ? Buffer.from([v ? 245 : 244]) : Array.isArray(v) ? Buffer.concat([head(4, v.length), ...v.map(cbor)])
    : v instanceof Map ? Buffer.concat([head(5, v.size), ...[...v].flatMap(([k, x]) => [cbor(k), cbor(x)])]) : Buffer.concat([head(6, v.tag), cbor(v.value)]);
  const frames = (type, map) => new UREncoder(new UR(cbor(map), type), 400).encodeWhole().map(s => s.toUpperCase());
  const keypath = path => ({ tag: 304, value: new Map([[1, path.split('/').slice(1).flatMap(p => [Number(p.replace("'", '')), p.endsWith("'")])], [2, xfp]]) });
  const requestId = () => ({ tag: 37, value: buf('8f235e99e6e84044a51d51ec3ec942b0') });
  const sign = inputFrames => {
    const request = decodeQR({ frames: inputFrames }).request;
    const plan = resolveSigningPlan({ request, wallets });
    assert.equal(plan.status, 'ready', plan.message);
    const result = signPlanTask({ request, plan, taskId: plan.tasks[0].id, seed, riskAcknowledged: true });
    assert.ok(encodeResponse({ request, result }).frames.length > 0, 'the signed response encodes for the wallet');
    return result;
  };

  // EVM: an EIP-1559 transfer and a personal message.
  const evm = derivePublicKeyAt(index, 'evm', "m/44'/60'/0'/0/0");
  const ethMap = (bytes, type, chainId) => new Map([[1, requestId()], [2, bytes], [3, type], ...(chainId ? [[4, chainId]] : []), [5, keypath(evm.path)], [6, buf(evm.address.slice(2))], [7, 'BitTool Wallet']]);
  const tx = Transaction.from({ type: 2, chainId: 1, nonce: 7, gasLimit: 21000n, to: '0x000000000000000000000000000000000000dead', value: 1n, maxFeePerGas: 30000000000n, maxPriorityFeePerGas: 1000000000n });
  const signedTx = sign(frames('eth-sign-request', ethMap(Buffer.from(getBytes(tx.unsignedSerialized)), 4, 1)));
  const raw = buf(signedTx.qrSignature);
  assert.equal(recoverAddress(tx.unsignedHash, Signature.from({ r: '0x' + raw.subarray(0, 32).toString('hex'), s: '0x' + raw.subarray(32, 64).toString('hex'), yParity: raw[64] })), evm.address);
  const text = Buffer.from('SLIP-39 wallet: public test only.');
  assert.equal(verifyMessage(text, '0x' + sign(frames('eth-sign-request', ethMap(text, 3, 1))).signature), evm.address);

  // Solana: a legacy transfer from the standard preset.
  const sol = derivePublicKeyAt(index, 'solana', "m/44'/501'/0'/0'");
  const lamports = Buffer.alloc(8); lamports.writeBigUInt64LE(1000n);
  const solMessage = Buffer.concat([Buffer.from([1, 0, 1, 3]), Buffer.from(base58.decode(sol.address)), Buffer.alloc(32, 4), Buffer.alloc(32), Buffer.alloc(32, 9), Buffer.from([1, 2, 2, 0, 1, 12, 2, 0, 0, 0]), lamports]);
  const solMap = new Map([[1, requestId()], [2, solMessage], [3, keypath(sol.path)], [4, Buffer.from(base58.decode(sol.address))], [5, 'BitTool Wallet'], [6, 1]]);
  assert.ok(ed25519.verify(buf(sign(frames('sol-sign-request', solMap)).signature), solMessage, base58.decode(sol.address)));
  assert.equal(sol.address, solanaAddress(seed, "m/44'/501'/0'/0'"));

  // TRON: a TRX transfer.
  const tron = derivePublicKeyAt(index, 'tron', "m/44'/195'/0'/0/0"), b58 = base58check(sha256);
  const vi = n => { n = BigInt(n); const b = []; do { const v = Number(n & 127n); n >>= 7n; b.push(v | (n ? 128 : 0)); } while (n); return Buffer.from(b); };
  const pn = (k, n) => Buffer.concat([vi(k * 8), vi(n)]), pb = (k, b) => Buffer.concat([vi(k * 8 + 2), vi(b.length), Buffer.from(b)]);
  const value = Buffer.concat([pb(1, b58.decode(tron.address)), pb(2, b58.decode('TJRabPrwbZy45sbavfcjinPJC18kjpRTv8')), pn(3, 1000000)]);
  const contract = Buffer.concat([pn(1, 1), pb(2, Buffer.concat([pb(1, Buffer.from('type.googleapis.com/protocol.TransferContract')), pb(2, value)]))]);
  const tronRaw = Buffer.concat([pb(1, Buffer.from([0, 1])), pb(4, Buffer.alloc(8)), pn(8, 1800000060000), pb(11, contract), pn(14, 1800000000000)]);
  const tronMap = new Map([[1, requestId()], [2, tronRaw], [3, 1], [4, keypath(tron.path)], [5, Buffer.from(b58.decode(tron.address))], [6, 'BitTool Wallet']]);
  const tronResult = sign(frames('tron-sign-request', tronMap));
  assert.ok(secp256k1.verify(buf(tronResult.signature).subarray(0, 64), buf(tronResult.digest), buf(tron.publicKey), { prehash: false, lowS: true }));

  // Bitcoin: a native SegWit PSBT with the full previous transaction.
  const btc = derivePublicKeyAt(index, 'bitcoin', "m/84'/0'/0'/0/0"), payment = p2wpkh(buf(btc.publicKey));
  const prev = new BitcoinTx(); prev.addInput({ txid: Buffer.alloc(32, 1), index: 0 }); prev.addOutput({ script: payment.script, amount: 100000n });
  const psbt = new BitcoinTx();
  psbt.addInput({ txid: prev.id, index: 0, nonWitnessUtxo: prev.unsignedTx, witnessUtxo: { script: payment.script, amount: 100000n },
    bip32Derivation: [[buf(btc.publicKey), { fingerprint: xfp, path: [0x80000054, 0x80000000, 0x80000000, 0, 0] }]] });
  psbt.addOutput({ script: payment.script, amount: 90000n });
  const signed = BitcoinTx.fromPSBT(Buffer.from(sign(encodeQR({ type: 'crypto-psbt', payload: Buffer.from(psbt.toPSBT()).toString('base64'), encoding: 'base64' }).frames).psbt, 'base64'));
  const [pub, signature] = signed.getInput(0).partialSig[0];
  assert.ok(secp256k1.verify(signature.subarray(0, -1), signed.preimageWitnessV0(0, p2pkh(pub).script, 1, 100000n), pub, { prehash: false, format: 'der', lowS: true }));
  signed.finalize();
  assert.ok(signed.extract().length > 0);
});
