import { transliterate } from './transliterate.ts';

/**
 * A file's encoding, as the mod handles it.
 *
 * - `utf8`: valid UTF-8 (ASCII included), readable as is by the tools.
 * - `binary`: contains a NUL byte (binary, UTF-16, UTF-32), never touched.
 * - `latin1`: legacy 8-bit encoding, converted for the duration of the tool.
 */
export type Charset = 'utf8' | 'binary' | 'latin1';

export type Encoded = {
    bytes: Uint8Array;
    /** Number of characters transliterated for lack of an ISO-8859-1 equivalent. */
    lossy: number;
};

/**
 * @param bytes raw file content
 * @returns the detected encoding
 */
export function detect(bytes: Uint8Array): Charset {
    if (bytes.includes(0)) {
        return 'binary';
    }

    return isUtf8(bytes) ? 'utf8' : 'latin1';
}

/**
 * Validates a strict UTF-8 sequence (RFC 3629): no overlong form, no
 * surrogate half, no code point beyond U+10FFFF.
 *
 * @param bytes raw content
 * @returns true if the whole sequence is valid UTF-8
 */
export function isUtf8(bytes: Uint8Array): boolean {
    let i = 0;
    while (i < bytes.length) {
        const lead = bytes[i] ?? 0;
        if (lead < 0x80) {
            i += 1;
            continue;
        }

        // Sequence length and bounds of the first continuation byte, which
        // rule out overlong forms and surrogate halves.
        let size: number;
        let low = 0x80;
        let high = 0xBF;
        if (lead >= 0xC2 && lead <= 0xDF) {
            size = 2;
        } else if (lead >= 0xE0 && lead <= 0xEF) {
            size = 3;
            if (lead === 0xE0) {
                low = 0xA0;
            } else if (lead === 0xED) {
                high = 0x9F;
            }
        } else if (lead >= 0xF0 && lead <= 0xF4) {
            size = 4;
            if (lead === 0xF0) {
                low = 0x90;
            } else if (lead === 0xF4) {
                high = 0x8F;
            }
        } else {
            return false;
        }

        if (i + size > bytes.length) {
            return false;
        }
        const second = bytes[i + 1] ?? 0;
        if (second < low || second > high) {
            return false;
        }
        for (let k = 2; k < size; k++) {
            const next = bytes[i + k] ?? 0;
            if (next < 0x80 || next > 0xBF) {
                return false;
            }
        }
        i += size;
    }

    return true;
}

/**
 * Decodes byte by byte: each byte becomes the code point of the same
 * value. The conversion is bijective, so any 0x80-0x9F bytes (Windows-1252)
 * already present get their value back on encoding.
 *
 * @param bytes ISO-8859-1 content
 * @returns the text
 */
export function decodeLatin1(bytes: Uint8Array): string {
    let text = '';
    // In chunks: String.fromCharCode caps the number of arguments.
    const chunk = 0x8000;
    for (let i = 0; i < bytes.length; i += chunk) {
        text += String.fromCharCode(...bytes.subarray(i, i + chunk));
    }

    return text;
}

/**
 * Encodes to strict ISO-8859-1; a character outside U+0000-U+00FF is
 * transliterated.
 *
 * @param text text to encode
 * @returns the bytes and the number of transliterated characters
 */
export function encodeLatin1(text: string): Encoded {
    const out: number[] = [];
    let lossy = 0;
    for (const char of text) {
        const code = char.codePointAt(0) ?? 0;
        if (code <= 0xFF) {
            out.push(code);
            continue;
        }
        lossy += 1;
        for (const sub of transliterate(char)) {
            out.push(sub.codePointAt(0) ?? 0x3F);
        }
    }

    return { bytes: Uint8Array.from(out), lossy };
}
