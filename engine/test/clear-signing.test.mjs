// Synthetic unsigned requests. No hosted ABI, RPC, mnemonic or chain state.
import test from 'node:test';
import assert from 'node:assert/strict';
import { Interface, AbiCoder, solidityPacked, getAddress, MaxUint256, ZeroAddress } from 'ethers';
import { base58 } from '@scure/base';
import { sha256 } from '@noble/hashes/sha2.js';
import { review } from '../src/index.js';
import { lookupContract } from '../src/known-contracts.js';
import { concat, short, toBase64, utf8 } from '../src/util.js';
import profiles from '../data/clear-signing.json' with { type:'json' };

const recipient = '0x'+'11'.repeat(20), other='0x'+'22'.repeat(20);
const usdc='0x833589fcd6edb6e08f4c7c32d4f71b54bda02913', weth='0x4200000000000000000000000000000000000006';
const router='0x2626664c2603336e57b271c5c0b26f421741e481', universal='0x6ff5693b99212da76ad316178a184ab56d299b43';
const permit2='0x000000000022d473030f116ddee9f6b43ac78ba3';
const encode = (signature, args) => new Interface(['function '+signature]).encodeFunctionData(signature.split('(')[0],args);
const abi = (types,args)=>AbiCoder.defaultAbiCoder().encode(types,args);
const v3 = (amount=100000000n, limit=30000000000000000n, asset=usdc) =>
  encode('exactInputSingle((address,address,uint24,address,uint256,uint256,uint160))',[[asset,weth,500,recipient,amount,limit,0]]);
const evm = (to,data,chainId=8453,value=0n) => review({chain:'evm',kind:'transaction',
  transaction:{type:2,chainId,gasLimit:220000,nonce:1,maxFeePerGas:3000000000,maxPriorityFeePerGas:1000000000,to,value:String(value),data}});
const row = (result,label,index=0) => result.display.intents[index].rows.find(r=>r.label===label);
const exec = (bytes,inputs)=>encode('execute(bytes,bytes[],uint256)',[bytes,inputs,1800000000]);
const multi = children=>encode('multicall(bytes[])',[children]);

