#!/bin/bash
set -eu
export PYTHONDONTWRITEBYTECODE=1
for pass in 1 2 3 3 3; do
  for kind in gpui webgl main; do
    if [[ $kind == main ]]; then export CANVAS="$BASE"; else export CANVAS="$PR"; fi
    file=${OUTPUT:-results}/$kind.jsonl
    for n in 5 8 20 40 80; do
      done_count=$(grep -c "\"sessions\": $n," "$file" || :)
      if [[ ${done_count:-0} -ge $pass ]]; then continue; fi
      if ! python3 bench/compare.py "$kind" "$n" >> "$file"; then
        echo "Failed $kind $n pass $pass" >&2
      fi
    done
  done
done
