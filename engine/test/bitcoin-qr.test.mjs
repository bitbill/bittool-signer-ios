import test from 'node:test';
import assert from 'node:assert/strict';
import { UR, UREncoder } from '@ngraveio/bc-ur';
import { CryptoPSBT } from '@keystonehq/bc-ur-registry';
import { RawTx, Transaction, p2wpkh } from '@scure/btc-signer';
import { RawPSBTV0, RawPSBTV2 } from '@scure/btc-signer/psbt.js';
import { HDKey } from '@scure/bip32';
import { mnemonicToSeedSync } from '@scure/bip39';
import { execute } from '../src/index.js';
import { encodeQR, decodeQR, validateRequestTransport } from '../protocols.js';

const mnemonic = 'abandon '.repeat(11) + 'about';
const root = HDKey.fromMasterSeed(mnemonicToSeedSync(mnemonic));
const pub = root.derive("m/84'/0'/0'/0/0").publicKey;
const witnessUtxo = { script: p2wpkh(pub).script, amount: 100000n };
const parent = new Transaction();
parent.addInput({ txid: new Uint8Array(32).fill(1), index: 0 });
parent.addOutput(witnessUtxo);
const raw = Buffer.from(parent.unsignedTx);
const parentUR = data => new UREncoder(UR.fromBuffer(data), 45).encodeWhole();
const call = (operation, args = {}) => execute({ operation, ...args });
const scan = frame => call('scanAdd', { frame });
const start = () => call('scanBegin', { allowPreviousTransaction: true });
const feed = frames => frames.map(scan).at(-1);
const encode = data => new CryptoPSBT(data).toUREncoder(90).encodeWhole();
function make({ version = 0, full = false, override = {}, multi = false } = {}) {
  const tx = new Transaction({ PSBTVersion: version });
  const input = { txid: parent.id, index: 0, witnessUtxo, ...override,
    bip32Derivation: [[pub, { fingerprint: root.fingerprint, path: [0x80000054, 0x80000000, 0x80000000, 0, 0] }]] };
  if (full) input.nonWitnessUtxo = raw;
  tx.addInput(input);
  if (multi) tx.addInput({ ...input, txid: new Uint8Array(32).fill(2) });
  tx.addOutput({ script: p2wpkh(root.derive("m/84'/0'/0'/0/1").publicKey).script, amount: 99000n });
  return Buffer.from(tx.toPSBT());
}
const publicIndex = call('derivePublicIndex', { mnemonic });
function sign(request) {
  const review = call('review', { request });
  const plan = call('resolveSigningPlan', { request, wallets: [{ localWalletId: 'test', publicIndex }] });
  assert.equal(plan.status, 'ready');
  assert.equal(plan.requestHash, review.requestHash);
  return call('signPlanTask', { request, plan, taskId: plan.tasks[0].id, mnemonic, riskAcknowledged: true });
}

test('Sparrow compact PSBT needs the exact parent before review and signing (v0/v2)', () => {
  for (const version of [0, 2]) {
    const compact = make({ version }), frames = encode(compact);
    const file = call('decodePayload', { payload: compact.toString('base64') });
    for (const { request } of [file, decodeQR({ frames })]) {
      assert.throws(() => call('review', { request }), e => e.code === 'PREVOUT');
    }
    start();
    const pending = feed(frames);
    assert.deepEqual(pending, { complete: false, progress: 0, previousTxid: parent.id });
    assert.deepEqual(feed(frames), pending);
    const parts = parentUR(raw);
    assert.ok(parts.length > 1);
    assert.equal(scan(parts[0]).complete, false);
    const { request } = feed(parts.slice(1));
    validateRequestTransport(request);
    assert.equal(request.transport.type, 'crypto-psbt');
    const full = make({ version, full: true });
    assert.equal(request.psbt, full.toString('base64'));
    const signed = sign(request);
    const fullFile = call('decodePayload', { payload: full.toString('base64') }).request;
    assert.equal(signed.psbt, sign(fullFile).psbt);
    assert.throws(() => validateRequestTransport({ ...request, psbt: file.request.psbt }));
    const output = call('encodeResponse', { request, result: signed });
    assert.equal(decodeQR(output).request.psbt, signed.psbt);
    start();
    assert.equal(feed(encode(full)).request.psbt, request.psbt);
  }
});

