import test from 'node:test';
import assert from 'node:assert/strict';
import {readFileSync} from 'node:fs';
import {RawPSBTV0, RawPSBTV2} from '@scure/btc-signer/psbt.js';
import {base58check} from '@scure/base';
import {sha256} from '@noble/hashes/sha2.js';
import {execute} from '../src/index.js';
import {parseBitcoin} from '../src/bitcoin.js';
import {CHANGE_LOOKAHEAD} from '../src/bitcoin-change.js';
import {decodePayload, encodeQR, decodeQR} from '../protocols.js';
import {mnemonic, accounts, btcMsXpubs, roots, origin, psbt, payment, incoming, outgoing, hint, personalInput, single} from './support/bitcoin-change.mjs';

const wallet = (passphrase = '') => ({ localWalletId: passphrase || 'a', publicIndex: execute({operation:'derivePublicIndex', mnemonic, passphrase}) });
const a = wallet(), b = wallet('test-b'), outsider = wallet('stranger');
const metadata = {btcMsXpubs};
const request = opts => ({chain:'bitcoin', psbt:psbt(opts)});
const resolve = (request, wallets = [a]) => execute({operation:'resolveSigningPlan', request, wallets});
const planFor = (request, wallets) => {
  const plan = resolve(request, wallets);
  assert.equal(plan.status, 'ready', plan.message);
  return plan;
};
const sign = (request, plan, options={}) => execute({operation:'signPlanTask', request, plan, mnemonic,
  taskId:plan.tasks[0].id, ...options});
const owned = plan => plan.review.fields.filter(f => f.label.endsWith(' ownership'));
const recipient = single(84,0,0,3);
const external = {script:recipient.script, amount:5000n};

test('Published Bitcoin change example matches the generated PSBT, ownership and first signature', () => {
  const vector = JSON.parse(readFileSync(new URL('../../docs/bitcoin-change-vector.json', import.meta.url)));
  const outputs = [external, outgoing(1,100000,{hinted:true}), outgoing(0,99)];
  assert.deepEqual(vector.btcMsXpubs, btcMsXpubs);
  assert.equal(vector.psbtBase64, psbt({metadata,outputs}));
  assert.equal(vector.psbtWithoutPolicy, psbt({outputs}));
  assert.equal(vector.input.address, payment(0,3).address);
  assert.deepEqual(vector.outputs.map(o=>o.address), [recipient.address,payment(1,100000).address,payment(0,99).address]);
  const req = decodePayload({payload:vector.psbtBase64}).request;
  const plan = planFor(req);
  assert.equal(plan.review.summary, vector.summary);
  const signed = sign(req,plan);
  assert.equal(Buffer.from(sha256(Buffer.from(signed.psbt,'base64'))).toString('hex'), vector.firstSignedPSBTSHA256);
});

test('BIP48 policy is optional. One cosigner, PSBT labels and personal outputs cannot prove group change', () => {
  const own = single(84, 0, 0);
  const req = request({outputs:[outgoing(1,1,{hinted:true}), {script:own.script, ...own.hints, amount:4000n}]});
  assert.equal(planFor(req).review.summary, 'Send 0.00024 BTC');
  const policy = {...req, btcMsXpubs};
  const p = planFor(policy);
  assert.equal(p.review.summary, 'Send 0.00004 BTC');
  assert.equal(p.review.display.counterparty, own.address);
  assert.match(owned(p)[0].value,/multi\(2\/3\).*\/1\/1/);
  assert.equal(resolve(policy,[outsider]).status,'noMatch');
  assert.throws(()=>sign(req,p),/changed/);
  assert.throws(()=>sign({...req,btcMsXpubs:btcMsXpubs.toReversed()},p),/changed/);
});

test('BIP48 input proof and change survive QR, file, multiple signers and signed PSBT v0/v2 round trips', () => {
  for (const version of [0,2]) {
    const base = request({version, metadata, inputs:[incoming(0, 43), incoming(1, 100000)],
      outputs:[outgoing(0, 99), outgoing(1, 100000, {hinted:true}), external]});
    const fromFile = decodePayload({payload:base.psbt}).request;
    const frames = encodeQR({type:'crypto-psbt', payload:base.psbt, encoding:'base64', fragmentLength:120}).frames;
    const qr = decodeQR({frames}).request;
    assert.equal(fromFile.psbt,qr.psbt);
    assert.equal(planFor(fromFile).review.display.counterparty,recipient.address);
    assert.equal(resolve({...fromFile,btcMsXpubs}).status,'invalid');
    const plan = planFor(qr,[a,b,outsider]);
    assert.equal(plan.review.summary,'Send 0.00005 BTC');
    assert.equal(owned(plan).length,2);
    assert.equal(plan.tasks.length,2);
    assert.deepEqual(plan.tasks[0].paths,[origin+'/0/43',origin+'/1/100000']);
    const first = sign(qr,plan);
    const second = sign(qr,plan,{taskId:plan.tasks[1].id,passphrase:'test-b',previousResult:first});
    const codec = version === 2 ? RawPSBTV2 : RawPSBTV0;
    const maps = codec.decode(Buffer.from(second.psbt,'base64'));
    assert.deepEqual(maps.global.proprietary,codec.decode(Buffer.from(qr.psbt,'base64')).global.proprietary);
    assert.ok(maps.inputs.every(input=>input.partialSig.length===2));
    assert.equal(parseBitcoin({chain:'bitcoin', psbt:second.psbt}).multisig.threshold,2);
  }
});

