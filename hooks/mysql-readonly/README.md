# mysql-readonly

## Problem

To query a database, an agent goes looking for credentials: it reads the application's
configuration file, or puts `-u root -p…` on the command line, where the password lands
in the transcript and in `ps`. And once a `mysql` command is allowed, nothing stops the
next one from being a `DROP` or a `system` call.

## What it does

`mysql_readonly.sh` is a `PreToolUse` hook on `Bash`. For every command whose first
word is `mysql` (or a path ending in `/mysql`):

- **Explicit credentials** (`-u`, `-p`, grouped as in `-Bu root`, `--user`,
  `--password`, any `--defaults…` option) → `deny`.
- **A fully analysed read** → `allow`, rewritten to
  `/abs/path/mysql --defaults-extra-file=$CLAUDE_SECRETS_DIR/mysql-readonly.cnf …`.
  The recognised form is `mysql [-BNEt] [-D db | db] -e "<reads>" [db] [2>&1]`, where
  every statement starts with `SELECT`, `SHOW`, `DESC`, `DESCRIBE`, `EXPLAIN` or
  `WITH`. The absolute binary path bypasses a shell alias that would push
  `--defaults-extra-file` out of first position.
- **Anything else** → `deny`, with the expected form in the reason, so Claude rephrases
  on its own without prompting you: pipe, chaining, redirection, shell expansion,
  client commands (`system`, `\!`, `source`, `pager`…), write statements.
- A command that is not `mysql` gets no decision: the normal permission flow applies.

**No secret in the script.** The account lives in a MySQL option file inside the
secrets vault, which [`secrets-guard`](../secrets-guard/) makes unreadable to Claude.
`--defaults-extra-file` rather than `-u`/`-p` in the rewritten command: a password
there would be visible to every local account (`ps`) and sent back to Claude Code in
`updatedInput`; with an option file, only its path travels. Until the file exists,
`mysql` commands fail (file not found), which is the safe behaviour.

## Install

```bash
cp hooks/mysql-readonly/mysql_readonly.sh ~/.claude/hooks/
```

Merge `settings.snippet.json` into `~/.claude/settings.json` (its `PreToolUse` entry
into `hooks.PreToolUse`, its rule into `permissions.deny`). Requires `jq` and a
`mysql` (or MariaDB) client. Then, **by hand, never through Claude**:

1. Create a dedicated read-only account on the server, and check that it has no write
   privilege at all:

   ```sql
   CREATE USER 'claude_ro'@'localhost' IDENTIFIED BY '<password>';
   GRANT SELECT ON <database>.* TO 'claude_ro'@'localhost';
   ```

2. Put the credentials in an option file inside the vault, with your editor:

   ```bash
   mkdir -p ~/.claude-secrets && chmod 700 ~/.claude-secrets
   $EDITOR ~/.claude-secrets/mysql-readonly.cnf && chmod 600 ~/.claude-secrets/mysql-readonly.cnf
   ```

   ```ini
   [client]
   user=claude_ro
   password=<password>
   ```

3. Check the grants outside Claude — this must be refused by the server:

   ```bash
   mysql --defaults-extra-file=~/.claude-secrets/mysql-readonly.cnf -e "CREATE TABLE t_test (id INT);"
   ```

4. Liveness: ask Claude to run `mysql -e "SELECT 1;"`; it must answer `1`.

## Configuration

Set variables in the `env` block of `~/.claude/settings.json`.

| Variable | Default | Meaning |
|---|---|---|
| `CLAUDE_SECRETS_DIR` | `~/.claude-secrets` | The vault. The option file is `$CLAUDE_SECRETS_DIR/mysql-readonly.cnf`. Shared with secrets-guard, which protects that directory: one value covers both. The canary brick has its own `CANARY_SECRETS_DIR` (default `~/.claude-secrets/canary`): if you move the vault, move that one too. |

## Test

```bash
bash hooks/mysql-readonly/test.sh
```

## Threat model & limits

- **The real barrier is the `GRANT SELECT`.** The hook's analysis decides when it is
  safe to skip the permission prompt; it is not what makes writes impossible.
- `allow` short-circuits the permission flow and the auto-mode classifier, so it is
  only returned on a form analysed end to end. No pipe, even to `head`: the `allow`
  would cover the piped command too. Use `LIMIT`, `WHERE`, `GROUP BY`, `LEFT(col, N)`.
- The hook only sees commands that *start* with `mysql`. `cd x && mysql …`,
  `MYSQL_PWD=… mysql …`, `mariadb …` or `mysqldump …` get no decision and go through
  the normal permission flow, with whatever credentials the client finds on its own.
- **Keep credentials out of `~/.my.cnf`.** The client reads it *after*
  `--defaults-extra-file`: a `[client]` user or password there overrides the read-only
  account, and serves as is to every `mysql` the hook does not see.

## Pairs with

- [`secrets-guard`](../secrets-guard/): makes the vault, and so the option file,
  unreadable to Claude through Read, Grep and Bash.
