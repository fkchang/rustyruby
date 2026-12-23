"""Run after ./run with uv run --no-project --with tiktoken measure.py on macOS."""
import json
from pathlib import Path
import re
import statistics
import subprocess
import time

import tiktoken

encoding = tiktoken.get_encoding("o200k_base")
for name in ["turn.rb", ".build/turn/src/main.rs"]:
    source = Path(name).read_text()
    print(name, len(encoding.encode(source)), "tokens", len(source.splitlines()), "lines")

commands = [["ruby", "turn.rb"], [".build/turn/target/release/rustyruby_program"]]
for count in [10, 10000]:
    step = {"type": "item.completed", "item": {"type": "reasoning", "text": "checking"}}
    answer = {"type": "item.completed", "item": {"type": "agent_message", "text": "OK"}}
    data = ((json.dumps(step) + "\n") * count + json.dumps(answer) + '\n{"type":"turn.completed"}\n').encode()
    for cmd in commands:
        samples = []
        for _ in range(11):
            start = time.perf_counter()
            assert subprocess.check_output(cmd, input=data) == b"OK\n"
            samples.append(time.perf_counter() - start)
        memory = subprocess.run(["/usr/bin/time", "-l", *cmd], input=data, capture_output=True, check=True)
        peak = int(re.search(rb"(\d+)\s+maximum resident set size", memory.stderr)[1])
        print(cmd[0], count, round(1000 * statistics.median(samples), 2), "ms", round(peak / 2**20, 2), "MiB")