test('Unhinted BIP48 inputs and both output branches use 0 through 99, hints derive directly through 2^31-1', () => {
  assert.equal(CHANGE_LOOKAHEAD,100);
  const req = request({metadata, inputs:[incoming(1,99,{noHint:true})], outputs:[
    outgoing(0,0),outgoing(1,99),outgoing(0,99),outgoing(1,100),outgoing(0,100),outgoing(1,2147483647,{hinted:true})]});
  const plan=planFor(req);
  assert.equal(owned(plan).length,4);
  assert.equal(plan.review.summary,'Send 0.0004 BTC');
  assert.equal(plan.tasks[0].paths[0],origin+'/1/99');
  assert.equal(sign(req,plan).signedInputs,1);
  assert.equal(resolve(request({metadata,inputs:[incoming(0,100,{noHint:true})]})).status,'invalid');
});

test('Never trust the output path alone, a different key set, a different quorum or another script order', () => {
  const hints = {bip32Derivation:hint(1,1)};
  const outputs=[outgoing(1,1), {...outgoing(1,1,{threshold:1}),...hints},
    {...outgoing(1,1,{members:[0,1,3]}),...hints}, {...outgoing(1,1,{members:[1,0,2]}),...hints}];
  const p = planFor(request({metadata,outputs}));
  assert.equal(p.review.summary,'Send 0.0006 BTC');
  assert.deepEqual(owned(p).map(f=>f.label),['Output 1 ownership']);
  assert.equal(p.review.fields.filter(f=>/^Output [0-9]+$/.test(f.label)).length,4);
});

test('Malformed keys, malformed policy, shadowing and wrong input sets are refused before signing', () => {
  const normal = request({});
  for(const keys of [[],null,{},[btcMsXpubs[0]],btcMsXpubs.slice(0,2),btcMsXpubs.toReversed(),
    [...btcMsXpubs,...Array(14).fill(btcMsXpubs[0])],
    ...[btcMsXpubs[0],btcMsXpubs[2]+'a',accounts[3].publicExtendedKey,accounts[2].privateExtendedKey,
      roots[2].derive("m/48'/0'/0'/1'").publicExtendedKey,roots[2].derive("m/84'/0'/0'").publicExtendedKey].map(k=>[btcMsXpubs[0],btcMsXpubs[1],k])]) {
    assert.equal(resolve({...normal,btcMsXpubs:keys}).status,'invalid');
  }
  for (const data of [{}, {...metadata,btcMsOrder:'auto'}, {...metadata,threshold:1}, '{"btcMsXpubs":[],"btcMsXpubs":[]}']) {
    assert.equal(resolve(request({metadata:data})).status,'invalid');
  }
  const signedWrong = {...normal,btcMsXpubs:btcMsXpubs.toReversed()};
  assert.throws(()=>execute({operation:'sign',request:signedWrong,mnemonic}));
  for(const invalid of [incoming(1,1,{members:[0,1,3]}),incoming(0,2,{threshold:1}),personalInput(),
    {...incoming(1,1),bip32Derivation:hint(0,1)}]) {
    const req = request({metadata, inputs:[incoming(0,0),invalid]});
    assert.equal(resolve(req).status,'invalid');
    assert.throws(()=>execute({operation:'review',request:req}));
  }
});

test('Explicit sortedmulti sorts each child set. An Ownbit Zpub aliases its xpub', () => {
  const codec=base58check(sha256), raw=codec.decode(btcMsXpubs[0]);
  raw.set([2,170,126,211]);
  const zpub=codec.encode(raw);
  assert.match(zpub,/^Zpub/);
  const policy={btcMsXpubs:[zpub,...btcMsXpubs.slice(1)].reverse(),btcMsOrder:'sortedmulti'};
  const req=request({metadata:policy,inputs:[incoming(0,10,{sorted:true}),incoming(1,21,{sorted:true})],
    outputs:[outgoing(1,23,{sorted:true,hinted:true}),outgoing(0,1,{sorted:true,hinted:true})]});
  const plan=planFor(req);
  assert.equal(plan.review.summary,'Every output returns to your wallet');
  assert.equal(sign(req,plan).signedInputs,2);
  assert.equal(resolve({...request({}),btcMsXpubs:[zpub,btcMsXpubs[0],btcMsXpubs[1]]}).status,'invalid');
});

test('All personal profiles scan both branches, group identical scripts and handle PSBT derivations directly', () => {
  for (const purpose of [44,49,84,86]) {
    const outputs=[single(purpose,0,0),single(purpose,1,99),single(purpose,0,99),single(purpose,0,99),
      single(purpose,1,100),single(purpose,0,100),single(purpose,1,100000),single(purpose,0,2147483647)];
    const req=request({inputs:[personalInput()],outputs:outputs.map(({script,hints},i)=>({script,amount:1000n,...(i>=6?hints:{})}))});
    const plan=planFor(req);
    assert.equal(owned(plan).length,6);
    assert.equal(plan.review.summary,'Send 0.00002 BTC');
    assert.ok(owned(plan).some(f=>f.value.includes('/0/2147483647')));
  }
});

test('High fee concealed by multisig change requires acknowledgement on signing', () => {
  const base = request({metadata,outputs:[{...outgoing(1,0,{hinted:true}), amount:100000n},external]});
  const maps=RawPSBTV0.decode(Buffer.from(base.psbt,'base64'));
  maps.global.unsignedTx.outputs[1].amount=1000n;
  maps.global.unsignedTx.outputs[0].amount=93000n;
  const req={...base,psbt:Buffer.from(RawPSBTV0.encode(maps)).toString('base64')};
  assert.equal(parseBitcoin(req).review.riskLevel,'warning');
  const p=planFor(req);
  assert.equal(p.review.riskLevel,'high');
  assert.throws(()=>sign(req,p),/Confirm/);
  assert.equal(sign(req,p,{riskAcknowledged:true}).signedInputs,1);
});
