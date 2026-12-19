// Public instruction layouts and references: docs/Clear-Signing.md.
// Off-chain decoding cannot verify pool state, transfer hooks, account ownership
// or CPI execution. Keep every recognized swap partially decoded and high risk.
import { sha256 } from '@noble/hashes/sha2.js';
import { Reader, utf8, bytesToHex, field } from './util.js';
import { tokenQuantity, NO_MINIMUM, INCOMPLETE, BOUNDS } from './intent.js';

const JUP = 'JUP6LkbZbjS1jKKwapdHNy74zcZ3tLUZoi5QNyVTaV4';
const CPMM = 'CPMMoo8L3F4NbTegBCKVNunggL7H1ZpdTHKxQB5qKP1C';
const CLMM = 'CAMMCzo5YL8w4VFF8KVHrK22GGUsp5VTaW7grrKgrWqK';
const AMM = '675kPX9MHTjS2zt1qfr1NYHuzeLXfQM9H24wFSUt1Mp8';
const ORCA = 'whirLbMiicVdio4qvUfM5KAg6Ct8VwpYzGff3uctyCc';
const programs = new Set([JUP, CPMM, CLMM, AMM, ORCA]);
const discs = new Map();
function discriminator(name) {
  if (!discs.has(name)) discs.set(name,bytesToHex(sha256(utf8('global:' + name)).slice(0,8)));
  return discs.get(name);
}
const u16 = r => r.u8() + 256 * r.u8();
const isAlt = key => key?.startsWith('[lookup table ');
const visible = key => !isAlt(key) ? key : undefined;
const account = (label, key) => visible(key) ? field(label,key) : {label,value:'Not decoded',valueKey:true};

// Jupiter v1 uses a Borsh vector *before* the amounts. Walking only audited
// fixed-width variants prevents a new enum variant from shifting the amounts.
// v2 moves the amount header before the plan. We still require the whole plan.
const emptyVariants = new Set([0,1,2,3,4,5,6,7,9,10,11,13,14,19,20,22,25,26,30,31,32,34,35,36,37,38,40,47]);
const boolVariants = new Set([8,12,15,16,17,18,21,23,24,27,28,39]);
function plan(r, v2) {
  const count = r.u32();
  if (count < 1 || count > 32) return false;
  for (let i=0; i<count; i++) {
    const type = r.u8();
    if (boolVariants.has(type)) {
      if (r.u8()>1) return false;
    } else if (type === 29) r.take(16);
    else if (type === 33 || type === 41) r.take(4);
    else if (type === 48) {
      if (r.u8()>1 || r.u8()!==0) return false; // only Whirlpool v2 without extra accounts
    } else if (!emptyVariants.has(type)) return false;
    const fraction = v2 ? u16(r) : r.u8();
    if (!fraction || fraction > (v2 ? 10000 : 100)) return false;
    r.take(2); // input and output indexes are route-local
  }
  return true;
}

function jupiter(a,r,has) {
  const name = ['route','exact_out_route','shared_accounts_route','shared_accounts_exact_out_route',
    'route_v2','exact_out_route_v2','shared_accounts_route_v2','shared_accounts_exact_out_route_v2'].find(has);
  if (!name) return;
  const shared = name.startsWith('shared'), v2 = name.endsWith('_v2'), out = name.includes('exact_out');
  const n = shared ? v2 ? 12 : 13 : v2 ? 10 : out ? 11 : 9;
  if (a.length < n || a[n-1] !== JUP) return;
  if (shared) r.u8();
  if (!v2 && !plan(r,false)) return;
  const first = r.u64(), bound = r.u64(), slippage = u16(r), fee = v2 ? u16(r) : r.u8();
  const positive = v2 ? u16(r) : undefined;
  if (v2 && !plan(r,true)) return;
  if (slippage > 10000 || fee > 10000 || positive > 10000) return;
  const authority = shared ? v2 ? 1 : 2 : v2 ? 0 : 1;
  const destination = authority + (shared ? 4 : 2);
  const mint = shared ? destination + 1 : v2 ? 3 : 5;
  // For legacy route only the output mint is present. Never infer the other
  // mint from the token account address, a ticker or a neighboring instruction.
  const onlyOutput = !shared && !v2 && !out;
  const extra = [field('Slippage',slippage + ' bps'),field('Platform fee',fee + ' bps')];
  if (v2) extra.push(field('Positive slippage', positive + ' bps'));
  const optional = shared ? undefined : a[v2 ? 7 : 4];
  if (optional && optional !== JUP) extra.push(account('Destination token account',optional));
  return { name, out, first, bound, quoted:true, extra, authority:a[authority],
    src:a[authority+1], dst:a[destination], from:onlyOutput ? undefined : a[mint], to:a[onlyOutput ? mint : mint+1],
    fromProgram:v2 ? a[mint+2] : undefined, toProgram:v2 ? a[mint+3] : undefined };
}

