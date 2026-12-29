#!/bin/bash
set -euo pipefail
evidence_dir="$(cd "$(dirname "$0")" && pwd)"
repo_dir="$(cd "$evidence_dir/../../.." && pwd)"
repro_dir="$repo_dir/开发空间/build/strict-probes/safety/archived-repro"
mkdir -p "$repro_dir"
cd "$repo_dir"
product_sources=()
for product_source in "$repo_dir"/开发空间/Sources/*.swift; do
    if [ "$(basename "$product_source")" != "main.swift" ]; then product_sources+=("$product_source"); fi
done
xcrun swiftc -whole-module-optimization -Onone -module-cache-path "$repro_dir/ModuleCache" "${product_sources[@]}" "$evidence_dir/StrictSafetyProbe.swift" -o "$repro_dir/StrictSafetyProbe" > "$repro_dir/strict-compile.txt" 2>&1
"$repro_dir/StrictSafetyProbe" > "$repro_dir/strict-safety.txt" 2>&1
cat "$repro_dir/strict-safety.txt"
xcrun swiftc -module-cache-path "$repro_dir/ModuleCache" "$repo_dir/开发空间/Sources/TextFile.swift" "$evidence_dir/TailCodecProbe.swift" -o "$repro_dir/TailCodecProbe" > "$repro_dir/tail-compile.txt" 2>&1
"$repro_dir/TailCodecProbe" > "$repro_dir/tail-codec.txt" 2>&1
cat "$repro_dir/tail-codec.txt"
xcrun swiftc -parse-as-library -module-cache-path "$repro_dir/ModuleCache" "$evidence_dir/PDFInspect.swift" -o "$repro_dir/PDFInspect" > "$repro_dir/pdf-compile.txt" 2>&1
"$repro_dir/PDFInspect" "$evidence_dir/race-export.pdf" > "$repro_dir/pdf-inspect.txt" 2>&1
cat "$repro_dir/pdf-inspect.txt"
