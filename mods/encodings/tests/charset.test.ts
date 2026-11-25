import { expect, test } from 'claude-code/testing';

import { decodeLatin1, detect, encodeLatin1, isUtf8 } from '../hooks/charset.ts';
import { transliterate } from '../hooks/transliterate.ts';

const utf8 = (text: string): Uint8Array => new TextEncoder().encode(text);

test('detect: valid ASCII and UTF-8', async () => {
    expect(detect(utf8('<?php echo 1;'))).toBe('utf8');
    expect(detect(utf8('// Café — \u{1F600}'))).toBe('utf8');
    expect(detect(new Uint8Array())).toBe('utf8');
});

test('detect: ISO-8859-1 bytes', async () => {
    // "Caf" + e acute in latin-1
    expect(detect(Uint8Array.from([0x43, 0x61, 0x66, 0xE9]))).toBe('latin1');
    // Lone Windows-1252 byte (em dash 0x97)
    expect(detect(Uint8Array.from([0x61, 0x97, 0x62]))).toBe('latin1');
});

test('detect: NUL means binary or UTF-16', async () => {
    expect(detect(Uint8Array.from([0xFF, 0xFE, 0x41, 0x00]))).toBe('binary');
});

test('isUtf8: rejects overlong forms, surrogate halves and truncated sequences', async () => {
    expect(isUtf8(Uint8Array.from([0xC0, 0xAF]))).toBe(false);
    expect(isUtf8(Uint8Array.from([0xE0, 0x80, 0xAF]))).toBe(false);
    expect(isUtf8(Uint8Array.from([0xED, 0xA0, 0x80]))).toBe(false);
    expect(isUtf8(Uint8Array.from([0xF4, 0x90, 0x80, 0x80]))).toBe(false);
    expect(isUtf8(Uint8Array.from([0xE2, 0x80]))).toBe(false);
    expect(isUtf8(Uint8Array.from([0xF0, 0x9F, 0x98, 0x80]))).toBe(true);
});

test('lossless round trip over all 256 bytes', async () => {
    const all = Uint8Array.from({ length: 256 }, (_, i) => i);
    const { bytes, lossy } = encodeLatin1(decodeLatin1(all));
    expect(lossy).toBe(0);
    expect(Array.from(bytes)).toEqual(Array.from(all));
});

test('decodeLatin1 beyond the size of one chunk', async () => {
    const big = new Uint8Array(100000).fill(0xE9);
    expect(decodeLatin1(big).length).toBe(100000);
});

test('encodeLatin1 transliterates outside ISO-8859-1', async () => {
    const { bytes, lossy } = encodeLatin1('é — ’ € … \u{1F600}');
    expect(lossy).toBe(5);
    expect(decodeLatin1(bytes)).toBe("é - ' EUR ... ?");
});

test('transliterate: accented letter outside latin-1 reduced to its base', async () => {
    expect(transliterate('ŝ')).toBe('s');
    expect(transliterate('œ')).toBe('oe');
    expect(transliterate('中')).toBe('?');
});
