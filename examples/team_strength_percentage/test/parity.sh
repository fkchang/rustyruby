#!/bin/sh
# Run from the app directory with the original Ruby script and compiled CLI.
set -eu
original=${1:?supply the original team.rb path}
binary=${2:-./team}
tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT
check() {
  printf '%s\n' "$@" > "$tmp/input"
  "${RUBY:-ruby}" "$original" < "$tmp/input" > "$tmp/reference" 2> "$tmp/reference.err"
  "$binary" < "$tmp/input" > "$tmp/native" 2> "$tmp/native.err"
  diff -u "$tmp/reference" "$tmp/native"
  diff -u "$tmp/reference.err" "$tmp/native.err"
}
check done 0
check Ada 1.25 Ada 0.5 done 1
check Ada 1.25 Cy 0.5 done 0.5
check Zed 1 done 0
check done 5
check Basil 0.333 done 0.25
echo "All six CLI transcripts match."
