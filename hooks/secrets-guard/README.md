# secrets-guard

## Problem

`permissions.deny` rules such as `Read(//**/.env)` only cover the built-in file tools.
The same file read through Bash (`cat`, `grep`, `head`) goes straight through, and a
hook that rewrites commands (a token-saving proxy, for instance) can hide the original
path from the rule. A credential that reaches the model ends up in the transcript, in
logs, sometimes in a commit.

## What it does

`secrets_guard.sh` is a `PreToolUse` hook on `Read|Grep|Bash`. It looks at every field
that can target a file — `file_path`, `notebook_path`, Grep's `path` and `glob`, the
Bash `command` — and refuses (exit 2) when it names:

- **the secrets vault** `CLAUDE_SECRETS_DIR` (default `~/.claude-secrets`), matched by
  its full path and by its name as a path component, whatever the prefix (`~`,
  `$HOME`, absolute, relative after a `cd`). Other bricks keep their secrets there:
  the canary's salted hashes, the mysql-readonly option file;
- **a protected file** from `SECRETS_GUARD_FILES` + `SECRETS_GUARD_EXTRA_FILES`: SSH
  private keys (`id_rsa`, `id_ed25519`…), PKCS#12 bundles, `.pgpass`, `.my.cnf`,
  `.netrc`, `.git-credentials`, `.htpasswd`, `.aws/credentials`,
  `.docker/config.json`, `.kube/config`, `credentials.json`, `env.local`. A template
  (`env.local.example`) and a public key (`id_rsa.pub`) stay readable;
- **a dotenv file** (`.env`, `.env.local`, `.env.production`…), templates included
  (`.env.example` holds real values too often). `.envrc` and `process.env` pass.

It never returns `allow`: when nothing matches, the normal permission flow carries on.

## Install

```bash
cp hooks/secrets-guard/secrets_guard.sh ~/.claude/hooks/
mkdir -p ~/.claude-secrets && chmod 700 ~/.claude-secrets
```

Then merge `settings.snippet.json` into `~/.claude/settings.json`: its `PreToolUse`
entry into `hooks.PreToolUse`, its rules into `permissions.deny`. The rule
`Read(~/.claude-secrets/**)` and the hook cover each other: the rule for the built-in
tools (Glob included), the hook for Bash. Requires `jq`.

## Configuration

Set variables in the `env` block of `~/.claude/settings.json`.

| Variable | Default | Meaning |
|---|---|---|
| `CLAUDE_SECRETS_DIR` | `~/.claude-secrets` | The vault. Give it a distinctive name: it is matched as a path component anywhere (a vault called `secrets` would block every path containing `/secrets/`). If you move it, update the `Read(...)` rule to match, and move `CANARY_SECRETS_DIR` of the canary brick inside it (its own default, `~/.claude-secrets/canary`, does not follow this variable): otherwise the canary hashes end up outside this guard. |
| `SECRETS_GUARD_FILES` | see above | Space-separated entries, each an exact name (`id_rsa`), a path suffix (`.aws/credentials`) or a glob (`*.p12`), matched on every path of the target. Overriding it replaces the defaults. |
| `SECRETS_GUARD_EXTRA_FILES` | empty | Entries added to the list, e.g. `wp-config.php config/database.yml`. Prefer this to overriding the defaults. |

Left out of the defaults on purpose, because they are read legitimately often: `*.pem`
(public certificates), `*.key` (matches `jq '.key'` and `event.key` in commands),
`.npmrc` (registry checks). Add them to `SECRETS_GUARD_EXTRA_FILES` if they hold
secrets on your machine.

## Test

```bash
bash hooks/secrets-guard/test.sh
```

## Threat model & limits

- **A text filter stops model mistakes, not a deliberate bypass.** A glob (`cat ~/.ss*/id_*`),
  a variable, an encoding or a recursive read (`grep -r`) gets through. Only an OS
  sandbox closes those paths.
- The hook never returns `allow` on a command it has not fully analysed — it never
  returns `allow` at all — so it cannot short-circuit the permission flow or the
  auto-mode classifier.
- A mere mention is enough to refuse: a `grep` pattern, an `echo`, a commit message
  that names a protected file. To check that such a file exists, list its directory
  without naming it (`ls -a dir/`). Text that must name it goes through Edit or Write.
- Edit and Write are not covered: the hook guards reading. Add them to the matcher if
  you also want to stop writes.

## Pairs with

- [`mysql-readonly`](../mysql-readonly/): keeps its MySQL option file in the vault this
  guard protects.
- [`canary`](../canary/): stores its salted hashes in `~/.claude-secrets/canary`, inside
  the vault.
