"""Measure the frozen publication snapshots; print JSON to stdout."""
import hashlib
import importlib.metadata
import json
from pathlib import Path

import tiktoken

ROOT = Path(__file__).parent / "snapshots"
ENCODING = tiktoken.get_encoding("o200k_base")


def measure(filename):
    path = ROOT / filename
    prefix = "#" if path.suffix == ".rb" else "//"
    lines = [line for line in path.read_text().splitlines()
             if line.strip() and not line.lstrip().startswith(prefix)]
    return {
        "file": filename,
        "sha256": hashlib.sha256(path.read_bytes()).hexdigest(),
        "code_lines": len(lines),
        "tokens": len(ENCODING.encode("\n".join(lines) + "\n")),
    }


comparisons = []
for name, ruby, rust, category in [
    ("Contacts", "contacts-app.rb", "contacts-metadata.rs", "editor_declarations"),
    ("Projects & Tasks", "projects-app.rb", "projects-metadata.rs", "editor_declarations"),
    ("Interactive demo", "interactive-app.rb", "interactive-complete.rs", "whole_program_expansion"),
]:
    ruby_count, rust_count = measure(ruby), measure(rust)
    comparisons.append({
        "name": name, "category": category, "ruby": ruby_count, "rust": rust_count,
        "ruby_tokens_fewer_percent": round(100 * (1 - ruby_count["tokens"] / rust_count["tokens"]), 1),
        "rust_to_ruby_token_ratio": round(rust_count["tokens"] / ruby_count["tokens"], 2),
    })

print(json.dumps({
    "snapshot": "gpui-2026-12-10",
    "encoding": "o200k_base",
    "tiktoken_version": importlib.metadata.version("tiktoken"),
    "method": "Exclude blank and standalone comment lines; preserve indentation; append one final newline. Rust formatted with rustfmt 1.8.0-stable, edition 2024.",
    "comparisons": comparisons,
}, indent=2))
