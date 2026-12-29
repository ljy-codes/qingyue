#!/bin/bash
set -euo pipefail
probe_root="$(cd "$(dirname "$0")/../../.." && pwd)"
probe_dir="$probe_root/build/strict-probes/safety"
probe_sources=()
for probe_source in "$probe_root"/Sources/*.swift; do
    if [ "$(basename "$probe_source")" != "main.swift" ]; then probe_sources+=("$probe_source"); fi
done
xcrun swiftc -whole-module-optimization -Onone -module-cache-path "$probe_dir/ModuleCache" "${probe_sources[@]}" "$probe_dir/StrictSafetyProbe.swift" -o "$probe_dir/StrictSafetyProbe"
"$probe_dir/StrictSafetyProbe"
