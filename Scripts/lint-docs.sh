#!/usr/bin/env bash
set -euo pipefail

modules=(
  Sources/Numen/README.md
  Sources/NumenCore/README.md
  Sources/NumenSimulation/README.md
  Sources/NumenNetwork/README.md
  Sources/NumenRuntime/README.md
  Sources/NumenRealityKit/README.md
)

required_sections=(
  "## Purpose"
  "## Dependency Graph"
  "## Key Types & APIs"
  "## Extension Points"
  "## Typical Usage"
  "## Testing Guidance"
  "## Tooling & References"
)

status=0
for file in "${modules[@]}"; do
  missing=()
  if [ ! -f "$file" ]; then
    printf "✗ %s not found\n" "$file"
    status=1
    continue
  fi

  for section in "${required_sections[@]}"; do
    if ! grep -q "^${section}" "$file"; then
      missing+=("${section}")
    fi
  done

  for ref in "ARCHITECTURE.md" "ROADMAP.md"; do
    if ! grep -qi "$ref" "$file"; then
      missing+=("ref:${ref}")
    fi
  done

  if ((${#missing[@]})); then
    printf "✗ %s missing: %s\n" "$file" "${missing[*]}"
    status=1
  fi
done

if [ $status -eq 0 ]; then
  echo "✓ Module READMEs contain required sections and references"
fi

exit $status
