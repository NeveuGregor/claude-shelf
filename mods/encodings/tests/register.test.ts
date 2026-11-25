import { expect, test } from 'claude-code/testing';

const FILE = '/work/legacy.php';

// "<?php // Caf" + e acute, in ISO-8859-1
const LATIN1 = Uint8Array.from([...new TextEncoder().encode('<?php // Caf'), 0xE9]);

type Disk = Map<string, Uint8Array>;

type Calls = { writes: number; runs: number };

/**
 * Simulates the disk and the Edit tool: the tool reads the file as UTF-8 the
 * way Claude Code does, and fails if old_string is not found.
 */
function stubDisk(on: Parameters<Parameters<typeof test>[1]>[1], disk: Disk, calls: Calls): void {
    const decoder = new TextDecoder();
    const encoder = new TextEncoder();
    on('fs.read', ($, e) => {
        const bytes = disk.get(e.path);
        if (bytes === undefined) {
            return { deny: 'ENOENT' };
        }

        return { value: e.as === 'bytes' ? { base64: bytes.toBase64() } : decoder.decode(bytes) };
    });
    on('fs.write', ($, e) => {
        calls.writes += 1;
        disk.set(e.path, encoder.encode(e.text));

        return { value: undefined };
    });
    on('process.run', ($, e) => {
        calls.runs += 1;
        disk.set(e.argv[4] ?? '', Uint8Array.fromBase64(e.init?.stdin ?? ''));

        return { value: { exitCode: 0, stdout: '', stderr: '' } };
    });
    on('ui.log', () => ({ value: undefined }));
    on('tool.call', ($, e) => {
        if (e.tool === 'Write') {
            disk.set(e.file_path, encoder.encode(e.content));

            return { result: 'written' };
        }
        if (e.tool === 'Read') {
            // Like Read: UTF-8 decoding (U+FFFD for an invalid byte), lines from offset to limit.
            const lines = decoder.decode(disk.get(e.file_path)).split('\n').map((line) => line.replace(/\r$/, ''));
            const start = e.offset ?? 1;
            const slice = lines.slice(start - 1, e.limit === undefined ? undefined : start - 1 + e.limit);

            return {
                result: {
                    type: 'text',
                    file: { filePath: e.file_path, content: slice.join('\n'), numLines: slice.length, startLine: start, totalLines: lines.length },
                },
            };
        }
        if (e.tool !== 'Edit') {
            return { result: 'ignored' };
        }
        const text = decoder.decode(disk.get(e.file_path));
        if (!text.includes(e.old_string)) {
            return { result: 'String to replace not found', isError: true };
        }
        disk.set(e.file_path, encoder.encode(text.replace(e.old_string, e.new_string)));

        return { result: 'edited' };
    });
}

test('ISO-8859-1: edited as UTF-8 then put back in ISO-8859-1', async ($, on) => {
    const disk: Disk = new Map([[FILE, LATIN1]]);
    const calls = { writes: 0, runs: 0 };
    stubDisk(on, disk, calls);

    const out = await $.tool.call({ tool: 'Edit', file_path: FILE, old_string: 'Café', new_string: 'Thé', replace_all: false });

    expect(out.result).toBe('edited');
    expect(Array.from(disk.get(FILE) ?? [])).toEqual([...new TextEncoder().encode('<?php // Th'), 0xE9]);
    expect(out.context).toBeUndefined();
});

test('ISO-8859-1: transliteration reported to Claude', async ($, on) => {
    const disk: Disk = new Map([[FILE, LATIN1]]);
    stubDisk(on, disk, { writes: 0, runs: 0 });

    const out = await $.tool.call({ tool: 'Edit', file_path: FILE, old_string: 'Café', new_string: 'a — b', replace_all: false });

    expect(new TextDecoder().decode(disk.get(FILE))).toBe('<?php // a - b');
    expect(out.context?.[0]).toMatch(/1 character\(s\)/);
});

test('ISO-8859-1: restored even when the tool fails', async ($, on) => {
    const disk: Disk = new Map([[FILE, LATIN1]]);
    stubDisk(on, disk, { writes: 0, runs: 0 });

    const out = await $.tool.call({ tool: 'Edit', file_path: FILE, old_string: 'absent', new_string: 'x', replace_all: false });

    expect(out.isError).toBe(true);
    expect(Array.from(disk.get(FILE) ?? [])).toEqual(Array.from(LATIN1));
});