test('deployment profiles resolve in the bundled identity library',()=>{
  for (const [net,list] of Object.entries(profiles)) {
    const [family,chain]=net.split(':');
    for (const address of Object.keys(list)) assert.ok(lookupContract(family,chain,address),net+' '+address);
  }
});
test('Base SwapRouter02: 100 USDC for at least 0.03 WETH, destination and bytes',()=>{
  const r=evm(router,v3());
  assert.equal(r.display.action,'Swap');
  assert.equal(r.decodeStatus,'fullyDecoded');
  assert.equal(r.riskLevel,'high');
  assert.deepEqual(row(r,'Input amount'),{label:'Input amount',raw:'100000000',value:'100',symbol:'USDC',asset:getAddress(usdc)});
  assert.equal(row(r,'Minimum output').value,'0.03');
  assert.equal(row(r,'Minimum output').symbol,'WETH');
  assert.equal(row(r,'Recipient').value,recipient);
  assert.ok(r.fields.some(f=>f.label==='Exact calldata' && f.value===v3()));
  assert.equal(r.requestHash,evm(router,v3()).requestHash);
  assert.notEqual(r.requestHash,evm(router,v3(2n)).requestHash);
});
test('selector, wrong chain, unlisted deployment, malformed encoding and unknown units',()=>{
  for(const r of [evm(other,v3()),evm(router,v3(),1),evm(router,v3(),10),evm(router,'0xdeadbeef')]){
    assert.equal(r.decodeStatus,'opaque');assert.equal(r.display.intents,undefined);
  }
  assert.throws(()=>evm(router,v3()+'00'),/trailing/);
  assert.throws(()=>evm(router,v3().slice(0,-64)),/trailing/);
  const r=evm(router,v3(MaxUint256,0n,other));
  assert.equal(r.decodeStatus,'partiallyDecoded');
  assert.equal(row(r,'Input amount').symbol,'raw units');
  assert.equal(row(r,'Input amount').value,String(MaxUint256));
  assert.ok(r.warnings.includes('No minimum output is set.'));
  assert.equal(row(evm(router,v3(0n)),'Input amount').value,'Router balance');
});
test('Ethereum V2 native exact input and BSC PancakeSwap exact output use different decimal scales',()=>{
  const a=evm('0x7a250d5630b4cf539739df2c5dacb4c659f2488d',encode('swapExactETHForTokens(uint256,address[],address,uint256)',
    [10250000,['0xc02aaa39b223fe8d0a0e5c4f27ead9083c756cc2','0xdac17f958d2ee523a2206206994597c13d831ec7'],recipient,1800000000]),1,10n**18n);
  assert.equal(row(a,'Minimum output').value,'10.25');
  assert.equal(row(a,'Input amount').symbol,'ETH');
  assert.equal(a.display.attached.value,'1');
  assert.ok(!a.warnings.some(w=>w.includes('also sends')));
  const b=evm('0x10ed43c718714eb63d5aa57b78b54704e256024e',encode('swapTokensForExactTokens(uint256,uint256,address[],address,uint256)',
    [10n**18n,2n*10n**18n,['0x55d398326f99059ff775485246999027b3197955','0xbb4cdb9cbd36b01bd1cbaebf2de08d9173bc095c'],other,1800000000]),56);
  assert.equal(row(b,'Maximum input').value,'2');
  assert.equal(row(b,'Maximum input').symbol,'USDT');
  assert.equal(row(b,'Output amount').symbol,'WBNB');
  assert.equal(row(b,'Output amount').value,'1');
});
test('Arbitrum V3 exact output reverses packed path, retains deadline',()=>{
  const packed=solidityPacked(['address','uint24','address'],['0x82af49447d8a07e3bd95bd0d56f35241523fbab1',500,'0xaf88d065e77c8cc2239327c5edb3a432268e5831']);
  const args=[packed,recipient,1800000000,10n**18n,3100000000n];
  const r=evm('0xe592427a0aece92de3edee1f18e0157c05861564',encode('exactOutput((bytes,address,uint256,uint256,uint256))',[args]),42161);
  assert.equal(row(r,'Maximum input').value,'3100');
  assert.equal(row(r,'Maximum input').symbol,'USDC');
  assert.equal(row(r,'Output amount').symbol,'WETH');
  assert.ok(row(r,'Deadline').value.endsWith('Z'));
});
test('Base Aerodrome checks path continuity and keeps route-specific factory',()=>{
  const aero='0xcf77a3ba9a5ca399b7c97c74d54e5b1beb874e43';
  const route=routes=>encode('swapExactTokensForTokens(uint256,uint256,(address,address,bool,address)[],address,uint256)',[1000000,20,routes,recipient,1800000000]);
  const hop=[usdc,weth,false,other];
  const r=evm(aero,route([hop]));
  assert.equal(row(r,'Input amount').value,'1');
  assert.ok(r.fields.some(f=>f.label==='Route'&&f.value.includes(other)));
  assert.throws(()=>evm(aero,route([hop,hop])),/Malformed/);
});
test('multicall includes opaque children, native attachment and bounded recursion',()=>{
  const r=evm(router,multi([v3(),'0xdeadbeef',encode('refundETH()',[])]),8453,10n**18n);
  assert.equal(r.decodeStatus,'partiallyDecoded');
  assert.equal(r.display.action,'Swap with other actions');
  assert.deepEqual(r.display.intents.map(i=>i.action),['Swap','Not decoded','Refund']);
  assert.equal(r.display.attached.value,'1');
  assert.throws(()=>evm(router,multi(Array(33).fill(v3()))));
  assert.throws(()=>evm(router,multi([multi([multi([multi([multi([v3()])])])])])),/deep/);
});
test('Universal Router: conditional subplan + sweep + unknown command stay visible',()=>{
  const leg=abi(['address','uint256','uint256','address[]','bool'],['0x'+'0'.repeat(39)+'2',1000000,2,[usdc,weth],true]);
  const sub=abi(['bytes','bytes[]'],['0x08',[leg]]);
  const sweep=abi(['address','address','uint256'],[weth,recipient,2]);
  const r=evm(universal,exec('0xa1047e',[sub,sweep,'0x1234']));
  assert.equal(r.decodeStatus,'partiallyDecoded');
  assert.deepEqual(r.display.intents.map(i=>i.action),['Swap','Sweep balance','Not decoded']);
  assert.ok(r.display.intents[0].conditional);
  assert.equal(row(r,'Recipient').value,getAddress(universal));
  assert.equal(row(r,'Payer').value,'Caller');
  assert.equal(row(r,'Recipient',1).value,recipient);
  assert.equal(evm(universal,exec('0x7e',['0x'])).decodeStatus,'opaque');
  assert.throws(()=>evm(universal,exec('0x0804',[leg])),/Malformed/);
});
test('Permit2 direct and batch, independent deadlines, unlimited and revoke',()=>{
  const max=(1n<<160n)-1n;
  const r=evm(permit2,encode('approve(address,address,uint160,uint48)',[usdc,other,max,0]));
  assert.equal(row(r,'Allowance').value,'Unlimited');
  assert.equal(row(r,'Spender').value,other);
  assert.equal(row(r,'Expiration (UTC)').value,'Immediately');
  assert.equal(r.riskLevel,'high');
  const permit=encode('permit(address,((address,uint160,uint48,uint48)[],address,uint256),bytes)',
    [recipient,[[[usdc,5000000,1800000000,3],[weth,0,1900000000,4]],other,1700000000],'0x12']);
  const b=evm(permit2,permit);
  assert.deepEqual(b.display.intents.map(i=>i.action),['Approve Spending','Revoke Approval']);
  assert.equal(row(b,'Allowance').value,'5');
  assert.equal(row(b,'Owner').value,recipient);
  assert.notEqual(row(b,'Expiration (UTC)').value,row(b,'Signature deadline').value);
  const lockdown=evm(permit2,encode('lockdown((address,address)[])',[[[usdc,other]]]));
  assert.equal(lockdown.display.action,'Revoke Approval');
});
test('registry allowances and standard approvals do not turn into swaps',()=>{
  for(const [chain,token] of [[1,'0xa0b86991c6218b36c1d19d4a2e9eb0ce3606eb48'],[8453,usdc],[42161,'0xaf88d065e77c8cc2239327c5edb3a432268e5831'],[56,'0x55d398326f99059ff775485246999027b3197955']]){
    const r=evm(token,encode('approve(address,uint256)',[permit2,MaxUint256]),chain);
    assert.equal(r.display.action,'Approve Spending');
    assert.equal(r.display.amount,'Unlimited');
    for (const method of ['increaseAllowance','decreaseAllowance']) {
      const change=evm(token,encode(method+'(address,uint256)',[other,1000000]),chain);
      assert.equal(change.decodeStatus,'partiallyDecoded');
      assert.equal(row(change,'Spender').value,other);
    }
  }
  const zero='0x'+'00'.repeat(32);
  const r=evm(usdc,encode('permit(address,address,uint256,uint256,uint8,bytes32,bytes32)',[recipient,other,1000000,1800000000,27,zero,zero]));
  assert.equal(row(r,'Owner').value,recipient);
  assert.equal(row(r,'Allowance').value,'1');
});
test('Safe CALL keeps intent, DELEGATECALL must not apply router semantics',()=>{
  const safe=op=>evm(other,encode('execTransaction(address,uint256,bytes,uint8,uint256,uint256,uint256,address,address,bytes)',
    [router,0,v3(),op,0,0,0,ZeroAddress,ZeroAddress,'0x']));
  assert.equal(row(safe(0),'Minimum output').value,'0.03');
  assert.equal(safe(1).display.intents,undefined);
});

