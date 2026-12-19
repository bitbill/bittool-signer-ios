import { HDKey } from '@scure/bip32';
import { OutScript, getInputType, p2ms, p2wsh, p2pkh, p2sh, p2wpkh, p2tr } from '@scure/btc-signer';
import { compareBytes } from '@scure/btc-signer/utils.js';
import { BITCOIN_PROFILES, derivePublicKeyAt } from './public-index.js';
import { parseProtocolJSON } from './protocol-json.js';
import { check, fail, bytesToHex, hexToBytes, equal, text } from './util.js';

// Exact paths in the PSBT can use any unhardened index. Never walk up to
// an attacker-supplied index. Missing hints get this bounded search instead.
export const CHANGE_LOOKAHEAD = 100;
const ACCOUNT = BITCOIN_PROFILES['multisig-native'];
const HARDENED = 0x80000000;
const INVALID_POLICY = 'The multisig keys or signing order do not match every Bitcoin input.';
const INVALID_KEY = 'Invalid BIP48 multisig account key.';
// PSBT_GLOBAL_PROPRIETARY (0xfc), identifier "bittool", subtype 1, no keydata.
export const BTC_MS_KEY = hexToBytes('07626974746f6f6c01');

export function multisigAccount(value) {
  check(typeof value === 'string' && /^(xpub|Zpub)[1-9A-HJ-NP-Za-km-z]{107}$/.test(value), 'POLICY', INVALID_KEY);
  try {
    const versions = value.startsWith('Zpub') ? { public: 0x02aa7ed3, private: 0x02aa7a99 } : undefined;
    const node = HDKey.fromExtendedKey(value, versions);
    if (!node.privateKey && node.depth === 4 && node.index === HARDENED + 2) {
      // Normalize Ownbit's optional SLIP-132 encoding before comparing to the local xpub.
      return new HDKey({ publicKey: node.publicKey, chainCode: node.chainCode, depth: node.depth,
        index: node.index, parentFingerprint: node.parentFingerprint });
    }
  } catch { /* Never include key material in an error. */ }
  fail('POLICY', INVALID_KEY);
}

function policyFields(request, tx) {
  const explicit = Object.hasOwn(request, 'btcMsXpubs') || Object.hasOwn(request, 'btcMsOrder');
  // Wire requests bind all policy fields to the PSBT bytes, including after
  // adding a missing parent. A second, out-of-band copy is never authoritative.
  check(!explicit || !request.transport, 'POLICY', INVALID_POLICY);
  let fields = explicit ? request : undefined;
  for (const [key, value] of tx.global.proprietary ?? []) {
    if (!equal(key.subarray(0, BTC_MS_KEY.length), BTC_MS_KEY)) continue;
    check(!fields && equal(key, BTC_MS_KEY) && value.length <= 4096, 'POLICY', INVALID_POLICY);
    fields = parseProtocolJSON(text(value), 4096);
    check(fields && Object.hasOwn(fields, 'btcMsXpubs') &&
      Object.keys(fields).every(k => k === 'btcMsXpubs' || k === 'btcMsOrder'), 'POLICY', INVALID_POLICY);
  }
  return fields;
}

function* searchPaths() {
  for (let index = 0; index < CHANGE_LOOKAHEAD; index++)
    for (const branch of [0, 1]) yield [branch, index];
}

function msPath(path) {
  if (path.length !== 6 || path[0] !== HARDENED + 48 || path[1] !== HARDENED ||
      path[2] !== HARDENED || path[3] !== HARDENED + 2 || path[4] > 1 || path[5] >= HARDENED) return;
  return path.slice(4);
}

function exactChild(node, index) {
  const child = node.deriveChild(index);
  check(child.index === index, 'POLICY', INVALID_POLICY);
  return child;
}

