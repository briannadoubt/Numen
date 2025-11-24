#!/usr/bin/env bash
set -euo pipefail
IMAGE="swiftlang/swift:6.2"
WORKDIR="/workspace"
ROOT=$(pwd)

echo "▶ Pulling $IMAGE..."
docker pull "$IMAGE"

echo "▶ Running swift test inside container"
docker run --rm \
  -v "$ROOT":"$WORKDIR" \
  -w "$WORKDIR" \
  "$IMAGE" \
  bash -lc "swift test"
