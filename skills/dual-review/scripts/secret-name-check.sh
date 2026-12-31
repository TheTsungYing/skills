#!/usr/bin/env bash
# Lists files in a git repository whose names look like secrets, plus untracked
# paths that resolve outside the repository (symbolic links, Windows junctions).
#
# Usage:   secret-name-check.sh <repository-root>
# Needs:   bash, git, awk, grep, sort, tr, realpath. Tested on Linux, macOS, and
#          Git Bash on Windows.
# Output:  one line per hit:  HIT<TAB><reason><TAB><path>
#          last line:         CHECKED=<files examined> HITS=<hits> SHOWN=<hits printed>
#          on failure:        ERROR=<message>, exit status 2
#
# The check reads file names only. It never opens a file and never follows a link
# to read its target. A missing CHECKED line means the check did not finish.
#
# Not covered: file contents, files inside nested git repositories or submodules,
# and dependency or build directories (see SKIP below).

set -u

MAX_SHOWN=200
SKIP='(^|/)(node_modules|vendor|\.venv|venv|dist|build|target|\.git)/'

root=${1:-}
if [ -z "$root" ]; then
  echo "ERROR=usage: secret-name-check.sh <repository-root>"
  exit 2
fi
if ! cd -- "$root" 2>/dev/null; then
  echo "ERROR=cannot enter directory: $root"
  exit 2
fi
if ! top=$(git rev-parse --show-toplevel 2>/dev/null); then
  echo "ERROR=not a git repository: $root"
  exit 2
fi
if ! cd -- "$top" 2>/dev/null; then
  echo "ERROR=cannot enter repository root: $top"
  exit 2
fi
if ! real_top=$(realpath -- . 2>/dev/null); then
  echo "ERROR=realpath is not available"
  exit 2
fi

tmp=$(mktemp -d 2>/dev/null) || { echo "ERROR=cannot create a temporary directory"; exit 2; }
trap 'rm -rf -- "$tmp"' EXIT

# Writes the paths printed by "git ls-files <args>" to <file>, one per line.
# A git failure must stop the check: an empty list would read as "no hits".
list_files() {
  out=$1
  shift
  if ! git ls-files -z "$@" > "$out.raw" 2>/dev/null; then
    echo "ERROR=git ls-files failed: $*"
    exit 2
  fi
  tr '\0' '\n' < "$out.raw" > "$out"
}

# Copies <in> to <out> without paths under dependency or build directories.
# grep exits 1 when nothing is left, which is a valid result here.
drop_skipped() {
  grep -vE "$SKIP" "$1" > "$2"
  status=$?
  if [ "$status" -gt 1 ]; then
    echo "ERROR=filtering the file list failed"
    exit 2
  fi
}

list_files "$tmp/tracked"
list_files "$tmp/others" --others --exclude-standard
list_files "$tmp/ignored" --others --ignored --exclude-standard

# Untracked files that are not ignored: the Codex plugin reads these directly.
drop_skipped "$tmp/others" "$tmp/untracked"

# Every file Codex can reach in the working tree: tracked, untracked and ignored.
cat "$tmp/tracked" "$tmp/others" "$tmp/ignored" > "$tmp/combined"
drop_skipped "$tmp/combined" "$tmp/filtered"
if ! sort -u "$tmp/filtered" > "$tmp/all"; then
  echo "ERROR=sorting the file list failed"
  exit 2
fi

checked=$(grep -c '' "$tmp/all" || true)

# Name-based rules. Matching is case-insensitive.
awk '
function hit(reason) { printf "HIT\t%s\t%s\n", reason, path }
BEGIN {
  n = split("secret secrets credential credentials token tokens password passwords", k, " ")
  for (i = 1; i <= n; i++) kw[k[i]] = 1
  n = split("json yaml yml toml ini cfg conf properties xml txt", d, " ")
  for (i = 1; i <= n; i++) dataext[d[i]] = 1
  n = split("pem key p12 pfx jks keystore kdbx tfvars tfstate", s, " ")
  for (i = 1; i <= n; i++) keyext[s[i]] = 1
}
{
  path = $0
  base = tolower(path)
  sub(/^.*\//, "", base)
  if (base == "") next

  if (base ~ /^\.env\.(example|sample|template|dist)$/) next
  if (base == ".env" || base ~ /^\.env\./ || base == ".envrc" || base ~ /.\.env$/) { hit("env file"); next }
  if (base == ".npmrc" || base == ".netrc" || base == ".pypirc") { hit("credential config"); next }
  if (base ~ /^id_(rsa|ed25519|ecdsa|dsa)/) { hit("ssh key"); next }
  if (base ~ /^service-account.*\.json$/) { hit("service account key"); next }

  stem = base
  sub(/^\./, "", stem)
  ext = ""
  if (match(stem, /\.[^.]*$/)) {
    ext = substr(stem, RSTART + 1)
    stem = substr(stem, 1, RSTART - 1)
  }
  if (ext in keyext) { hit("key or state file"); next }

  if (ext == "" || (ext in dataext)) {
    m = split(stem, seg, /[._-]/)
    if (m > 0 && ((seg[1] in kw) || (seg[m] in kw))) { hit("secret-like name"); next }
  }
}
' "$tmp/all" > "$tmp/hits"
status=$?
if [ "$status" -ne 0 ]; then
  echo "ERROR=matching file names failed (awk exit status $status)"
  exit 2
fi

# Untracked paths that are links, or that sit under a directory resolving outside
# the repository. Only the path is inspected; the target is never read.
: > "$tmp/dirs"
while IFS= read -r p; do
  [ -n "$p" ] || continue
  if [ -L "$p" ]; then
    printf 'HIT\t%s\t%s\n' "symbolic link" "$p" >> "$tmp/hits"
    continue
  fi
  case "$p" in
    */*) printf '%s\n' "${p%/*}" >> "$tmp/dirs" ;;
  esac
done < "$tmp/untracked"

sort -u "$tmp/dirs" | while IFS= read -r dir; do
  [ -n "$dir" ] || continue
  if ! real=$(realpath -- "$dir" 2>/dev/null); then
    printf 'HIT\t%s\t%s\n' "directory cannot be resolved" "$dir/"
    continue
  fi
  case "$real" in
    "$real_top"|"$real_top"/*) ;;
    *) printf 'HIT\t%s\t%s\n' "directory resolves outside the repository" "$dir/" ;;
  esac
done >> "$tmp/hits"

hits=$(grep -c '' "$tmp/hits" || true)
shown=$hits
if [ "$hits" -gt "$MAX_SHOWN" ]; then
  shown=$MAX_SHOWN
fi
head -n "$MAX_SHOWN" "$tmp/hits"
echo "CHECKED=$checked HITS=$hits SHOWN=$shown"