const varint=n=>{n=BigInt(n);const buf=[];do{buf.push(Number(n&127n));n>>=7n;if(n)buf[buf.length-1]|=128;}while(n);return Uint8Array.from(buf);};
const pbN=(key,n)=>concat(varint(key*8),varint(n));
const pbB=(key,value)=>concat(varint(key*8+2),varint(value.length),value);
const bytes=s=>Buffer.from(s.slice(2),'hex');
const tronBytes=address=>base58.decode(address).slice(0,21);
const tronEVM=addr=>'0x'+Buffer.from(tronBytes(addr).slice(1)).toString('hex');
function tron(to,data,amount=0) {
  const value=concat(pbB(1,new Uint8Array(21).fill(0x41)),pbB(2,tronBytes(to)),...(amount?[pbN(3,amount)]:[]),pbB(4,bytes(data)));
  const contract=concat(pbN(1,31),pbB(2,concat(pbB(1,utf8('type.googleapis.com/protocol.TriggerSmartContract')),pbB(2,value))));
  const raw=concat(pbB(1,Uint8Array.of(0,1)),pbB(4,new Uint8Array(8)),pbN(8,1800000060000),pbB(11,contract),pbN(14,1800000000000),pbN(18,100000000));
  return review({chain:'tron',kind:'transaction',transaction:{raw_data_hex:Buffer.from(raw).toString('hex')}});
}
const tusdt='TR7NHqjeKQxGTCi8q8ZY4pL8otSzgjLj6t',wtrx='TNUC9Qb1rRpS5CbWLmNMxXBjyFoydXjWFR';
const sun='TNJVzGqKBWkJxJB5XYSqGAwUTV15U24pPq', sun3='TQAvWQpT9H916GckwWDJNhYZvQMkuRL7PN';
test('SunSwap v2, v3 and Universal Router preserve Base58, attached TRX and energy limit',()=>{
  const route=[tronEVM(tusdt),tronEVM(wtrx)];
  const data=encode('swapExactTokensForTokens(uint256,uint256,address[],address,uint256)',[1000000,2000000,route,recipient,1800000000]);
  const leg=abi(['address','uint256','uint256','address[]','bool'],[recipient,1000000,2000000,route,true]);
  const v3=encode('exactInputSingle((address,address,uint24,address,uint256,uint256,uint256,uint160))',[[...route,500,recipient,1800000000,1000000,2000000,0]]);
  for(const r of [tron(sun,data,3000000),tron(sun3,v3,3000000),tron('TQqgNg13s2DjvXhW1ky4v6TsR8wZGvb7Y4',exec('0x08',[leg]),3000000)]){
    assert.equal(r.decodeStatus,'partiallyDecoded');
    assert.equal(row(r,'Input amount').asset,tusdt);
    assert.equal(row(r,'Minimum output').value,'2');
    assert.equal(row(r,'Minimum output').asset,wtrx);
    assert.equal(r.display.attached.value,'3');
    assert.equal(r.display.attached.symbol,'TRX');
    assert.match(row(r,'Recipient').value,/^T/);
    assert.match(r.display.fee,/100/);
  }
  assert.equal(tron(tusdt,data).decodeStatus,'opaque');
  const p=tron('TTJxU3P8rHycAyFY4kVtGNfmnMH4ezcuM9',encode('approve(address,address,uint160,uint48)',[route[0],tronEVM(sun),1230000,1800000000]));
  assert.equal(row(p,'Spender').value,sun);
  assert.equal(row(p,'Allowance').value,'1.23');
});
test('JustLend distinguishes receipts, underlying, attached TRX, full repayment and beneficiary',()=>{
  const market='TXJgMdjVX5dKiQaUi9QobwNxtSQaFqccvd',jtrx='TE2RzoSV3wFK99w6J9UnnZ4vLfXYoxvRwP';
  const shares=tron(market,encode('redeem(uint256)',[100000000]));
  assert.equal(row(shares,'Input amount').value,'1');
  assert.equal(row(shares,'Input amount').symbol,'jUSDT');
  for (const [fn,action] of [['mint','Deposit'],['borrow','Borrow'],['redeemUnderlying','Withdraw']]){
    const r=tron(market,encode(fn+'(uint256)',[123450000]));
    assert.equal(r.display.action,action);
    assert.equal(row(r,'Amount').value,'123.45');
    assert.equal(row(r,'Amount').symbol,'USDT');
  }
  assert.equal(row(tron(market,encode('repayBorrow(uint256)',[MaxUint256])),'Amount').value,'Full debt');
  const r=tron(jtrx,encode('repayBorrowBehalf(address)',[recipient]),2500000);
  assert.equal(row(r,'Amount').value,'2.5');
  assert.match(row(r,'Account').value,/^T/);
  assert.equal(row(tron(jtrx,encode('mint()',[]),2000000),'Amount').value,'2');
  const self=encode('repayBorrow(uint256)',[2500000]);
  const paid=tron(jtrx,self,2500000);
  assert.equal(row(paid,'Amount').value,'2.5');
  assert.equal(paid.display.attached.label,'From attached value');
  assert.equal(tron(jtrx,self,2499999).decodeStatus,'opaque');
  assert.equal(tron(jtrx,encode('repayBorrow()',[]),2500000).decodeStatus,'opaque');
});

