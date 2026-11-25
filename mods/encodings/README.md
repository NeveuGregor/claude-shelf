# encodings-mod

A Claude Code mod that lets Claude edit ISO-8859-1 files without corrupting them. It replaces the former `encoding_pre.sh`, `encoding_post.sh` and `encoding_stop.sh` hooks.

Tested with Claude Code 2.1.291.

## How it works

A `tool.call` hook wraps every `Edit` and `Write` call:

1. read the file's bytes;
2. if the file uses a legacy 8-bit encoding: rewrite it as UTF-8;
3. run the tool (permissions, the settings' `PreToolUse`/`PostToolUse` hooks, the tool itself);
4. in every case (success, denial, error): convert back to ISO-8859-1.

| File | Handling |
| :- | :- |
| Valid UTF-8 or ASCII | never touched |
| Contains a NUL byte (binary, UTF-16, UTF-32) | never touched |
| Anything else (ISO-8859-1, Windows-1252, `unknown-8bit`) | converted for the duration of the tool, then restored byte for byte |

Decoding is bijective: every byte Claude does not modify gets its value back. A character added outside ISO-8859-1 is transliterated (`—` becomes `-`, `’` becomes `'`, `€` becomes `EUR`, the oe ligature becomes `oe`, an emoji becomes `?`). Claude then receives a note after the tool result, and a line is shown in the transcript.

A second `tool.call` hook handles `Read`, without writing anything to disk: when the result contains U+FFFD and the file uses a legacy 8-bit encoding, the rendered content is rebuilt from the bytes (one code point per byte), that is, the text `Edit` and `Write` will see. Claude reads the real accents there and can anchor on them. Any doubtful case (truncated line, CRLF line ending, token cap, a result that is not text) returns the `Read` result as is.

## Structure

| File | Role |
| :- | :- |
| `hooks/register.ts` | Hook wiring and disk access (`$.fs`, `$.process`) |
| `hooks/charset.ts` | ISO-8859-1 detection, decoding and encoding (pure) |
| `hooks/transliterate.ts` | Transliteration table (pure) |
| `hooks/lock.ts` | Serialization of calls on the same file (pure) |
| `hooks/read.ts` | Reconstruction of the content rendered by `Read` (pure) |
| `tests/*.test.ts` | `claude plugin test` tests |

## Installation

For one session:

```bash
claude --plugin-dir /path/to/encodings
```

For all sessions, in `~/.claude/settings.json`:

```json
{ "env": { "CLAUDE_CODE_PLUGIN_DIRS": "/path/to/encodings" } }
```

## Development

```bash
claude plugin validate --strict .
claude plugin test
```

The first load with `--plugin-dir` generates `.claude-plugin/types/` (types for the installed version), which `tsconfig.json` uses for editor typing.

## Limitations

- The mod's writes go through `sh` (`base64 -d`, `mktemp`, `touch -r`, `cat`), because `$.fs.write` only writes UTF-8 and changes the modification time. These tools are present on Linux and macOS, not on Windows.
- The modification time is preserved on every write by the mod. Without that, Claude Code would refuse a Write or an Edit on the grounds that the file changed since it was read.
- `$.fs.read` is capped at 4 MiB: a larger file is not converted.
- If the Claude Code process dies during the tool, the file stays in UTF-8.
- Claude Code's `Edit` tool rewrites the file by renaming, which changes its inode. This behavior already existed with the bash hooks. The mod's own writes, on the other hand, are done in place.
- A `Read` slice (`offset`/`limit`) without any U+FFFD is not touched, even if the file is ISO-8859-1: a valid UTF-8 line from a mixed-encoding file is displayed there differently from how `Edit` will see it.

## Version note

Version 0.3.0: `Read` hook (`hooks/read.ts`, seven tests; lines without a trailing `\r`, like `Read`) added to Quentin's mod, who remains its author. The rest of the code is unchanged. In claude-shelf, this mod pairs with the ISO-8859-1 guard hooks (`hooks/iso-guards/`, published separately), which cover new files (ignored by the mod), U+FFFD in the written text, and writes made through Bash.