test('completion preserves unknown global, input and output fields and the transport', () => {
  for (const version of [0, 2]) {
    const codec = version === 0 ? RawPSBTV0 : RawPSBTV2;
    const maps = codec.decode(make({ version }));
    const unknown = [[{ type: 222, key: Uint8Array.of(9) }, Uint8Array.of(1, 2, 3)]];
    for (const map of [maps.global, maps.inputs[0], maps.outputs[0]]) map.unknown = unknown;
    const data = Buffer.from(codec.encode(maps));
    for (const frames of [[data.toString('base64')], [data.toString('hex')],
      encodeQR({ type: 'psbt', payload: data.toString('hex') }).frames]) {
      start();
      assert.equal(feed(frames).previousTxid, parent.id);
      const { request } = feed(parentUR(raw));
      validateRequestTransport(request);
      assert.equal(request.transport.type, decodeQR({ frames }).request.transport.type);
      const actual = codec.decode(Buffer.from(request.psbt, 'base64'));
      assert.deepEqual(actual.inputs[0].nonWitnessUtxo, RawTx.decode(raw));
      delete actual.inputs[0].nonWitnessUtxo;
      assert.deepEqual(Buffer.from(codec.encode(actual)), data);
    }
  }
});

test('raw previous transactions are only accepted in the dedicated second scan', () => {
  const rawHex = raw.toString('hex'), bbq = 'B$HT0100' + rawHex.toUpperCase();
  const frames = encodeQR({ type: 'bbqr-psbt', payload: make().toString('hex') }).frames;
  for (const parts of [parentUR(raw), [rawHex], [bbq]]) {
    start();
    assert.throws(() => feed(parts));
    assert.throws(() => decodeQR({ frames: parts }));
    start();
    assert.equal(feed(frames).previousTxid, parent.id);
    const { request } = feed(parts);
    assert.equal(request.transport.type, 'bbqr-psbt');
    assert.equal(request.psbt, make({ full: true }).toString('base64'));
    validateRequestTransport(request);
  }
  start();
  feed(frames);
  start();
  assert.throws(() => feed(parentUR(raw)));
  start();
  const multi = feed(encode(make({ multi: true })));
  assert.throws(() => call('review', { request: multi.request }), e => e.code === 'PREVOUT');
});

test('reject wrong parent id, output index, amount, script, mixed frames and malformed data', () => {
  for (const override of [{ txid: new Uint8Array(32).fill(7) }, { index: 1 },
    { witnessUtxo: { ...witnessUtxo, amount: 1n } },
    { witnessUtxo: { ...witnessUtxo, script: p2wpkh(root.publicKey).script } }]) {
    start();
    assert.ok(feed(encode(make({ override }))).previousTxid);
    assert.throws(() => feed(parentUR(raw)), /Cannot verify the previous transaction/);
  }
  start();
  feed(encode(make()));
  scan(parentUR(raw)[0]);
  assert.throws(() => scan(parentUR(Buffer.concat([raw, raw]))[1]), /Cannot verify/);
  start();
  feed(encode(make()));
  assert.throws(() => scan('0000'), /Cannot verify/);
});

test('a parent with witness data is matched by txid, not wtxid', () => {
  const data = Buffer.from(RawTx.encode({ ...RawTx.decode(raw), segwitFlag: true, witnesses: [[new Uint8Array([1])]] }));
  start();
  feed(encode(make()));
  const { request } = feed(parentUR(data));
  assert.ok(sign(request).psbt);
});

test('reframing preserves every signed byte and the UR or BBQr family, without signing again', () => {
  const request = decodeQR({ frames: encode(make({ full: true })) }).request;
  const { psbt } = sign(request);
  const bytes = Buffer.from(psbt, 'base64');
  for (const type of ['psbt-base64', 'psbt-hex', 'crypto-psbt', 'psbt', 'bbqr-psbt']) {
    const original = type.startsWith('psbt-') ? [bytes.toString(type.slice(5))] :
      encodeQR({ type, payload: psbt, encoding: 'base64', bbqrEncoding: 'H' }).frames;
    const before = original.slice();
    for (const fragmentLength of [90, 180]) {
      const result = call('reframePSBT', { frames: original, fragmentLength });
      assert.equal(result.type, type.startsWith('psbt-') ? 'crypto-psbt' : type);
      if (type === 'bbqr-psbt') assert.ok(result.frames.every(f => f.startsWith('B$HP')));
      assert.ok(result.frames.length > 1);
      assert.equal(result.payload.psbt_base64, psbt);
      assert.equal(decodeQR(result).request.psbt, psbt);
      assert.deepEqual(original, before);
    }
  }
  const frames = encode(bytes);
  assert.throws(() => call('reframePSBT', { frames: [psbt, ...frames], fragmentLength: 90 }));
  assert.throws(() => call('reframePSBT', { frames, fragmentLength: 42 }));
  assert.throws(() => call('reframePSBT', { frames: frames.slice(1), fragmentLength: 90 }));
  assert.throws(() => call('reframePSBT', { frames: parentUR(raw), fragmentLength: 90 }));
});