test('UTF-8: never rewritten by the mod', async ($, on) => {
    const disk: Disk = new Map([[FILE, new TextEncoder().encode('<?php // Café')]]);
    const calls = { writes: 0, runs: 0 };
    stubDisk(on, disk, calls);

    await $.tool.call({ tool: 'Edit', file_path: FILE, old_string: 'Café', new_string: 'Thé —', replace_all: false });

    expect(new TextDecoder().decode(disk.get(FILE))).toBe('<?php // Thé —');
    expect(calls).toEqual({ writes: 0, runs: 0 });
});

test('UTF-16: never touched', async ($, on) => {
    const utf16 = Uint8Array.from([0xFF, 0xFE, 0x41, 0x00]);
    const disk: Disk = new Map([[FILE, utf16]]);
    const calls = { writes: 0, runs: 0 };
    stubDisk(on, disk, calls);

    await $.tool.call({ tool: 'Edit', file_path: FILE, old_string: 'zzz', new_string: 'x', replace_all: false });

    expect(calls).toEqual({ writes: 0, runs: 0 });
    expect(Array.from(disk.get(FILE) ?? [])).toEqual(Array.from(utf16));
});

test('Write of a new file: left in UTF-8', async ($, on) => {
    const disk: Disk = new Map();
    const calls = { writes: 0, runs: 0 };
    stubDisk(on, disk, calls);

    await $.tool.call({ tool: 'Write', file_path: FILE, content: 'café' });

    expect(new TextDecoder().decode(disk.get(FILE))).toBe('café');
    expect(calls).toEqual({ writes: 0, runs: 0 });
});

test('Write on an ISO-8859-1 file: stays ISO-8859-1', async ($, on) => {
    const disk: Disk = new Map([[FILE, LATIN1]]);
    stubDisk(on, disk, { writes: 0, runs: 0 });

    await $.tool.call({ tool: 'Write', file_path: FILE, content: 'à é' });

    expect(Array.from(disk.get(FILE) ?? [])).toEqual([0xE0, 0x20, 0xE9]);
});

const NOTE = 'Note: ' + FILE + ' was modified, either by the user or by a linter.';

test('modification note caused only by the mod: suppressed', async ($, on) => {
    const disk: Disk = new Map([[FILE, LATIN1]]);
    stubDisk(on, disk, { writes: 0, runs: 0 });
    on('prompt.attachment', ($, e) => ({ text: e.text }));

    await $.tool.call({ tool: 'Edit', file_path: FILE, old_string: 'Café', new_string: 'Thé', replace_all: false });
    const out = await $.prompt.attachment({ type: 'edited_text_file', text: NOTE, origin: { kind: 'engine' } });

    expect(out.text).toBe(null);
});

test('note after an outside modification: kept', async ($, on) => {
    const disk: Disk = new Map([[FILE, LATIN1]]);
    stubDisk(on, disk, { writes: 0, runs: 0 });
    on('prompt.attachment', ($, e) => ({ text: e.text }));

    await $.tool.call({ tool: 'Edit', file_path: FILE, old_string: 'Café', new_string: 'Thé', replace_all: false });
    disk.set(FILE, new TextEncoder().encode('edited by a human'));
    const out = await $.prompt.attachment({ type: 'edited_text_file', text: NOTE, origin: { kind: 'engine' } });

    expect(out.text).toBe(NOTE);
});

test('note on a file the mod did not rewrite: kept', async ($, on) => {
    const disk: Disk = new Map([[FILE, new TextEncoder().encode('<?php // Café')]]);
    stubDisk(on, disk, { writes: 0, runs: 0 });
    on('prompt.attachment', ($, e) => ({ text: e.text }));

    await $.tool.call({ tool: 'Edit', file_path: FILE, old_string: 'Café', new_string: 'Thé', replace_all: false });
    const out = await $.prompt.attachment({ type: 'edited_text_file', text: NOTE, origin: { kind: 'engine' } });

    expect(out.text).toBe(NOTE);
});

