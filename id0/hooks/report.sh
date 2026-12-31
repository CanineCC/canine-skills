#!/usr/bin/env bash
# ID0's hook for Claude Code. report.ps1 is its twin where Windows has no Git Bash.
#
# Claude Code runs it with what happened as its argument and the event's JSON on stdin:
#   key       ID0 answered next: the answer's reportKey works once, and is swapped here for this chat's own key
#   stopped, ended, waiting, failed, working       tells ID0, in the background, so the chat never waits
# In a chat with no key, every chat that never asked ID0 for work, it does nothing. It says nothing, and it never fails the chat: it exits 0.

report="${1:-}"
payload="$(cat)"
[ -n "${CLAUDE_PLUGIN_DATA:-}" ] || exit 0

# Only a name of this form, so it can name no other file than one in the folder below.
chat="$(printf '%s' "$payload" | grep -oE '"session_id"[[:space:]]*:[[:space:]]*"[^"]*"' | head -n 1 | sed -E 's/.*"([^"]*)"$/\1/')"
printf '%s' "$chat" | grep -qE '^[A-Za-z0-9_-]{1,100}$' || exit 0

address="https://app.id0.canine.dev/api/session-report"
folder="$CLAUDE_PLUGIN_DATA/sessions"
kept="$folder/$chat"
umask 077

# The key goes to curl on its standard input: on a command line, everybody on the machine could read it.
send() { printf 'header = "Authorization: Bearer %s"\n' "$1" | curl -s -m 5 -K - "${@:4}" --data-raw "$3" "$2" 2>/dev/null; }

post() {
  send "$1" "$2" "$3"
  # A company's own certificate: Claude Code is told of it here, and curl is not.
  if [ $? = 60 ] && [ -f "${NODE_EXTRA_CA_CERTS:-}" ]; then send "$1" "$2" "$3" --cacert "$NODE_EXTRA_CA_CERTS"; fi
}

keep() { printf '%s %s\n' "$1" "$2" > "$kept.new" 2>/dev/null && mv -f "$kept.new" "$kept" 2>/dev/null; }

if [ "$report" = key ]; then
  once="$(printf '%s' "$payload" | grep -oE 'reportKey[\\]*"[[:space:]]*:[[:space:]]*[\\]*"[A-Za-z0-9_-]{43}' | head -n 1 | tail -c 44 | tr -d '\n')"
  once="${once: -43}"
  [ ${#once} = 43 ] || exit 0
  mkdir -p "$folder" 2>/dev/null && chmod 700 "$folder" 2>/dev/null || exit 0
  find "$folder" -type f -mtime +30 -exec rm -f {} + 2>/dev/null
  mine="$(post "$once" "$address/key" "")"
  printf '%s' "$mine" | grep -qE '^[A-Za-z0-9_-]{43}$' && keep 0 "$mine"
  exit 0
fi

[ -f "$kept" ] || exit 0
read -r number mine < "$kept"
case "$number" in ''|*[!0-9]*) exit 0;; esac
number=$((number + 1))
keep "$number" "$mine"
said="$number $report"
if [ "$report" = failed ]; then
  why="$(printf '%s' "$payload" | grep -oE '"error"[[:space:]]*:[[:space:]]*"[a-z_]{1,40}"' | head -n 1 | sed -E 's/.*"([^"]*)"$/\1/')"
  said="$said${why:+ $why}"
fi
# It outlives the chat it tells of: a window that closes ends what it started, unless that does not hear it.
( trap '' HUP; post "$mine" "$address" "$said" ) >/dev/null 2>&1 </dev/null &
exit 0
