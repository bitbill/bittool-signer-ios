import { Buffer } from 'buffer';

export const QR_LIMITS = Object.freeze({ payloadBytes: 131072, frames: 2048, frameChars: 4300, retainedChars: 1048576 });
// Only controlled, payload-free diagnostics may cross the native dispatch boundary.
export class ProtocolError extends Error {
  constructor(message) { super(message); this.name = 'ProtocolError'; this.code = 'QR_PROTOCOL'; }
}
export const fail = message => { throw new ProtocolError(message); };
export const ensure = (condition, message) => { if (!condition) fail(message); };

// A small strict JSON parser protects values that would otherwise be silently
// overwritten (duplicate keys) or rounded before transaction review.
export function parseProtocolJSON(text, maxBytes = QR_LIMITS.payloadBytes) {
  ensure(Number.isInteger(maxBytes) && maxBytes > 0 && maxBytes <= QR_LIMITS.retainedChars, 'Invalid JSON size limit');
  ensure(typeof text === 'string' && Buffer.byteLength(text) <= maxBytes, 'JSON payload too large');
  let p = 0, count = 0;
  const space = () => { while (/\s/.test(text[p] || '') && p < text.length) p++; };
  const string = () => {
    const start = p++; let escaped = false;
    while (p < text.length) {
      const c = text[p++];
      if (c === '"' && !escaped) return JSON.parse(text.slice(start, p));
      if (c === '\\' && !escaped) escaped = true; else escaped = false;
    }
    fail('Unterminated JSON string');
  };
  const value = depth => {
    ensure(depth <= 32 && ++count <= 20000, 'JSON complexity limit exceeded'); space();
    if (text[p] === '"') return string();
    if (text[p] === '{') {
      p++; const result = Object.create(null); const keys = new Set(); space();
      if (text[p] === '}') { p++; return result; }
      while (p < text.length) {
        space(); ensure(text[p] === '"', 'Invalid JSON object key'); const key = string();
        ensure(!keys.has(key), 'Duplicate JSON key'); keys.add(key); space();
        ensure(text[p++] === ':', 'Invalid JSON object'); result[key] = value(depth + 1); space();
        const end = text[p++]; if (end === '}') return result; ensure(end === ',', 'Invalid JSON object');
      }
    }
    if (text[p] === '[') {
      p++; const result = []; space(); if (text[p] === ']') { p++; return result; }
      while (p < text.length) {
        result.push(value(depth + 1)); space(); const end = text[p++];
        if (end === ']') return result; ensure(end === ',', 'Invalid JSON array');
      }
    }
    for (const [literal, result] of [['true', true], ['false', false], ['null', null]]) {
      if (text.startsWith(literal, p)) { p += literal.length; return result; }
    }
    const match = /^-?(?:0|[1-9][0-9]*)(?:\.[0-9]+)?(?:[eE][+-]?[0-9]+)?/.exec(text.slice(p));
    ensure(match, 'Invalid JSON value'); p += match[0].length; const result = Number(match[0]);
    ensure(Number.isFinite(result) && (!Number.isInteger(result) || Number.isSafeInteger(result)), 'Unsafe JSON number; encode large integers as strings');
    return result;
  };
  const result = value(0); space(); ensure(p === text.length, 'Trailing JSON data'); return result;
}
