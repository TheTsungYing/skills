#!/usr/bin/env bash
# Tests for secret-name-check.sh. Builds throwaway git repositories under the
# system temporary directory and compares the script's output with expectations.
#
# Usage:  bash secret-name-check.test.sh
# Needs:  bash, git, and the tools secret-name-check.sh needs. On Windows run it
#         from Git Bash.
# Exit:   0 when every assertion passes, 1 otherwise.

set -u

here=$(cd -- "$(dirname -- "$0")" && pwd)
script="$here/secret-name-check.sh"

work=$(mktemp -d) || { echo "cannot create a temporary directory"; exit 1; }
trap 'rm -rf -- "$work"' EXIT

pass=0
fail=0

ok() {
  pass=$((pass + 1))
}

bad() {
  fail=$((fail + 1))
  echo "FAIL: $1"
}

# expect_hit <output> <path>
expect_hit() {
  if printf '%s\n' "$1" | grep -qF "$(printf '\t%s' "$2")"; then
    ok
  else
    bad "expected a hit for $2"
  fi
}

# expect_no_hit <output> <path>
expect_no_hit() {
  if printf '%s\n' "$1" | grep -F "HIT" | grep -qF "$(printf '\t%s' "$2")"; then
    bad "unexpected hit for $2"
  else
    ok
  fi
}

# expect_line <output> <exact line> <description>
expect_line() {
  if printf '%s\n' "$1" | grep -qxF "$2"; then
    ok
  else
    bad "$3 (wanted line: $2; last line was: $(printf '%s\n' "$1" | tail -n 1))"
  fi
}

new_repo() {
  repo="$work/$1"
  mkdir -p "$repo"
  git -C "$repo" init -q
  git -C "$repo" config user.email test@example.invalid
  git -C "$repo" config user.name test
  git -C "$repo" config core.autocrlf false
}

touch_file() {
  mkdir -p "$(dirname -- "$repo/$1")"
  echo x > "$repo/$1"
}

# --- Name rules across tracked, untracked and ignored files -------------------

new_repo names
for f in src/app.ts tokenizer.py tokenizer_config.json password_reset.html \
         .env.example .env.sample src/token-utils.ts docs/tokens.md; do
  touch_file "$f"
done
git -C "$repo" add .
git -C "$repo" commit -qm init

printf '.env\nprivate/\nnode_modules/\n*.local\n' > "$repo/.gitignore"
for f in .env sub/.ENV.local private/prod.key node_modules/pkg/token.json \
         newdir/id_rsa api_token.json cfg/db-credentials.yml .npmrc a.tfvars \
         prod.env .envrc token deploy/service-account-prod.json keys/server.PEM \
         build/.env passwords.txt; do
  touch_file "$f"
done
# A tracked file that becomes secret-like must be reported too.
touch_file config/secrets.yaml
git -C "$repo" add config/secrets.yaml
git -C "$repo" commit -qm secrets

out=$(bash "$script" "$repo/src")
status=$?

[ "$status" -eq 0 ] && ok || bad "exit status should be 0, got $status"

for f in .env sub/.ENV.local private/prod.key newdir/id_rsa api_token.json \
         cfg/db-credentials.yml .npmrc a.tfvars prod.env .envrc token \
         deploy/service-account-prod.json keys/server.PEM passwords.txt \
         config/secrets.yaml; do
  expect_hit "$out" "$f"
done

for f in src/app.ts tokenizer.py tokenizer_config.json password_reset.html \
         .env.example .env.sample src/token-utils.ts docs/tokens.md \
         node_modules/pkg/token.json build/.env; do
  expect_no_hit "$out" "$f"
done

expect_line "$out" "CHECKED=24 HITS=15 SHOWN=15" "summary line for the names repository"

# --- A repository with nothing to report --------------------------------------

new_repo clean
touch_file README.md
touch_file src/main.c
git -C "$repo" add .
git -C "$repo" commit -qm init

out=$(bash "$script" "$repo")
expect_line "$out" "CHECKED=2 HITS=0 SHOWN=0" "summary line for the clean repository"

# --- Untracked paths that leave the repository --------------------------------

new_repo links
touch_file README.md
git -C "$repo" add .
git -C "$repo" commit -qm init
outside="$work/outside"
mkdir -p "$outside"
echo x > "$outside/notes.txt"

linked=no
if ln -s "$outside/notes.txt" "$repo/config" 2>/dev/null && [ -L "$repo/config" ]; then
  linked=yes
  out=$(bash "$script" "$repo")
  expect_hit "$out" "config"
  rm -f -- "$repo/config"
fi

if ln -s "$outside" "$repo/shared" 2>/dev/null && [ -L "$repo/shared" ]; then
  linked=yes
  out=$(bash "$script" "$repo")
  expect_hit "$out" "shared"
  rm -f -- "$repo/shared"
fi

if command -v cygpath >/dev/null 2>&1 && command -v cmd >/dev/null 2>&1; then
  if cmd //c "mklink /J $(cygpath -w "$repo/junction") $(cygpath -w "$outside")" >/dev/null 2>&1; then
    linked=yes
    out=$(bash "$script" "$repo")
    expect_hit "$out" "junction/"
    cmd //c "rmdir $(cygpath -w "$repo/junction")" >/dev/null 2>&1
  fi
fi

if [ "$linked" = no ]; then
  echo "SKIP: this system cannot create symbolic links or junctions; link checks did not run"
fi

# --- Failures must not look like a clean result -------------------------------

out=$(bash "$script" 2>&1)
status=$?
[ "$status" -eq 2 ] && ok || bad "missing argument should exit 2, got $status"
case "$out" in ERROR=*) ok ;; *) bad "missing argument should print ERROR=" ;; esac

out=$(bash "$script" "$work/does-not-exist" 2>&1)
status=$?
[ "$status" -eq 2 ] && ok || bad "missing directory should exit 2, got $status"
case "$out" in *CHECKED=*) bad "missing directory must not print CHECKED=" ;; *) ok ;; esac

mkdir -p "$work/plain"
out=$(bash "$script" "$work/plain" 2>&1)
status=$?
[ "$status" -eq 2 ] && ok || bad "non-repository should exit 2, got $status"
case "$out" in *CHECKED=*) bad "non-repository must not print CHECKED=" ;; *) ok ;; esac

new_repo broken
touch_file README.md
git -C "$repo" add .
git -C "$repo" commit -qm init
printf 'not an index' > "$repo/.git/index"
out=$(bash "$script" "$repo" 2>&1)
status=$?
[ "$status" -eq 2 ] && ok || bad "corrupt index should exit 2, got $status"
case "$out" in *CHECKED=*) bad "corrupt index must not print CHECKED=" ;; *) ok ;; esac

# --- More hits than the display limit -----------------------------------------

new_repo many
i=0
while [ "$i" -lt 205 ]; do
  touch_file "k/$i.pem"
  i=$((i + 1))
done
out=$(bash "$script" "$repo")
expect_line "$out" "CHECKED=205 HITS=205 SHOWN=200" "summary line when hits exceed the display limit"
shown=$(printf '%s\n' "$out" | grep -c '^HIT')
[ "$shown" -eq 200 ] && ok || bad "should print 200 HIT lines, printed $shown"

echo "passed=$pass failed=$fail"
[ "$fail" -eq 0 ]
