// ISO-8859-1 equivalents of common characters outside U+0000-U+00FF, aligned
// with the iconv transliteration used by the former bash hooks.
const TABLE: Readonly<Record<string, string>> = {
    '‐': '-',
    '‑': '-',
    '‒': '-',
    '–': '-',
    '—': '-',
    '―': '-',
    '‘': "'",
    '’': "'",
    '‚': ',',
    '‛': "'",
    '“': '"',
    '”': '"',
    '„': '"',
    '…': '...',
    '•': '*',
    '‹': '<',
    '›': '>',
    ' ': ' ',
    ' ': ' ',
    ' ': ' ',
    '€': 'EUR',
    '™': '(TM)',
    'Œ': 'OE',
    'œ': 'oe',
    'Š': 'S',
    'š': 's',
    'Ž': 'Z',
    'ž': 'z',
    'Ÿ': 'Y',
};

const FALLBACK = '?';

/**
 * Replaces a character missing from ISO-8859-1 with an equivalent that is in it.
 *
 * @param char a single code point, above U+00FF
 * @returns the equivalent, or "?" for lack of better
 */
export function transliterate(char: string): string {
    const known = TABLE[char];
    if (known !== undefined) {
        return known;
    }

    // Accented letter outside latin-1 (e.g. "s" with circumflex): the base
    // letter, provided the decomposition leaves only latin-1.
    const base = char.normalize('NFKD').replace(/\p{M}/gu, '');
    if (base !== '' && base !== char && /^[\u0000-ÿ]+$/u.test(base)) {
        return base;
    }

    return FALLBACK;
}