function layout(program,a,data,token,token22) {
  const r = new Reader(data);
  let result;
  if (program === AMM) {
    const op = r.u8();
    if (![9,11,16,17].includes(op) || a[0] !== token || !(op >= 16 ? a.length === 8 : [17,18].includes(a.length))) return;
    const out = op===11 || op===17, x=r.u64(), y=r.u64();
    result = { name:'AMM v4 · ' + op, out, first:out?y:x, bound:out?x:y,
      src:a.at(-3), dst:a.at(-2), authority:a.at(-1) };
  } else {
    const id = bytesToHex(r.take(8)), has = name => id === discriminator(name);
    if (program === JUP) result = jupiter(a,r,has);
    else if (program === CPMM) {
      if (a.length !== 13 || !(has('swap_base_input') || has('swap_base_output'))) return;
      const out = has('swap_base_output'), x = r.u64(), y = r.u64();
      // Raydium fixed-output uses (max_amount_in, amount_out).
      result = { name:out ? 'swap_base_output' : 'swap_base_input', out, first:out?y:x, bound:out?x:y,
        authority:a[0],src:a[4],dst:a[5],from:a[10],to:a[11],fromProgram:a[8],toProgram:a[9] };
    } else if (has('swap') || has('swap_v2')) {
      const v2=has('swap_v2'), first = r.u64(), bound = r.u64();
      const price = bytesToHex(r.take(16)), input = r.u8();
      if (input > 1) return;
      const common = { name:v2?'swap_v2':'swap', out:!input, first,bound,
        extra: [/^0+$/.test(price) ? null : field('Method','sqrtPriceLimitX64 (LE) 0x' + price)].filter(Boolean) };
      if (program === CLMM) {
        if (a.length < (v2 ? 14 : 10) || a[8] !== token || v2 && a[9]!==token22) return;
        result = { ...common, authority:a[0],src:a[3],dst:a[4],from:v2?a[11]:undefined,to:v2?a[12]:undefined };
      } else {
        const ab = r.u8();
        if (ab>1 || (v2 ? a.length < 15 || r.u8() !== 0 : a.length !== 11 || a[0]!==token)) return;
        const i = v2 ? 7 : 3;
        result = { ...common, authority:a[v2 ? 3 : 1],src:a[i+(ab?0:2)],dst:a[i+(ab?2:0)],
          from:v2?a[ab?5:6]:undefined,to:v2?a[ab?6:5]:undefined,
          fromProgram:v2?a[ab?0:1]:token,toProgram:v2?a[ab?1:0]:token };
      }
    }
  }
  if (result) r.end();
  return result;
}

export function swapInstruction(program,accounts,data,signers,writable,token,token22) {
  if (!programs.has(program)) return;
  let s;
  try { s = layout(program,accounts,data,token,token22); }
  catch (e) {
    if (['TRUNCATED','ENCODING'].includes(e.code)) return;
    throw e;
  }
  if (!s || !signers.has(s.authority) || s.src===s.dst || !writable.has(s.src) || !writable.has(s.dst)) return;
  if (program === JUP && !s.name.endsWith('_v2') && ![token,token22].includes(accounts[0]) && !isAlt(accounts[0])) return;
  const {from,to,fromProgram,toProgram,src,dst,first,bound,out,quoted} = s;
  if ([fromProgram,toProgram].some(p=>p && !isAlt(p) && p!==token && p!==token22)) return;
  const amount = (label,n,mint,owner) => tokenQuantity(label,n,'solana',undefined,
    isAlt(owner) ? undefined : visible(mint),undefined,owner);
  const rows = [
    amount(out ? quoted ? 'Quoted input' : 'Maximum input' : 'Input amount',out?bound:first,from,fromProgram),
    amount(out ? 'Output amount' : quoted ? 'Quoted output' : 'Minimum output',out?first:bound,to,toProgram),
    account('Source token account',src),account('Destination token account',dst),
    field('Transfer authority',s.authority),...(s.extra ?? []),field('Method',s.name)
  ];
  const warnings = [BOUNDS,INCOMPLETE];
  if (!visible(dst)) warnings.push('Final recipient unverified');
  if (!out && bound===0n) warnings.push(NO_MINIMUM);
  if (accounts.includes(token22)) warnings.push('Token-2022 mint extensions and transfer hooks cannot be verified offline.');
  return {action:'Swap',rows,warnings};
}
