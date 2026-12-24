#!/bin/bash
# Called by ./run compare. Do not move or update the user's checkout.
set -euo pipefail
[[ $(uname) == Darwin ]] || { echo 'The comparison uses macOS WebKit and libproc.' >&2; exit 1; }
root=$(git rev-parse --show-toplevel)
base=5570895c375bc006efc3ad17e9d84a34aead0dbd
pr=fc1987e6186de5a05d48990c400c6916a285df0d
for rev in "$base" "$pr"; do
  git cat-file -e "$rev^{commit}" || { echo 'Fetch main and pull/6/head from fkchang/rustyruby first.' >&2; exit 1; }
done
session=$(mktemp -d /tmp/rl-bench.XXXXXX)
trap 'ruby -rfileutils -e "FileUtils.remove_entry_secure(ARGV.fetch(0))" "$session"' EXIT
export BASE="$session/base" PR="$session/pr" FEED="$session/feed"
mkdir "$BASE" "$PR"
git -C "$root" archive "$base:examples/chat_canvas" |tar -x -C "$BASE"
git -C "$root" archive "$pr:examples/chat_canvas" |tar -x -C "$PR"
app="$root/examples/chat_canvas"
export WEB_VIEWER="${WEB_VIEWER:-$app/.build/target/debug/rustyruby_program}"
[[ -x $WEB_VIEWER ]] || { echo 'Run bin/redleader build first.' >&2; exit 1; }
export SW_RUBY="${SW_RUBY:-ruby}"
# The frozen trees have no .build directory. Activate the installed checkout
# gems for the Ruby server without changing the distributed app.
export BENCH_ACTIVATE="$app/activate.rb"
export PYTHONDONTWRITEBYTECODE=1
clang -O2 bench/feed.c -o "$FEED"
export OUTPUT="${OUTPUT:-$PWD/target/results-$(date +%Y%m%d-%H%M%S)}"
mkdir -p "$OUTPUT"
echo "Record directory: $OUTPUT"
for label in gpui main webgl; do touch "$OUTPUT/$label.jsonl"; done
bash bench/series.sh
python3 bench/report.py "$OUTPUT"
if [[ ${EXTRA_CHECKS:-0} == 1 ]]; then
  export CANVAS="$PR"
  python3 bench/reclaim.py >"$OUTPUT/reclaim.json"
  "$SW_RUBY" bench/fragments.rb "$PR" >"$OUTPUT/fragments.jsonl"
fi