const TOKEN='TokenkegQfeZyiNwAJbNbGKPFXCWuBvf9Ss623VQ5DA';
const T22='TokenzQdBNbLqP5VEhdkAS6EPFLC1PHnBqCXEpPxuEb';
const JUP='JUP6LkbZbjS1jKKwapdHNy74zcZ3tLUZoi5QNyVTaV4';
const CPMM='CPMMoo8L3F4NbTegBCKVNunggL7H1ZpdTHKxQB5qKP1C';
const CLMM='CAMMCzo5YL8w4VFF8KVHrK22GGUsp5VTaW7grrKgrWqK';
const AMM='675kPX9MHTjS2zt1qfr1NYHuzeLXfQM9H24wFSUt1Mp8';
const ORCA='whirLbMiicVdio4qvUfM5KAg6Ct8VwpYzGff3uctyCc';
const USDC='EPjFWdd5AufqSSqeM2qN1xzybapC8G4wEGGkZwyTDt1v',WSOL='So11111111111111111111111111111111111111112';
const key=n=>base58.encode(new Uint8Array(32).fill(n)),payer=key(42);
const u64=n=>{const b=Buffer.alloc(8);b.writeBigUInt64LE(BigInt(n));return b;};
const u8=(...arr)=>Uint8Array.from(arr);
const anchor=(name,...parts)=>concat(sha256(utf8('global:'+name)).slice(0,8),...parts);
function sol(...ixs){
  const programs=[...new Set(ixs.map(x=>x[0]))];
  const keys=[...new Set([payer,...ixs.flatMap(x=>x[1]).filter(a=>!programs.includes(a)),...programs])];
  const at=x=>keys.indexOf(x);
  const message=concat(u8(1,0,programs.length),short(keys.length),...keys.map(k=>base58.decode(k)),new Uint8Array(32).fill(5),short(ixs.length),
    ...ixs.flatMap(([p,a,d])=>[u8(at(p)),short(a.length),u8(...a.map(at)),short(d.length),d]));
  return review({chain:'solana',kind:'transaction',message:toBase64(message)});
}
const cp=[payer,key(2),key(3),key(4),key(5),key(6),key(7),key(8),TOKEN,TOKEN,USDC,WSOL,key(9)];
const cpix=[CPMM,cp,anchor('swap_base_input',u64(3000000),u64(1500000000))];
test('Raydium exact input vs output, AMM v4 fixed output and CLMM v2',()=>{
  const r=sol(cpix);
  assert.equal(r.display.action,'Swap');
  assert.equal(r.riskLevel,'high');
  assert.equal(r.decodeStatus,'partiallyDecoded');
  assert.equal(row(r,'Input amount').value,'3');
  assert.equal(row(r,'Minimum output').value,'1.5');
  const q=sol([CPMM,cp,anchor('swap_base_output',u64(3000000),u64(1500000000))]);
  assert.equal(row(q,'Maximum input').value,'3');
  assert.equal(row(q,'Output amount').value,'1.5');
  const m=sol([AMM,[TOKEN,key(3),key(4),key(5),key(6),key(7),key(8),payer],concat(u8(17),u64(20),u64(10))]);
  assert.equal(row(m,'Maximum input').value,'20');
  assert.equal(row(m,'Output amount').symbol,'raw units');
  const cl=sol([CLMM,[payer,...Array.from({length:7},(_,i)=>key(i+1)),TOKEN,T22,key(9),USDC,WSOL,key(10)],anchor('swap_v2',u64(3000000),u64(0),new Uint8Array(16),u8(1))]);
  assert.equal(row(cl,'Input amount').value,'3');
  assert.ok(cl.warnings.includes('No minimum output is set.'));
});
test('Orca v2 direction and account roles',()=>{
  const a=[TOKEN,TOKEN,key(1),payer,key(2),USDC,WSOL,...Array.from({length:8},(_,i)=>key(i+3))];
  const r=sol([ORCA,a,anchor('swap_v2',u64(2000000),u64(1000000000),new Uint8Array(16),u8(0,0,0))]);
  assert.equal(row(r,'Maximum input').symbol,'WSOL');
  assert.equal(row(r,'Output amount').value,'2');
  assert.equal(row(r,'Destination token account').value,a[7]);
});
test('Jupiter route v1 and shared/v2 quotes never claim guaranteed settlement',()=>{
  const plan=u8(1,0,0,0,7,100,0,1);
  const legacy=sol([JUP,[TOKEN,payer,key(1),key(2),JUP,WSOL,key(3),key(4),JUP],anchor('route',plan,u64(3000000),u64(2000000000),u8(50,0,0))]);
  assert.equal(row(legacy,'Input amount').symbol,'raw units');
  assert.equal(row(legacy,'Quoted output').value,'2');
  assert.equal(row(legacy,'Minimum output'),undefined);
  const a=[key(1),payer,key(2),key(3),key(4),key(5),USDC,WSOL,TOKEN,TOKEN,key(6),JUP];
  const r=sol([JUP,a,anchor('shared_accounts_route_v2',u8(0),u64(3000000),u64(2000000000),u8(50,0,10,0,2,0,1,0,0,0,7,16,39,0,1))]);
  assert.equal(row(r,'Input amount').value,'3');
  assert.equal(row(r,'Slippage').value,'50 bps');
  assert.equal(row(r,'Destination token account').value,key(5));
  const out=sol([JUP,[payer,key(1),key(2),USDC,WSOL,TOKEN,TOKEN,JUP,key(6),JUP],anchor('exact_out_route_v2',u64(2000000000),u64(3000000),u8(50,0,10,0,2,0,1,0,0,0,7,16,39,0,1))]);
  assert.equal(row(out,'Quoted input').value,'3');
  assert.equal(row(out,'Output amount').value,'2');
});
test('wrong program, authority, token program, trailing bytes, invalid layout stay opaque',()=>{
  const wrong=[...cp];wrong[0]=key(90);
  const badToken=[...cp];badToken[8]=key(91);
  for(const ix of [[key(77),cp,cpix[2]],[CPMM,wrong,cpix[2]],[CPMM,badToken,cpix[2]],[CPMM,cp,concat(cpix[2],u8(0))],[CPMM,cp,cpix[2].slice(0,-1)],[AMM,[],u8(9)]]){
    const r=sol(ix);
    assert.equal(r.decodeStatus,'opaque');assert.equal(r.display.intents,undefined);
  }
});
test('Solana companion instructions cannot hide amounts, controls or unknown effects',()=>{
  const send=['11111111111111111111111111111111',[payer,key(19)],concat(u8(2,0,0,0),u64(1))];
  const mixed=sol(send,cpix);
  assert.equal(mixed.display.action,'Swap with other actions');
  assert.equal(mixed.display.amount,undefined);
  assert.deepEqual(mixed.display.intents.map(i=>i.action),['Transfer','Swap']);
  assert.equal(row(mixed,'Amount').value,'0.000000001');
  const grant=[TOKEN,[key(5),key(17),payer],concat(u8(4),u64(1000))];
  assert.match(sol(cpix,grant).display.headline,/permissions/);
  assert.match(sol(cpix,[key(99),[key(2)],u8(2)]).display.headline,/undecoded/);
});

