import { decodeLatin1, detect } from './charset.ts';

/**
 * The part of a Read result that the mod needs.
 */
export type ReadFile = {
    content: string;
    startLine: number;
};

/**
 * Keeps only the ASCII of a line: what stays identical whatever the
 * decoding of the accents (U+FFFD for Read, one code point per byte for the mod).
 */
function skeleton(line: string): string {
    return line.replace(/[^\x00-\x7F]+/g, '');
}

/**
 * Read returns lines without their trailing \r: we compare and return without it,
 * unless Read kept it.
 */
function chomp(line: string): string {
    return line.endsWith('\r') ? line.slice(0, -1) : line;
}

/**
 * The text that Edit and Write will see in an ISO-8859-1 file (byte by
 * byte), in place of the one Read decoded as UTF-8, where every accent became
 * U+FFFD. An old_string copied from that read would not match.
 *
 * @param file content returned by Read and its start line
 * @param bytes raw file content
 * @returns the corrected content, or null if it must stay as Read returned it:
 *   file readable as UTF-8, or lines that do not match up (truncation, CRLF
 *   line ending, token cap)
 */
export function rebuildContent(file: ReadFile, bytes: Uint8Array): string | null {
    if (detect(bytes) !== 'latin1') {
        return null;
    }

    const decoded = decodeLatin1(bytes).split('\n');
    const lines = file.content.split('\n');
    const first = file.startLine - 1;
    const rebuilt: string[] = [];
    for (let i = 0; i < lines.length; i++) {
        const source = decoded[first + i];
        const line = lines[i] ?? '';
        if (source === undefined || skeleton(chomp(source)) !== skeleton(chomp(line))) {
            return null;
        }
        rebuilt.push(line.endsWith('\r') ? chomp(source) + '\r' : chomp(source));
    }

    return rebuilt.join('\n');
}
