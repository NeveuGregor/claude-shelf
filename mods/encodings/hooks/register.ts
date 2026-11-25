import type { EngineInterface, On, ToolCallResult } from 'claude-code';

import { decodeLatin1, detect, encodeLatin1 } from './charset.ts';
import { PathLock } from './lock.ts';
import { rebuildContent } from './read.ts';

const lock = new PathLock();

// Content (base64) the mod wrote last, per path. Claude Code then sees the file
// changed outside the tool and re-reads it as UTF-8: its "edited_text_file"
// note would show "?" in place of the accents.
const restored = new Map<string, string>();

// $.fs.write only writes UTF-8: the bytes go through base64 on stdin.
// - Decode into a temporary file first, so the target is never truncated
//   by a base64 error.
// - "cat >" rewrites in place, which preserves the inode (required on overlayfs).
// - The modification time is preserved (touch -r): Claude Code refuses a
//   Write or an Edit on a file whose time changed since it was read.
const WRITE_BYTES = 'tmp=$(mktemp) || exit 1; '
    + 'base64 -d > "$tmp" && touch -r "$1" "$tmp" && cat "$tmp" > "$1" && touch -r "$tmp" "$1"; '
    + 'status=$?; rm -f "$tmp"; exit $status';

/**
 * @returns the file's bytes, or null if it does not exist or is unreadable
 */
async function readBytes($: EngineInterface, path: string): Promise<Uint8Array | null> {
    try {
        const { base64 } = await $.fs.read(path, { as: 'bytes' });

        return Uint8Array.fromBase64(base64);
    } catch {
        return null;
    }
}

/**
 * Replaces the file's content without changing either its inode or its
 * modification time.
 *
 * @throws Error if the write fails
 */
async function writeBytes($: EngineInterface, path: string, base64: string): Promise<void> {
    const run = await $.process.run(['sh', '-c', WRITE_BYTES, 'sh', path], { stdin: base64 });
    if (run.exitCode !== 0) {
        throw new Error(run.stderr.trim() || 'sh exit ' + String(run.exitCode));
    }
}

/**
 * Rewrites the file, switched to UTF-8 for the duration of the tool, in its
 * original encoding.
 *
 * @returns the number of transliterated characters
 * @throws Error if the write fails (the file then stays in UTF-8)
 */
async function restore($: EngineInterface, path: string): Promise<number> {
    const { bytes, lossy } = encodeLatin1(await $.fs.read(path));
    const base64 = bytes.toBase64();
    await writeBytes($, path, base64);
    restored.set(path, base64);

    return lossy;
}

/**
 * Lets Claude edit an ISO-8859-1 file as UTF-8, then puts it back in its
 * encoding. Any other file passes through untouched.
 */
async function transcode(
    $: EngineInterface,
    path: string,
    edit: () => Promise<ToolCallResult>,
): Promise<ToolCallResult> {
    const bytes = await readBytes($, path);
    if (bytes === null || detect(bytes) !== 'latin1') {
        return edit();
    }

    await writeBytes($, path, new TextEncoder().encode(decodeLatin1(bytes)).toBase64());
    let result: ToolCallResult;
    try {
        result = await edit();
    } catch (error) {
        await restore($, path).catch(() => undefined);
        throw error;
    }

    let lossy: number;
    try {
        lossy = await restore($, path);
    } catch (error) {
        $.ui.log(path + ' stays in UTF-8, conversion back to ISO-8859-1 failed: ' + String(error));

        return result;
    }

    if (lossy === 0 || result.deny !== undefined) {
        return result;
    }

    const warning = path + ' is ISO-8859-1: ' + String(lossy)
        + ' character(s) with no equivalent were transliterated (e.g. em dash to "-", emoji to "?").';
    $.ui.log(warning);

    return { ...result, context: [...(result.context ?? []), warning] };
}

/**
 * Tells whether the modification note concerns a file that only the mod
 * rewrote since the tool ran. A later outside modification changes the
 * bytes: the note is then kept.
 */
async function isOwnRestore($: EngineInterface, text: string): Promise<boolean> {
    // shortcut: substring match, "a.php" also covers "a.php.bak"; the byte
    // comparison that follows rules out false positives.
    for (const [path, written] of restored) {
        if (!text.includes(path)) {
            continue;
        }
        restored.delete(path);
        const bytes = await readBytes($, path);

        return bytes?.toBase64() === written;
    }

    return false;
}

/**
 * Entry point of the mod.
 */
export function register(on: On): void {
    on('tool.call', { tool: ['Edit', 'Write'] }, async ($, e, next) => {
        return lock.run(e.file_path, () => transcode($, e.file_path, () => next(e)));
    }).catch(($, e, next) => {
        // A failed hook is skipped: the tool would then edit the ISO-8859-1
        // file read as UTF-8 and destroy its accents.
        if (next.called) {
            return next(e);
        }

        return { deny: e.file_path + ': UTF-8 conversion failed, edit refused (' + (next.error.message ?? next.error.kind) + ')' };
    });

    on('prompt.attachment', { type: 'edited_text_file' }, async ($, e, next) => {
        if (await isOwnRestore($, e.text)) {
            return { text: null };
        }

        return next(e);
    });

    // Read decodes the file as UTF-8: ISO-8859-1 accents arrive as U+FFFD, and
    // Claude anchors an old_string on them that Edit would not find. The result is
    // rebuilt from the bytes, writing nothing to disk (no UTF-8 window, no opcache
    // or editor seeing the file change). Any doubtful case returns Read's result
    // as is.
    on('tool.call', { tool: ['Read'] }, async ($, e, next) => {
        return lock.run(e.file_path, async () => {
            const read = await next(e);
            if (read.deny !== undefined || read.isError || read.result.type !== 'text') {
                return read;
            }

            const { file } = read.result;
            if (!file.content.includes('�')) {
                return read;
            }

            const bytes = await readBytes($, e.file_path);
            const content = bytes === null ? null : rebuildContent(file, bytes);
            if (content === null) {
                return read;
            }

            return { result: { ...read.result, file: { ...file, content } }, context: read.context };
        });
    });
}
