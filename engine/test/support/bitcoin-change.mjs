// Public dummy keys only. Independent BIP32 paths and scripts for the signer tests.
import {HDKey} from '@scure/bip32';
import {mnemonicToSeedSync} from '@scure/bip39';
import {Transaction, p2ms, p2wsh, p2wpkh, p2sh, p2pkh, p2tr} from '@scure/btc-signer';
import {RawPSBTV0, RawPSBTV2} from '@scure/btc-signer/psbt.js';

export const mnemonic = 'abandon '.repeat(11) + 'about';
export const roots = ['', 'test-b', 'test-c', 'stranger'].map(p => HDKey.fromMasterSeed(mnemonicToSeedSync(mnemonic, p)));
export const origin = "m/48'/0'/0'/2'";
export const accounts = roots.map(k => k.derive(origin));
export const btcMsXpubs = accounts.slice(0, 3).map(n => n.publicExtendedKey);
const H = 0x80000000;
export function payment(branch, index, { threshold = 2, members = [0,1,2], sorted = false } = {}) {
  const pubs = members.map(i => accounts[i].deriveChild(branch).deriveChild(index).publicKey);
  if (sorted) pubs.sort(Buffer.compare);
  return p2wsh(p2ms(threshold, pubs));
}
export const hint = (branch, index, member = 0) => [[accounts[member].deriveChild(branch).deriveChild(index).publicKey,
  {fingerprint: roots[member].fingerprint, path: [H + 48, H, H, H + 2, branch, index]}]];
export function single(purpose, branch, index, owner = 0) {
  const node = roots[owner].derive("m/" + purpose + "'/0'/0'/" + branch + '/' + index);
  const pub = node.publicKey;
  const item = purpose === 44 ? p2pkh(pub) : purpose === 49 ? p2sh(p2wpkh(pub)) :
    purpose === 86 ? p2tr(pub.slice(1)) : p2wpkh(pub);
  const der = {fingerprint: roots[owner].fingerprint, path: [H + purpose, H, H, branch, index]};
  const hints = purpose === 86 ? { tapBip32Derivation: [[pub.slice(1), {hashes: [], der}]] } : { bip32Derivation: [[pub, der]] };
  return {script: item.script, address: item.address, hints};
}
export const incoming = (b, i, opts = {}) => {
  const {script, witnessScript} = payment(b, i, opts);
  return { script, witnessScript, bip32Derivation: opts.noHint ? undefined : hint(b, i) };
};
export const outgoing = (b, i, opts = {}) => ({script: payment(b, i, opts).script, amount: 20000n,
  ...(opts.hinted ? {bip32Derivation: hint(b, i)} : {})});
export const personalInput = () => {
  const item = single(84, 0, 0);
  return {script: item.script, ...item.hints};
};
export function psbt({inputs = [incoming(0, 3)], outputs = [outgoing(1, 1)], version = 0, metadata, compact = false} = {}) {
  const tx = new Transaction({PSBTVersion: version});
  const fee = 1000n;
  const total = outputs.reduce((n,o) => n + o.amount, fee);
  inputs.forEach(({script, ...extra}, i) => {
    const prev = new Transaction();
    prev.addInput({txid: new Uint8Array(32).fill(i + 1), index: 0});
    const witnessUtxo = {script, amount: i === 0 ? total - BigInt(inputs.length - 1) : 1n};
    prev.addOutput(witnessUtxo);
    tx.addInput({txid: prev.id, index: 0, witnessUtxo, ...extra,
      ...(compact ? {} : {nonWitnessUtxo: prev.unsignedTx})});
  });
  for (const out of outputs) tx.addOutput(out);
  const codec = version === 2 ? RawPSBTV2 : RawPSBTV0;
  const maps = codec.decode(tx.toPSBT());
  if (metadata !== undefined) maps.global.proprietary = [[Buffer.from('07626974746f6f6c01','hex'),
    Buffer.from(typeof metadata === 'string' ? metadata : JSON.stringify(metadata))]];
  return Buffer.from(codec.encode(maps)).toString('base64');
}
