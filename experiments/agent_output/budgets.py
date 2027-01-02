"""Optional CLI token regression checks. Run from a checkout with tiktoken."""
import os
from pathlib import Path
import subprocess
import tempfile

import tiktoken

ROOT = Path(__file__).resolve().parents[2]
CODEC = tiktoken.get_encoding("o200k_base")


def measure(args, limit, required, status=0):
    for mode in ("human", "compact"):
        result = subprocess.run([ROOT / "bin/rustyrb", "--format=" + mode, *args],
                                capture_output=True, text=True)
        text = result.stdout + result.stderr
        if result.returncode != status:
            raise AssertionError(text)
        count = len(CODEC.encode_ordinary(text))
        print(args[0], mode, count)
        if mode == "compact" and (count > limit or any(s not in text for s in required)):
            raise AssertionError((args, count, limit, text[:500]))


with tempfile.TemporaryDirectory() as tmp:
    Path(tmp, "sample.rb").write_text("def count(xs) = xs.size\nputs count([1, 2])\n")
    os.chdir(tmp)
    measure(["--help"], 120, ["check", "guide", "--format=human"])
    measure(["check", "sample.rb"], 48, ["sample.rb:1", "Array", "size", "length"], 1)
    measure(["show", "Hash#fetch", "--example"], 80, ["fetch", "fallback"])
    measure(["map", "--source", "--focus", "RustyRuby::Commands.compile_native",
             str(ROOT / "lib/rustyruby")], 280,
            ["Lexical", "= RustyRuby::Commands.compile_native ",
             "< RustyRuby::Commands.build ", "> RustyRuby::Commands.meter_flags "])