test('1inch V6 shows only fixed constraints, executor remains undecoded, partial fills stay opaque',()=>{
  const one='0x111111125421ca6dc452d289314280a0f8842a65';
  const call=flags=>encode('swap(address,(address,address,address,address,uint256,uint256,uint256),bytes)',
    [other,[usdc,weth,other,recipient,3000000,2000000000000n,flags],'0x1234']);
  assert.equal(call(0).slice(0,10),'0x07ed2379');
  const r=evm(one,call(0));
  assert.equal(r.decodeStatus,'partiallyDecoded');
  assert.equal(r.riskLevel,'high');
  assert.deepEqual(r.display.intents.map(i=>i.action),['Swap','Not decoded']);
  assert.equal(row(r,'Input recipient').value,other);
  assert.equal(row(r,'Minimum output').value,'0.000002');
  assert.equal(row(r,'Recipient').value,recipient);
  assert.equal(row(r,'Executor',1).value,other);
  for(const d of [call(1),call(16),call(0)+'deadbeef']) assert.equal(evm(one,d).decodeStatus,'opaque');
});
test('Universal router: already funded pair, wrap, unwrap, embedded Permit2 and transfer',()=>{
  const leg=abi(['address','uint256','uint256','address[]','bool'],[recipient,0,1000,[usdc,weth],false]);
  const permit=abi(['((address,uint160,uint48,uint48),address,uint256)','bytes'],[[[usdc,12000000,1800000000,7],other,1750000000],'0x1234']);
  const pay=abi(['address','address','uint160'],[usdc,recipient,5000000]);
  const wrap=abi(['address','uint256'],[recipient,10n**18n]);
  const r=evm(universal,exec('0x0a02080b0c',[permit,pay,leg,wrap,wrap]));
  assert.deepEqual(r.display.intents.map(x=>x.action),['Approve Spending','Transfer','Swap','Wrap','Unwrap']);
  assert.equal(row(r,'Allowance').value,'12');
  assert.equal(row(r,'Spender').value,other);
  assert.equal(row(r,'Input amount',2).value,'Prepaid input');
  assert.equal(row(r,'Minimum output',4).symbol,'ETH');
});
test('SPL and Token-2022 approvals show delegate, allowance and known mint without guessing units',()=>{
  const delegate=key(17);
  const checked=sol([TOKEN,[key(5),USDC,delegate,payer],concat(u8(13),u64(88000000),u8(6))]);
  assert.equal(row(checked,'Allowance').symbol,'USDC');
  assert.equal(row(checked,'Allowance').value,'88');
  assert.equal(row(checked,'Delegate').value,delegate);
  const raw=sol([T22,[key(5),delegate,payer],concat(u8(4),u64(9007199254740993n))]);
  assert.equal(row(raw,'Allowance').value,'9007199254740993');
  assert.equal(row(raw,'Allowance').symbol,'raw units');
  const mixed=sol(cpix,[TOKEN,[key(5),delegate,payer],concat(u8(4),u64(1000))]);
  assert.deepEqual(mixed.display.intents.map(i=>i.action),['Swap','Approve delegate']);
  assert.equal(row(mixed,'Delegate',1).value,delegate);
});
test('Solana v0 leaves lookup-table destination and mint unverified, rejects read-only sources',()=>{
  const keys=[...new Set(cp.filter((_,i)=>![5,11].includes(i))),CPMM];
  const at=(k,i)=>i===5?keys.length:i===11?keys.length+1:keys.indexOf(k);
  const make=readonly=>review({chain:'solana',kind:'transaction',message:toBase64(concat(
    u8(128,1,0,readonly),short(keys.length),...keys.map(k=>base58.decode(k)),new Uint8Array(32).fill(5),
    u8(1,keys.indexOf(CPMM),cp.length,...cp.map(at)),short(cpix[2].length),cpix[2],
    u8(1),base58.decode(key(80)),u8(1,5,1,8)
  ))});
  const r=make(1);
  assert.equal(r.decodeStatus,'partiallyDecoded');
  assert.equal(row(r,'Destination token account').value,'Not decoded');
  assert.equal(row(r,'Minimum output').symbol,'raw units');
  assert.equal(row(r,'Minimum output').asset,undefined);
  assert.ok(r.warnings.includes('Final recipient unverified'));
  assert.equal(make(keys.length-1).decodeStatus,'opaque');
});
