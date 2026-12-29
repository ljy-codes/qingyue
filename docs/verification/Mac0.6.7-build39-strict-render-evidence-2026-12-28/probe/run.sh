#!/bin/zsh
set -eu
reader_probe_root="${0:A:h}/../../.."
reader_probe_dir="${0:A:h}"
xcrun swiftc -whole-module-optimization -Onone -module-cache-path "$reader_probe_root/build/strict-probes/ModuleCache" \
 "$reader_probe_root/Sources/TextFeatures.swift" "$reader_probe_root/Sources/MarkdownLinks.swift" "$reader_probe_root/Sources/ReadingDocument.swift" \
 "$reader_probe_root/Sources/ReadingMedia.swift" "$reader_probe_root/Sources/ReadingShare.swift" "$reader_probe_root/Sources/MermaidFlowchart.swift" "$reader_probe_root/Sources/MermaidSequence.swift" \
 "$reader_probe_dir/MermaidRendererExtract.swift" "$reader_probe_dir/PrintableBuilderExtract.swift" "$reader_probe_dir/ReadingTextViewExtract.swift" \
 "$reader_probe_dir/SupplementalProbe.swift" "$reader_probe_dir/RenderAuditProbe.swift" -o "$reader_probe_dir/RenderAuditProbe"
"$reader_probe_dir/RenderAuditProbe" "$reader_probe_dir"
