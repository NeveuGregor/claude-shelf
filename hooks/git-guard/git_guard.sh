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
# PreToolUse Bash: refuses git commands that create commits or move them to or from a
# remote when they target a CVS checkout. Such a tree is versioned with CVS (see
# cvs-guard): git has no business recording or publishing it. A global deny rule
# "Bash(git commit *)" would block git in EVERY project; the hook's scope is the
# rule's scope, no wider.
#
# Scope, auto-detected: a directory belongs to a CVS checkout when it or one of its
# parents holds CVS/Root. GIT_GUARD_EXTRA_ROOTS adds trees that must be guarded but
# carry no CVS metadata (an export, a copy), separated by spaces.

GIT_GUARD_EXTRA_ROOTS="${GIT_GUARD_EXTRA_ROOTS:-}"

set -f   # roots and tokens are words, never globs

INPUT=$(cat)
CWD=$(jq -r '.cwd // empty' <<< "$INPUT")
CMD=$(jq -r '.tool_input.command // empty' <<< "$INPUT")
[ -n "$CWD" ] || CWD=$PWD

# An option may carry an argument (git -C <dir>, git -c <key=val>) before the
# subcommand. commit/push/pull also match a dashed form (`git commit-tree` writes a
# commit); the others do not, since `git merge-base` is a read.
grep -qE '(^|[;&|][[:space:]]*|&&[[:space:]]*)git([[:space:]]+-[^[:space:]]+([[:space:]]+[^-[:space:]][^[:space:]]*)?)*[[:space:]]+((commit|push|pull)([^[:alnum:]_]|$)|(merge|rebase|cherry-pick|revert|am)([^[:alnum:]_-]|$))' <<< "$CMD" \
  || exit 0

deny() {
  printf '%s\n' "git write command refused: $1. This tree is versioned with CVS, git must not record or publish it. git status, log and diff stay allowed." >&2
  exit 2
}

# True when $1 or one of its parents holds CVS/Root (every directory of a checkout
# has one; walking up also covers a new directory not yet added to CVS).
in_cvs_checkout() {
  local d=${1%/}
  while [ -n "$d" ]; do
    [ -f "$d/CVS/Root" ] && return 0
    d=${d%/*}
  done
  return 1
}

# Targets: the session directory, every absolute path in the command (git -C <dir>,
# cd <dir>, --work-tree=<dir>, a pathspec), and the relative argument of -C or cd,
# resolved against the session directory.
CMDH=${CMD//\~\//$HOME/}
CMDH=${CMDH//\$\{HOME\}/$HOME}
CMDH=${CMDH//\$HOME/$HOME}
TARGETS=("$CWD")
prev=""
while IFS= read -r t; do
  t=${t#[\"\']}; t=${t%[\"\']}
  v=${t#*=}
  case "$v" in
    /*) TARGETS+=("$v") ;;
    *) case "$prev" in -C|cd) [ -n "$v" ] && TARGETS+=("$CWD/$v") ;; esac ;;
  esac
  prev=$t
done < <(grep -oE "\"[^\"]*\"|'[^']*'|[^[:space:];&|()<>\"']+" <<< "$CMDH")

for p in "${TARGETS[@]}"; do
  r=$(realpath -m -- "$p" 2>/dev/null) || r=$p
  in_cvs_checkout "$r" && deny "$r is inside a CVS checkout"
  for root in $GIT_GUARD_EXTRA_ROOTS; do
    root=${root%/}
    case "$p" in "$root"|"$root"/*) deny "$p is under $root (GIT_GUARD_EXTRA_ROOTS)" ;; esac
    case "$r" in "$root"|"$root"/*) deny "$r is under $root (GIT_GUARD_EXTRA_ROOTS)" ;; esac
  done
done

# An extra root quoted anywhere in the command, a path with spaces included.
for root in $GIT_GUARD_EXTRA_ROOTS; do
  case "$CMDH" in *"${root%/}"*) deny "the command names ${root%/} (GIT_GUARD_EXTRA_ROOTS)" ;; esac
done

exit 0
