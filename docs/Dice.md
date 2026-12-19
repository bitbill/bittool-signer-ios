# Verifying a dice-generated BIP39 phrase

**The examples below are public and predictable. Never use these examples for funds. Never type a real sequence or recovery phrase into a website.** Anyone with the rolls can recover the words.

## In the app

Choose **Create New Wallet**, select **12 words** or **24 words**, set any optional BIP39 passphrase, and choose **Physical Dice (Advanced)**. Choose **Random (Recommended)** instead if you do not have a physical die. The numbered buttons stay in fixed positions and record only the values you tap.

**Learn More** explains where each method gets its randomness. Both produce a BIP39 recovery phrase.

- **System Randomness** is recommended for convenience. One tap avoids manual entry errors. It relies on the [iOS secure random number generator](https://developer.apple.com/documentation/security/secrandomcopybytes%28_%3A_%3A_%3A%29).
- **Physical Dice** lets you supply all the randomness for the phrase yourself, independently of the system generator. This takes 50 or 99 rolls. Use a fair six-sided die, let it tumble freely on every independent throw and enter every result in order, including repeats.

Use a trusted offline device in a private setting for either method. Keep the complete sequence of rolls as private as the phrase itself.

The six-second guide demonstrates two throws. It highlights the matching button only after the die settles. **Replay** repeats the example. **Start Entering Rolls** opens the real keypad at zero. During entry, **View Demo** conceals any visible digits and opens the same illustration. **Resume Entry** returns to the same count. The example buttons are for display only and never populate the roll buffer. Reduce Motion replaces the animation with a still illustration.

1. Use an unbiased physical six-sided die and roll independently for each entry. Enter each face in order. Never make up a sequence, reuse rolls, or use an example as a shortcut.
2. Enter exactly 50 faces for 12 words or 99 for 24. **Delete** undoes the last entry. **Show secret** reveals groups of five for checking. Keep screens, cameras and other people away.
3. If the app flags a pattern, check the sequence. If you invented any entries, go back and start over. Only confirm if every result came from your die. Keep genuine repeats exactly as rolled.
4. Tap **Create Recovery Phrase**. The app starts with the phrase concealed. Follow the usual backup, verification and wallet password steps. A BIP39 passphrase is separate and is also necessary for recovery if you chose one.

Switching apps or locking the screen hides the digits and keeps the rolls in order in memory, even at 50/50 or 99/99. Going back, cancelling setup, taking a screenshot during entry or successfully generating the phrase clears the entry buffer. Unsaved rolls cannot be recovered after process termination. A screenshot can still contain visible digits. Treat any captured sequence as compromised and start over. After generation, switching apps conceals the phrase and clears verification answers and wallet passwords. The same setup step and phrase remain in memory until setup ends or the process exits. The app saves only the encrypted wallet secret after setup, never the roll sequence.

## Pattern warning

At 50 or 99 entries, the app asks for confirmation if a face appears at least 10 times in a row, if a single face accounts for at least half the rolls, or if the entire sequence repeats a pattern of one to six faces (including an incomplete final cycle). These are reminders about common input mistakes. They cannot establish whether the rolls were random. Undoing a roll, clearing the buffer or suspending the app resets the confirmation. The check never changes the digits or mixes in other randomness.

## Conversion

This follows the [SeedSigner algorithm](https://github.com/SeedSigner/seedsigner/blob/dev/src/seedsigner/helpers/mnemonic_generation.py#L52-L69) and its [verification examples](https://github.com/SeedSigner/seedsigner/blob/dev/docs/dice_verification.md).

| Words | Exact rolls | Input to BIP39 | BIP39 checksum |
| --- | --- | --- | --- |
| 12 | 50 | First 16 bytes of SHA-256 | 4 bits |
| 24 | 99 | All 32 bytes of SHA-256 | 8 bits |

Encode the faces as ASCII digits `1` through `6`, in order, without spaces, newline, separators or a terminating zero. Hash once. Pass the indicated bytes to [BIP39](https://bips.dev/39/), which takes the leading checksum bits of the SHA-256 of those bytes, appends them and indexes the English wordlist in 11-bit groups. A tool accepting hexadecimal entropy should receive **entropyHex** directly with no further entropy conversion. Do not use a tool's generic base-six or dice mode unless it implements this exact conversion.

The phrase uses no device-generated randomness. Security depends on independent, fair rolls. The theoretical input entropy is `n × log₂(6)`, about 129.25 bits for 50 rolls and **255.91 bits** for 99. A 32-byte hash cannot increase the entropy of the source. The app cannot measure whether a sequence was actually random. System randomness still protects the vault and the backup challenge.

## Offline check with public fixtures only

[Two public vectors](dice-test-vectors.json) include the exact strings, full digests, BIP39 entropy and words. They repeat 123456 on purpose and trigger the pattern warning. Use the script below to verify them without creating a wallet. From the repository root, with the pinned engine dependencies already installed and the verification machine offline, run this independent Node check.

```sh
cd engine
node --input-type=module <<'JS'
import assert from 'node:assert/strict'
import { createHash } from 'node:crypto'
import { readFileSync } from 'node:fs'
import { entropyToMnemonic } from '@scure/bip39'
import { wordlist } from '@scure/bip39/wordlists/english.js'

const { cases } = JSON.parse(readFileSync('../docs/dice-test-vectors.json', 'utf8'))
for (const v of cases) {
  assert.match(v.digits, /^(?:[1-6]{50}|[1-6]{99})$/)
  assert.equal(v.digits.length, v.count)
  const hash = createHash('sha256').update(v.digits, 'ascii').digest()
  assert.equal(hash.toString('hex'), v.sha256)
  const entropy = hash.subarray(0, v.count === 50 ? 16 : 32)
  assert.equal(entropy.toString('hex'), v.entropyHex)
  assert.equal(entropyToMnemonic(entropy, wordlist), v.mnemonic)
  console.log(v.count, 'rolls verified')
}
JS
```

The native tests in [DiceAndNetworkTests.swift](../BitToolSignerTests/DiceAndNetworkTests.swift) cover the published SeedSigner entropy, length boundaries, both example phrases through the shipping engine, and retaining partial and completed rolls across suspension, clearing them on exit and preserving a generated draft while clearing verification answers.