// Reconstruct the entire spending policy, not just our one key. The threshold
// comes from the script committed by every funding output. A policy is usable
// only for a homogeneous set of native P2WSH inputs, all from that same wallet.
export function verifiedMultisig(request, parsed) {
  const { tx, prevouts } = parsed;
  const fields = policyFields(request, tx);
  if (!fields) return;
  const { btcMsXpubs, btcMsOrder = 'multi' } = fields;
  check(Array.isArray(btcMsXpubs) && btcMsXpubs.length >= 2 && btcMsXpubs.length <= 16 &&
    ['multi', 'sortedmulti'].includes(btcMsOrder), 'POLICY', INVALID_POLICY);
  const nodes = btcMsXpubs.map(multisigAccount);
  check(new Set(nodes.map(n => bytesToHex(n.publicKey))).size === nodes.length, 'POLICY', 'Duplicate cosigner extended key.');
  const inputs = parsed.inputs.map(({inputIndex}) => tx.getInput(inputIndex));
  const threshold = getInputType(inputs[0]).last.m;
  check(threshold >= 1 && threshold <= nodes.length, 'POLICY', 'Invalid multisig threshold.');
  const branches = [0, 1].map(b => nodes.map(n => exactChild(n, b)));
  const payments = new Map();
  const derive = (branch, index) => {
    const path = ACCOUNT + '/' + branch + '/' + index;
    if (!payments.has(path)) {
      const keys = branches[branch].map(n => exactChild(n, index).publicKey);
      if (btcMsOrder === 'sortedmulti') keys.sort(compareBytes);
      const witness = p2ms(threshold, keys);
      const script = p2wsh(witness).script;
      payments.set(path, { path, keys, witness: witness.script, script });
    }
    return payments.get(path);
  };
  // The same bounded iterator covers all inputs and outputs. Stop on a hit,
  // remember earlier candidates and never put an unbounded hint in this map.
  const remaining = searchPaths(), scanned = new Map();
  function search(script) {
    const key = bytesToHex(script);
    while (!scanned.has(key)) {
      const next = remaining.next();
      if (next.done) break;
      const payment = derive(...next.value);
      scanned.set(bytesToHex(payment.script), payment);
    }
    return scanned.get(key);
  }
  const inputPaths = inputs.map((input, i) => {
    const type = getInputType(input);
    check(type.type === 'wsh-ms' && type.last.m === threshold && type.last.pubkeys.length === nodes.length,
      'POLICY', INVALID_POLICY);
    let candidate;
    for (const [pubkey, der] of input.bip32Derivation ?? []) {
      const location = msPath(der.path);
      check(location && (!candidate || candidate.path === ACCOUNT + '/' + location.join('/')), 'POLICY', INVALID_POLICY);
      candidate ??= derive(...location);
      check(candidate.keys.some(key => equal(key, pubkey)), 'POLICY', INVALID_POLICY);
    }
    candidate ??= search(prevouts[i].script);
    check(candidate && equal(candidate.witness, input.witnessScript) && equal(candidate.script, prevouts[i].script),
      'POLICY', INVALID_POLICY);
    return candidate.path;
  });

  function change() {
    const result = new Map();
    for (let i = 0; i < tx.outputsLength; i++) {
      const output = tx.getOutput(i);
      if (output.script.length !== 34 || output.script[0] !== 0 || output.script[1] !== 32) continue;
      let match;
      // One location per output. A forged path, pubkey or script cannot
      // classify the output or nominate a high index for another output.
      for (const [pub, der] of output.bip32Derivation ?? []) {
        const location = msPath(der.path);
        if (!location) continue;
        const candidate = derive(...location);
        if (equal(candidate.script, output.script) && candidate.keys.some(k => equal(k, pub))) match = candidate;
        break;
      }
      match ??= search(output.script);
      if (match) result.set(i, match.path);
    }
    return result;
  }
  return { inputPaths, xpubs: nodes.map(n => n.publicExtendedKey), threshold, order: btcMsOrder, change };
}

const profiles = { pkh: 'legacy', wpkh: 'native', sh: 'nested', tr: 'taproot' };
function singleScript(profile, pub) {
  switch (profile) {
    case 'legacy': return p2pkh(pub).script;
    case 'native': return p2wpkh(pub).script;
    case 'nested': return p2sh(p2wpkh(pub)).script;
    case 'taproot': return p2tr(pub.slice(1)).script;
  }
}

export function verifiedBitcoinChange(parsed, found) {
  if (parsed.multisig) return parsed.multisig.change();
  const result = new Map();
  // A transfer from a multisig to an individual cosigner is a payment.
  // Do not infer shared ownership from one of the keys in a script.
  const personal = found.filter(({targets}) => targets.some(t =>
    !parsed.inputs[t.inputIndex].scriptType.endsWith('-ms') && !t.leafHashes?.length));
  if (!personal.length) return result;
  const pending = new Map();
  for (const {index, data} of parsed.outputs) {
    if (data) continue;
    const output = parsed.tx.getOutput(index);
    const profile = profiles[OutScript.decode(output.script).type];
    if (!profile) continue;
    const script = bytesToHex(output.script);
    if (!pending.has(profile)) pending.set(profile, new Map());
    const group = pending.get(profile);
    if (!group.has(script)) group.set(script, []);
    group.get(script).push(index);
  }
  // Compare each derived script once against all outputs of the same type.
  // Repeated output scripts still account for every individual output.
  for (const [profile, group] of pending) {
    const origin = BITCOIN_PROFILES[profile];
    for (const {wallet, targets} of personal) {
      const index = wallet.publicIndex;
      const consider = (path, hint, expected) => {
        const key = derivePublicKeyAt(index, 'bitcoin', path);
        const pub = hexToBytes(key.publicKey, 33);
        if (hint && !equal(hint, profile === 'taproot' ? pub.slice(1) : pub)) return;
        const script = bytesToHex(singleScript(profile, pub));
        if (expected && script !== expected) return;
        for (const i of group.get(script) ?? []) result.set(i, path);
        group.delete(script);
      };
      for (const {path} of targets) if (path.startsWith(origin + '/')) consider(path);
      const prefix = origin.split('/').slice(1).map(v => HARDENED + Number(v.slice(0, -1)));
      for (const [script, indexes] of group) {
        for (const i of indexes) {
          const output = parsed.tx.getOutput(i);
          const hints = profile === 'taproot' ? output.tapBip32Derivation : output.bip32Derivation;
          for (const [pub, record] of hints ?? []) {
            const der = record.der ?? record;
            if (der.fingerprint.toString(16).padStart(8, '0') !== index.masterFingerprint.toLowerCase()) continue;
            const path = der.path;
            if (path.length !== 5 || !prefix.every((n, j) => path[j] === n) || path[3] > 1 || path[4] >= HARDENED) continue;
            consider(origin + '/' + path[3] + '/' + path[4], pub, script);
            break;
          }
          if (!group.has(script)) break;
        }
      }
      for (const [branch, child] of searchPaths()) {
        if (!group.size) break;
        consider(origin + '/' + branch + '/' + child);
      }
      if (!group.size) break;
    }
  }
  return result;
}
