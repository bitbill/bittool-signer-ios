// Protocol parsers are selected by the exact network AND deployment. The
// general known-contract directory is intentionally not an ABI allowlist.
import { AbiCoder, Interface } from 'ethers/abi';
import { getAddress } from 'ethers/address';
import profiles from '../data/clear-signing.json' with { type: 'json' };
import { check, fail, field } from './util.js';
import { quantity, tokenQuantity, intentFields, INCOMPLETE, NO_MINIMUM, BOUNDS } from './intent.js';
import { lookupToken } from './token-registry.js';

const ZERO = '0x' + '0'.repeat(40);
const CALLER = ZERO.slice(0, -1) + '1', ROUTER = ZERO.slice(0, -1) + '2';
const BALANCE = 1n << 255n;
const MAX160 = (1n << 160n) - 1n;
const MAX256 = (1n << 256n) - 1n;
const MARKETS = {
  jTRX: null, jUSDT: 'TR7NHqjeKQxGTCi8q8ZY4pL8otSzgjLj6t',
  jBTC: 'TN3W4H6rK2ce4vX9YnFQHwKENnHjoxb3m9', jUSDD: 'TXDk8mbtRbXeYuMNS83CfKPaYYT8XWv9Hz'
};
const coder = AbiCoder.defaultAbiCoder();
const PERMIT = '(address,uint160,uint48,uint48)';
const SINGLE = '(' + PERMIT + ',address,uint256)';
const BATCH = '(' + PERMIT + '[],address,uint256)';
const MULTI = ['multicall(bytes[])', 'multicall(uint256,bytes[])', 'multicall(bytes32,bytes[])'];
const PAYMENTS = ['unwrapWETH9(uint256,address)', 'sweepToken(address,uint256,address)', 'refundETH()'];
const v3 = deadline => ['Input','Output'].flatMap(side => [
  'exact' + side + 'Single((address,address,uint24,address,' + deadline + 'uint256,uint256,uint160))',
  'exact' + side + '((bytes,address,' + deadline + 'uint256,uint256))'
]);
const v2 = route => ['swapExactTokensForTokens','swapExactETHForTokens','swapExactTokensForETH'].flatMap(name => {
  const args = '(' + (name.includes('ExactETH') ? '' : 'uint256,') + 'uint256,' + route + '[],address,uint256)';
  return [name + args, name + 'SupportingFeeOnTransferTokens' + args];
});
const universal = ['execute(bytes,bytes[])','execute(bytes,bytes[],uint256)'];
const methods = {
  v2: [...v2('address'), 'swapTokensForExactTokens(uint256,uint256,address[],address,uint256)',
    'swapETHForExactTokens(uint256,address[],address,uint256)', 'swapTokensForExactETH(uint256,uint256,address[],address,uint256)'],
  aero: v2('(address,address,bool,address)'),
  v3: [...v3('uint256,'), MULTI[0], ...PAYMENTS],
  router02: [...v3(''), ...MULTI, ...PAYMENTS, 'wrapETH(uint256)', 'unwrapWETH9(uint256)', 'sweepToken(address,uint256)',
    'swapExactTokensForTokens(uint256,uint256,address[],address)', 'swapTokensForExactTokens(uint256,uint256,address[],address)'],
  universal,
  oneInch6: ['swap(address,(address,address,address,address,uint256,uint256,uint256),bytes)'],
  permit2: ['approve(address,address,uint160,uint48)', 'permit(address,' + SINGLE + ',bytes)',
    'permit(address,' + BATCH + ',bytes)', 'transferFrom(address,address,uint160,address)', 'lockdown((address,address)[])'],
  erc20: ['increaseAllowance(address,uint256)','decreaseAllowance(address,uint256)',
    'permit(address,address,uint256,uint256,uint8,bytes32,bytes32)'],
  lending: ['mint(uint256)','borrow(uint256)','redeem(uint256)','redeemUnderlying(uint256)',
    'repayBorrow(uint256)','repayBorrowBehalf(address,uint256)'],
  trx: ['mint()', 'borrow(uint256)','redeem(uint256)','redeemUnderlying(uint256)',
    'repayBorrow(uint256)', 'repayBorrowBehalf(address)']
};
const interfaces = new Map();
function parse(profile, data) {
  if (!interfaces.has(profile)) interfaces.set(profile, new Interface(methods[profile].map(x => 'function ' + x)));
  const abi = interfaces.get(profile);
  const fn = abi.getFunction(data.slice(0, 10));
  if (!fn) return;
  try {
    const args = abi.decodeFunctionData(fn, data);
    if (abi.encodeFunctionData(fn, args).toLowerCase() !== data.toLowerCase()) throw Error();
    return { name: fn.name, signature: fn.format(), args };
  } catch { fail('CALLDATA', 'Contract call uses a non-canonical or trailing encoding.'); }
}

