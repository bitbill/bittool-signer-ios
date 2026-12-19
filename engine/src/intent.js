// Structured review data only. Addresses and integers come from signed bytes.
// Only the bundled registry supplies decimal places. No floating point or quotes.
import { decimal, field } from './util.js';
import { lookupToken } from './token-registry.js';

export function quantity(label, raw, asset, symbol, decimals, special) {
  const value = special ?? (decimals == null ? String(raw) : decimal(raw, decimals));
  return { label, value, ...(asset && { asset }), ...(raw != null && { raw: String(raw) }),
    symbol: symbol ?? 'raw units', ...(special && { valueKey: true }) };
}

export function tokenQuantity(label, raw, family, chain, address, special, program) {
  const token = address && lookupToken(family, chain, address, undefined, program);
  return quantity(label, raw, address, token?.symbol, token?.decimals, special);
}

// Also expose raw values and the asset identity in Details, including nested
// Safe calls and clients that do not yet render the structured summary.
export function intentFields(intents) {
  return intents.flatMap(({ action, rows, conditional }, i) => {
    const prefix = intents.length > 1 ? 'Call ' + (i + 1) + ': ' : '';
    const result = [field(prefix + 'Action', action)];
    if (conditional) result.push(field(prefix + 'Conditional', 'Yes'));
    for (const row of rows) {
      result.push(field(prefix + row.label, row.value + (row.symbol && row.symbol !== 'raw units' && !row.valueKey ? ' ' + row.symbol : '')));
      if (row.raw != null) result.push(field(prefix + 'Raw amount', row.raw));
      if (row.asset) result.push(field(prefix + 'Asset', row.asset));
    }
    return result;
  });
}

export const INCOMPLETE = 'Some actions or accounts cannot be verified. Check each step before signing.';
export const NO_MINIMUM = 'No minimum output is set.';
export const BOUNDS = 'Amounts are transaction parameters. Actual settlement cannot be verified offline.';
