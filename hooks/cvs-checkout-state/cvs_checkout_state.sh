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
# SessionStart (startup, clear, compact): local state of the CVS checkouts found under
# CVS_STATE_ROOTS, read from disk in CVS/Entries, with no cvs command at all. A
# cvs -qn update would also see files behind the server, but it takes ~23 s on a large
# tree: too slow at every start. Entry by entry:
# - revision 0: added; revision -x: removed;
# - file missing from disk: deleted locally;
# - "Result of merge+date": conflict as long as the file keeps that date, as CVS judges
#   it; touched since, the conflict may have been resolved: modified;
# - "Result of merge", or a file date different from the recorded one: modified.
# Only the date counts: a touch, or a copy without -p, counts as a modification.
# Paths matching the Perl regex CVS_STATE_IGNORE (generated files rewritten by a local
# build, for instance) are ignored. A clean checkout injects nothing.

set -f   # the roots list holds paths: never expand it against the disk
CVS_STATE_ROOTS="${CVS_STATE_ROOTS:-${CLAUDE_PROJECT_DIR:-$PWD}}"
CVS_STATE_IGNORE="${CVS_STATE_IGNORE:-}"
export CVS_STATE_IGNORE
cat > /dev/null   # payload not needed: the matcher already filters on the source

STATE=""; SUMMARY=""
for R in $CVS_STATE_ROOTS; do
  R=${R%"${R##*[!/]}"}; [ -d "$R" ] || continue   # every trailing / removed
  # Perl in a single process: stat and date of ~35,000 files, 1 to 3 s on a cold cache.
  OUT=$(find -H "$R" \( -name .git -o -name node_modules \) -prune -o -path '*/CVS/Entries' -print0 2>/dev/null \
    | perl -e '
      my $root = shift; my (%n, @l); local $/ = "\0";
      my $ign = $ENV{CVS_STATE_IGNORE} // ""; my $re = length $ign ? qr/$ign/ : undef;
      while (my $e = <STDIN>) {
        chomp $e; (my $dir = $e) =~ s{/CVS/Entries$}{};
        open(my $fh, "<", $e) or next; local $/ = "\n";
        while (<$fh>) {
          next unless m{^/([^/]*)/([^/]*)/([^/]*)/};
          my ($f, $rev, $ts) = ("$dir/$1", $2, $3);
          next if $re && $f =~ $re;
          my $m = -e $f ? scalar(gmtime((stat _)[9])) : "";
          # After the "+": the file date at merge time, or a mark without a date (conflict).
          my $k = $rev eq "0" ? "added" : $rev =~ /^-/ ? "removed" : $m eq "" ? "deleted"
                : $ts =~ /\+(.*)/ ? ($1 eq $m || $1 !~ /\d/ ? "conflict" : "modified")
                : $ts =~ /^Result of merge/ || $m ne $ts ? "modified" : next;
          (my $rel = $f) =~ s{^\Q$root\E/+}{};
          $n{$k}++; push @l, [$k, $rel];
        }
      }
      exit unless %n;
      print join(", ", map { "$n{$_} $_" . ($n{$_} > 1 && $_ eq "conflict" ? "s" : "") } grep { $n{$_} } "conflict", "modified", "added", "removed", "deleted"), "\n";
      # shortcut: list capped at 20, conflicts first; the counts stay exact. Raise the cap if needed.
      my @s = sort { ($b->[0] eq "conflict") <=> ($a->[0] eq "conflict") || $a->[1] cmp $b->[1] } @l;
      print "  $_->[0]: $_->[1]\n" for @s[0 .. ($#s < 19 ? $#s : 19)];
      print "  ... and ", @s - 20, " more\n" if @s > 20;
    ' "$R")
  [ -n "$OUT" ] || continue
  STATE+=$'\n'"$R: $OUT"
  SUMMARY+="${SUMMARY:+; }${R##*/}: ${OUT%%$'\n'*}"
done

[ -n "$STATE" ] || exit 0
CTX="[CVS checkout] Local state read from CVS/Entries (no cvs command: files behind the server do not show)."
CTX+=" A modified, added or removed file is uncommitted work in progress: do not overwrite or restore it without the user's agreement."
CTX+=" A conflict is for the user to resolve in their CVS client before the file is touched.$STATE"
jq -n --arg c "$CTX" --arg m "[CVS checkout] $SUMMARY" \
  '{hookSpecificOutput: {hookEventName: "SessionStart", additionalContext: $c}, systemMessage: $m}'
exit 0