function unpack(types, data) {
  try {
    const args = coder.decode(types, data);
    if (coder.encode(types, args).toLowerCase() === data.toLowerCase()) return args;
  } catch { /* do not guess the layout of an unsupported command */ }
}

function pathV3(packed, reverse) {
  check(/^0x[0-9a-f]{40}(?:[0-9a-f]{46}){1,16}$/i.test(packed), 'CALLDATA', 'Malformed contract call.');
  const path = [];
  for (let i = 2; i < packed.length; i += 46) path.push(getAddress('0x' + packed.slice(i, i + 40)));
  return reverse ? path.reverse() : path;
}

function timestamp(label, n) {
  if (n === 0n && label === 'Expiration (UTC)') return {label,value:'Immediately',valueKey:true};
  // Do not round an unrepresentable uint256 to a JS number.
  return field(label, n <= 253402300799n ? new Date(Number(n) * 1000).toISOString() : n);
}

export function decodeProtocol(contract, data, value, depth, context) {
  const tron = context.chainFamily === 'tron';
  const family = tron ? 'tron' : 'evm', chain = tron ? '' : String(context.chainId ?? '');
  const network = profiles[family + ':' + chain];
  if (!network || data.length < 10 || context.delegate) return;
  const fmt = context.formatAddress ?? (x => x);
  const target = fmt(contract);
  const profile = network[tron ? target : target.toLowerCase()] ??
    (lookupToken(family, chain, target) ? 'erc20' : undefined);
  if (!profile) return;
  const iface = profile === 'jTRX' ? 'trx' : Object.hasOwn(MARKETS, profile) ? 'lending' : profile;
  let root;
  try { root = parse(iface, data); }
  catch (e) {
    // Some aggregators append affiliate data. Leave unfamiliar encodings
    // opaque rather than stripping bytes that are part of the request.
    if (iface === 'oneInch6' && e.code === 'CALLDATA') return;
    throw e;
  }
  if (!root) return;
  // jTRX self-repayment binds the same sun amount twice. Never present
  // a single repayment amount if calldata and the attached TRX disagree.
  if (iface === 'trx' && root.name === 'repayBorrow' && (root.args[0] !== value || value === MAX256)) return;
  // Partial fills use a proportional limit, not an absolute minimum. A suffix,
  // unknown flag or a different V6 entry point gets no such amount claim.
  if (iface === 'oneInch6' && (root.args[1][6] & ~6n) !== 0n) return;

  const intents = [], warnings = new Set(), details = [];
  const symbol = tron ? 'TRX' : context.network?.symbol;
  const native = (label, amount, special) => quantity(label, amount, null, symbol, tron ? 6 : 18, special);
  const token = (label, amount, address, special) => tokenQuantity(label, amount, family, chain, address, special);
  const qty = (label, amount, address, special) => address == null ? native(label, amount, special) : token(label, amount, fmt(address), special);
  let usesValue = false, partial = false, unknown = false, steps = 0, grants = false, moves = false;
  const incomplete = () => { partial = true; warnings.add(INCOMPLETE); };
  function tick(level) {
    check(level < 5 && ++steps <= 32, 'LIMIT', 'Nested calls are too deep.');
  }
  function add(action, ...rows) {
    check(intents.length < 32, 'LIMIT', 'Nested calls are too deep.');
    rows = rows.filter(Boolean);
    if (rows.some(row => row.symbol === 'raw units')) incomplete();
    intents.push({ action, rows });
  }
  function unsupported(method) {
    unknown = true; incomplete();
    add('Not decoded', field('Method', method));
    warnings.add('HIGH RISK: This contract method is not decoded. The contract may move assets or change permissions.');
  }
  function recipient(address, mapped = false) {
    if (mapped && address === CALLER) return { label: 'Recipient', value: 'Caller', valueKey: true };
    if ((mapped && address === ROUTER) || (iface === 'v3' && address === ZERO)) {
      warnings.add('Final recipient unverified');
      incomplete();
      return field('Recipient', target);
    }
    if (address === ZERO || fmt(address) === target) { incomplete(); warnings.add('Final recipient unverified'); }
    return field('Recipient', fmt(address));
  }
  function swap(path, exactOut, first, bound, to, extras = [], balance = false) {
    check(path.length >= 2 && path.length <= 17, 'CALLDATA', 'Malformed contract call.');
    const input = exactOut ? bound : first, output = exactOut ? first : bound;
    if (!exactOut && output === 0n) warnings.add(NO_MINIMUM);
    if (balance) incomplete();
    if (path[0] == null) usesValue = true;
    if (!extras.some(row => row?.label === 'Payer')) extras.push(balance ? field('Payer',target) : {label:'Payer',value:'Caller',valueKey:true});
    moves = true;
    add('Swap', qty(exactOut ? 'Maximum input' : 'Input amount', input, path[0], balance === 'prepaid' ? 'Prepaid input' : balance ? 'Router balance' : undefined),
      qty(exactOut ? 'Output amount' : 'Minimum output', output, path.at(-1)), to, ...extras);
    details.push(field('Route', path.map(x => x == null ? symbol : fmt(x)).join(' → ')));
  }
  function approval(address, spender, amount, extra = [], unlimited = MAX160, action) {
    grants = true;
    const max = amount === unlimited;
    if (max) warnings.add('UNLIMITED spending approval.');
    add(action ?? (amount === 0n ? 'Revoke Approval' : 'Approve Spending'),
      qty('Allowance', amount, address, max ? 'Unlimited' : undefined), field('Spender', fmt(spender)), ...extra);
  }
  function permit(owner, permitData, batch) {
    const [tokens, spender, deadline] = permitData;
    const list = batch ? tokens : [tokens];
    check(list.length > 0 && list.length <= 32, 'CALLDATA', 'Malformed contract call.');
    for (const [address, amount, expiry, nonce] of list) {
      approval(address, spender, amount, [owner && field('Owner', fmt(owner)), timestamp('Expiration (UTC)', expiry),
        timestamp('Signature deadline', deadline), field('Nonce', nonce)]);
    }
  }

  // Universal Router: never skip a command, including allowed-to-fail commands.
  // Unknown command inputs remain in the original calldata. A partially decoded
  // plan must not turn a known leg into a promise about the final recipient.
  function commands(bytes, inputs, level) {
    const count = (bytes.length - 2) / 2;
    check(count > 0 && count === inputs.length && count <= 32, 'CALLDATA', 'Malformed contract call.');
    for (let i = 0; i < count; i++) {
      tick(level);
      const byte = bytes.slice(2 + 2*i, 4 + 2*i);
      const code = parseInt(byte, 16), command = code & 0x7f;
      const data = inputs[i], mark = intents.length;
      const args = types => unpack(types, data);
      let a;
      if (tron && ![0,1,2,3,4,6,8,9,10,11,12].includes(command)) {
        unsupported('0x' + byte);
      } else if ([0,1,8,9].includes(command)) {
        const v3 = command < 8, exactOut = !!(command & 1);
        const types = ['address','uint256','uint256',v3 ? 'bytes' : 'address[]','bool'];
        a = args(types);
        if (a) {
          const [to, first, limit, encoded, userPays] = a;
          const path = v3 ? pathV3(encoded, exactOut) : encoded;
          // V2 uses zero for an already funded pair. V3 has a separate
          // sentinel for a dynamic router balance.
          const balance = !exactOut && (v3 ? first === BALANCE : first === 0n ? 'prepaid' : false);
          const payer = balance === 'prepaid' ? {label:'Payer',value:'Not decoded',valueKey:true}
            : userPays ? {label:'Payer', value:'Caller', valueKey:true} : field('Payer', target);
          swap(path, exactOut, first, limit, recipient(to, true), [payer], balance);
        }
      } else if ((command === 3 || command === 10) && (a = args([command === 3 ? BATCH : SINGLE, 'bytes']))) {
        permit(null, a[0], command === 3);
      } else if (command === 2 && (a = args(['address','address','uint160']))) {
        moves = true;
        add('Transfer', qty('Amount', a[2], a[0]), recipient(a[1], true));
      } else if (command === 13 && (a = args(['(address,address,uint160,address)[]']))) {
        for (const [from,to,amount,asset] of a[0]) {
          moves = true;
          add('Transfer', qty('Amount', amount, asset), field('Source',fmt(from)), recipient(to));
        }
      } else if ((command === 4 || command === 5) && (a = args(['address','address','uint256']))) {
        const [asset,to,amount] = a, sweep = command === 4;
        const balance = !sweep && amount === BALANCE && asset !== ZERO;
        moves = true;
        if (balance || sweep) incomplete();
        add(sweep ? 'Sweep balance' : 'Transfer', qty(sweep ? 'Minimum output' : 'Amount', amount,
          asset === ZERO ? null : asset, balance ? 'Router balance' : undefined), recipient(to, true));
      } else if (command === 6 && (a = args(['address','address','uint256']))) {
        moves = true; incomplete();
        add('Transfer', field('Asset', a[0] === ZERO ? symbol : fmt(a[0])),
          field('Router balance', a[2] + ' bps'), recipient(a[1], true));
      } else if ((command === 11 || command === 12) && (a = args(['address','uint256']))) {
        const wrap = command === 11, balance = wrap && a[1] === BALANCE;
        moves = true;
        if (balance || !wrap) incomplete();
        add(wrap ? 'Wrap' : 'Unwrap', native(wrap ? 'Amount' : 'Minimum output', a[1], balance ? 'Router balance' : undefined), recipient(a[0], true));
      } else if (command === 33 && (a = args(['bytes', 'bytes[]']))) {
        commands(a[0], a[1], level + 1);
      }
      if (intents.length === mark) unsupported('0x' + byte);
      if (code & 0x80) {
        incomplete();
        for (let j = mark; j < intents.length; j++) intents[j].conditional = true;
      }
      details.push(field('Method', '0x' + byte));
    }
  }

  function visit({name, args:a, signature}, level) {
    tick(level);
    details.push(field('Method', signature));
    if (name === 'multicall') {
      const children = a.at(-1);
      check(children.length > 0 && children.length <= 32, 'CALLDATA', 'Malformed contract call.');
      const start = intents.length;
      for (const child of children) {
        const decoded = child.length >= 10 && parse(iface, child);
        if (decoded) visit(decoded, level + 1);
        else unsupported(child.slice(0,10));
      }
      if (a.length === 2) intents[start].rows.push(typeof a[0] === 'bigint' ? timestamp('Deadline',a[0]) : field('Block hash',a[0]));
    } else if (name === 'execute') {
      commands(a[0], a[1], level + 1);
    } else if (iface === 'oneInch6') {
      const [executor,[src,dst,srcReceiver,dstReceiver,amount,minReturn,flags]] = a;
      const asset = x => x === ZERO || x.toLowerCase() === '0x'+'ee'.repeat(20) ? null : x;
      const dest = dstReceiver === ZERO ? recipient(CALLER,true) : recipient(dstReceiver);
      swap([asset(src),asset(dst)],false,amount,minReturn,dest,
        [field('Input recipient',srcReceiver),field('Flags',flags)]);
      // The executor's bytecode and calls are deliberately not interpreted.
      unsupported('0x' + data.slice(2,10));
      intents.at(-1).rows.push(field('Executor',executor));
      if (asset(src) == null && amount !== value) usesValue = false;
    } else if (iface === 'permit2') {
      if (name === 'approve') approval(a[0],a[1],a[2],[timestamp('Expiration (UTC)',a[3])]);
      else if (name === 'permit') permit(a[0],a[1],signature.includes(')[]'));
      else if (name === 'lockdown') {
        check(a[0].length > 0 && a[0].length <= 32, 'CALLDATA', 'Malformed contract call.');
        for (const [token,spender] of a[0]) approval(token,spender,0n);
      } else {
        moves = true;
        add('Transfer', qty('Amount',a[2],a[3]),field('Source',fmt(a[0])),recipient(a[1]));
      }
    } else if (iface === 'erc20') {
      // Registry membership identifies units, not which optional methods a token implements.
      incomplete();
      if (name === 'permit') approval(contract,a[1],a[2],[field('Owner',fmt(a[0])),timestamp('Signature deadline',a[3])],MAX256);
      else {
        grants = true;
        add(name === 'increaseAllowance' ? 'Increase allowance' : 'Decrease allowance',
          qty('Amount',a[1],contract), field('Spender',fmt(a[0])));
      }
    } else if (iface === 'lending' || iface === 'trx') {
      const unit = MARKETS[profile], amount = iface === 'trx' && name === 'repayBorrowBehalf' ? value : a.length ? a.at(-1) : value;
      const redeem = name === 'redeem', repay = name.startsWith('repay');
      const action = repay ? 'Repay' : name === 'mint' ? 'Deposit' : name === 'borrow' ? 'Borrow' : 'Withdraw';
      moves = true;
      // redeem() burns shares. Only redeemUnderlying() specifies the underlying amount.
      if (unit == null && (name === 'mint' || repay)) usesValue = true;
      const row = redeem ? quantity('Input amount',amount,target,profile,8)
        : unit == null ? native('Amount',amount) : token('Amount',amount,unit,repay && amount === MAX256 ? 'Full debt' : undefined);
      add(action, row, name === 'repayBorrowBehalf' && field('Account',fmt(a[0])));
      if (redeem || repay && amount === MAX256) incomplete();
    } else if (name.startsWith('swap')) {
      const exactOut = name.includes('ForExact'), fromNative = name.startsWith('swapETH') || name.startsWith('swapExactETH');
      const toNative = name.includes('ForETH') || name.includes('ForExactETH'), offset = fromNative ? 1 : 2;
      const routes = a[offset], to = a[offset+1], deadline = a[offset+2];
      check(routes.length > 0 && routes.length <= 17, 'CALLDATA', 'Malformed contract call.');
      let path = Array.from(routes);
      if (iface === 'aero') {
        for (const [i,[from,to,stable,factory]] of routes.entries()) {
          check(!i || routes[i-1][1] === from, 'CALLDATA', 'Malformed contract call.');
          details.push(field('Route', [from,to,stable ? 'stable=true' : 'stable=false',factory].join(' · ')));
        }
        path = [routes[0][0],...routes.map(r=>r[1])];
      }
      if (fromNative || toNative) details.push(field('Route',path.map(fmt).join(' → ')));
      if (fromNative) path[0] = null;
      if (toNative) path[path.length-1] = null;
      const first = fromNative && !exactOut ? value : a[0], bound = fromNative ? exactOut ? value : a[0] : a[1];
      swap(path,exactOut,first,bound,recipient(to,iface === 'router02'),
        [deadline != null && timestamp('Deadline',deadline)], iface === 'router02' && !exactOut && first === 0n);
    } else if (name.startsWith('exact')) {
      const single = name.endsWith('Single'), exactOut = name.startsWith('exactOutput');
      const args = a[0], pos = single ? 3 : 1, start = pos + (iface === 'v3' ? 2 : 1);
      const path = single ? [args[0],args[1]] : pathV3(args[0],exactOut);
      if (single) details.push(field('Route','fee=' + args[2] + ' · sqrtPriceLimitX96=' + args.at(-1)));
      else details.push(field('Route',args[0]));
      if (single && args.at(-1) !== 0n) incomplete();
      swap(path,exactOut,args[start],args[start+1],recipient(args[pos],iface === 'router02'),
        [iface === 'v3' && timestamp('Deadline',args[pos+1])], iface === 'router02' && !exactOut && args[start] === 0n);
    } else {
      moves = true;
      if (name === 'wrapETH') add('Wrap',native('Amount',a[0]));
      else if (name === 'refundETH') add('Refund',native('Amount',null,'Router balance'),recipient(CALLER,true));
      else if (name === 'sweepToken') add('Sweep balance',qty('Minimum output',a[1],a[0]),recipient(a[2] ?? CALLER,iface === 'router02'));
      else add('Unwrap',native('Minimum output',a[0]),recipient(a[1] ?? CALLER,iface === 'router02'));
      incomplete();
    }
  }
  visit(root,depth);
  if (intents.every(x => x.action === 'Not decoded')) return;
  if (intents.length > 1 || tron) incomplete();
  if (value > 0n && !usesValue) warnings.add('This call also sends ' + native('Amount',value).value + ' ' + symbol + ' to the contract.');
  if (intents.some(x=>x.action === 'Swap')) warnings.add(BOUNDS);
  const only = intents.length === 1 ? intents[0] : null;
  const action = only?.action ?? (intents.some(i=>i.action === 'Swap') ? 'Swap with other actions' : 'Batch Transaction');
  const deadline = root.name === 'execute' ? root.args[2] : undefined;
  if (deadline != null) intents[0].rows.push(timestamp('Deadline',deadline));
  if (only?.action === 'Swap' && !only.rows.some(r=>r.label==='Deadline' || r.label==='Block hash')) {
    only.rows.push({label:'Deadline',value:'None',valueKey:true});
  }
  const spender = only?.rows.find(row=>row.label==='Spender')?.value;
  const dest = only?.rows.find(row=>row.label==='Recipient' && !row.valueKey)?.value;
  const display = {action, intents, counterparty: spender ?? dest ?? target, counterpartyLabel: spender ? 'Spender' : dest ? 'Recipient' : 'Contract'};
  if (value > 0n) display.attached = native(usesValue ? 'From attached value' : 'Attached amount', value);
  return { title: action, fields: [...details, ...intentFields(intents), field('Exact calldata',data)],
    warnings: [...warnings], riskLevel:'high', decodeStatus:partial ? 'partiallyDecoded' : 'fullyDecoded',
    forwards:0n, effect:unknown ? 'unknown' : moves ? 'moves' : grants ? 'grants' : 'unknown', display,
    counterparty: spender ? {address:spender, role:'spender'} : {address:contract,role:'contract'} };
}