test('conversion failed: tool denied, file intact', async ($, on) => {
    const disk: Disk = new Map([[FILE, LATIN1]]);
    let edited = false;
    on('fs.read', () => ({ value: { base64: LATIN1.toBase64() } }));
    on('process.run', () => ({ value: { exitCode: 1, stdout: '', stderr: 'disk full' } }));
    on('tool.call', () => {
        edited = true;

        return { result: 'edited' };
    });

    const out = await $.tool.call({ tool: 'Edit', file_path: FILE, old_string: 'Café', new_string: 'Thé', replace_all: false });

    expect(out.deny).toMatch(/disk full/);
    expect(edited).toBe(false);
    expect(disk.get(FILE)).toBe(LATIN1);
});

const contentOf = (out: { result?: unknown }): string | undefined => (out.result as { file?: { content?: string } }).file?.content;

// Each character of `text` is a byte (U+0000 to U+00FF).
const latin1 = (text: string): Uint8Array => Uint8Array.from(text, (char) => char.charCodeAt(0));

test('Read ISO-8859-1: accents rendered, nothing written to disk', async ($, on) => {
    const disk: Disk = new Map([[FILE, LATIN1]]);
    const calls = { writes: 0, runs: 0 };
    stubDisk(on, disk, calls);

    const out = await $.tool.call({ tool: 'Read', file_path: FILE });

    expect(contentOf(out)).toBe('<?php // Café');
    expect(calls).toEqual({ writes: 0, runs: 0 });
    expect(Array.from(disk.get(FILE) ?? [])).toEqual(Array.from(LATIN1));
});

test('Read ISO-8859-1: offset and limit slice', async ($, on) => {
    const disk: Disk = new Map([[FILE, latin1('a\nb é\nc ü\nd')]]);
    stubDisk(on, disk, { writes: 0, runs: 0 });

    const out = await $.tool.call({ tool: 'Read', file_path: FILE, offset: 2, limit: 2 });

    expect(contentOf(out)).toBe('b é\nc ü');
});

test('Read ISO-8859-1 with CRLF: accents rendered, lines without \\r like Read', async ($, on) => {
    const disk: Disk = new Map([[FILE, latin1('a\r\nb é\r\nc')]]);
    stubDisk(on, disk, { writes: 0, runs: 0 });

    const out = await $.tool.call({ tool: 'Read', file_path: FILE });

    expect(contentOf(out)).toBe('a\nb é\nc');
});

test('Read UTF-8 with a legitimate U+FFFD: returned as is', async ($, on) => {
    const disk: Disk = new Map([[FILE, new TextEncoder().encode('a � b é')]]);
    const calls = { writes: 0, runs: 0 };
    stubDisk(on, disk, calls);

    const out = await $.tool.call({ tool: 'Read', file_path: FILE });

    expect(contentOf(out)).toBe('a � b é');
    expect(calls).toEqual({ writes: 0, runs: 0 });
});

test('Read: truncated line or lines that do not match up, returned as is', async ($, on) => {
    on('fs.read', () => ({ value: { base64: LATIN1.toBase64() } }));
    on('tool.call', () => ({
        result: { type: 'text', file: { filePath: FILE, content: '<?php // �', numLines: 1, startLine: 1, totalLines: 1 } },
    }));

    const out = await $.tool.call({ tool: 'Read', file_path: FILE });

    expect(contentOf(out)).toBe('<?php // �');
});

test('Read of a result that is not text: returned as is', async ($, on) => {
    let reads = 0;
    on('fs.read', () => {
        reads += 1;

        return { value: { base64: LATIN1.toBase64() } };
    });
    on('tool.call', () => ({ result: { type: 'image', file: { base64: '', type: 'image/png', originalSize: 0 } } }));

    const out = await $.tool.call({ tool: 'Read', file_path: FILE });

    expect((out.result as { type: string }).type).toBe('image');
    expect(reads).toBe(0);
});

test('Read failure: error returned as is', async ($, on) => {
    on('tool.call', () => ({ result: 'File does not exist.', isError: true }));

    const out = await $.tool.call({ tool: 'Read', file_path: FILE });

    expect(out.isError).toBe(true);
});
