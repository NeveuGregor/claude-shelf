#!/bin/bash
# This file is part of claude-shelf.
#
# claude-shelf - A library of building blocks for Claude Code.
#
# @author    Neveu Grégor <contact.neveugregor@proton.me>
# @copyright 2026 Neveu Grégor
# @license   CeCILL-B Free Software License Agreement
#
# Governed by the CeCILL-B license under French law — http://www.cecill.info
#
# PreToolUse Read|Grep|Bash: refuses any access to sensitive files, whatever the tool:
# the secrets vault, private keys, common credential files, dotenv files. Credentials
# reach a tool through a dedicated hook (see mysql-readonly), never through the model.
#
# Threat model: a text filter. It stops a model mistake (`cat` of a key), not a
# deliberate bypass (glob, variable, encoding). It only ever refuses: it never returns
# `allow`, so the normal permission flow keeps the last word.

CLAUDE_SECRETS_DIR="${CLAUDE_SECRETS_DIR:-$HOME/.claude-secrets}"
# Protected files, matched on every path of the target: an exact name (id_rsa), a path
# suffix (.aws/credentials) or a glob (*.p12). A template (name.example) does not match.
SECRETS_GUARD_FILES="${SECRETS_GUARD_FILES:-id_rsa id_dsa id_ecdsa id_ed25519 *.p12 *.pfx .pgpass .my.cnf .netrc .git-credentials .htpasswd .aws/credentials .docker/config.json .kube/config credentials.json env.local}"
# Added to the list above, so extending it never means restating the defaults.
SECRETS_GUARD_EXTRA_FILES="${SECRETS_GUARD_EXTRA_FILES:-}"

set -f   # list entries are patterns for `case`, never expanded against the disk

INPUT=$(cat)

# Every field that can target a file, depending on the tool:
#  - Read/Edit/Write : .tool_input.file_path
#  - Notebook        : .tool_input.notebook_path
#  - Grep            : .tool_input.path and .tool_input.glob
#  - Bash            : .tool_input.command
TARGET=$(jq -r '
  [ .tool_input.file_path,
    .tool_input.notebook_path,
    .tool_input.path,
    .tool_input.glob,
    .tool_input.command ]
  | map(select(. != null)) | join(" ")
' <<< "$INPUT")

deny() {
  printf '%s\n' "$1" >&2
  exit 2
}

# The vault. The `deny Read(~/.claude-secrets/**)` permission rule only covers the
# built-in file tools: a `cat` of the vault run in Bash went through. Matched by its
# full path, and by its name as a path component whatever the prefix (~, $HOME,
# absolute, relative after a cd).
VAULT=${CLAUDE_SECRETS_DIR%/}
VAULT_NAME=${VAULT##*/}
case "$TARGET" in *"$VAULT"*) deny "Access refused to the secrets vault ($CLAUDE_SECRETS_DIR)." ;; esac

# Words of the target, split on shell punctuation: each one may be a path. A name
# matches alone or followed by a character that cannot continue a name (a glob `*`,
# `~`…), so `id_rsa*` is refused while `id_rsa.pub` and `x.example` pass.
while IFS= read -r tok; do
  [ -n "$tok" ] || continue
  case "/$tok/" in
    */"$VAULT_NAME"/*|*/"$VAULT_NAME"[!.[:alnum:]_-]*) deny "Access refused to the secrets vault ($CLAUDE_SECRETS_DIR)." ;;
  esac
  for f in $SECRETS_GUARD_FILES $SECRETS_GUARD_EXTRA_FILES; do
    case "$tok" in
      $f|*/$f|$f[!.[:alnum:]_-]*|*/$f[!.[:alnum:]_-]*) deny "Access refused to a credential file (\`$tok\` matches \`$f\` in SECRETS_GUARD_FILES). Credentials never go through the model; a .example template stays readable." ;;
    esac
  done
done < <(tr -s '[:space:];|&()<>"'"'"'`=$:,{}' '\n' <<< "$TARGET")

# Dotenv files, variants included (.env.local, .env.example...), anywhere. The
# `deny Read(//**/.env)` rule does not see a `cat .env` once rewritten by another
# hook (e.g. a token-saving proxy); this filter reads the original command. A glob
# (.e*) or a recursive read still gets through: only a sandbox would close that path.
if grep -qE '(^|[^[:alnum:]_])\.env([^[:alnum:]_]|$)' <<< "$TARGET"; then
  deny "Access refused to dotenv files (variants and templates included)."
fi

# No match: let the normal permission flow carry on.
exit 0
