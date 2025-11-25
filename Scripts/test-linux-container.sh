#!/usr/bin/env bash
set -euo pipefail
IMAGE="swiftlang/swift:nightly-6.2-bookworm"
WORKDIR="/workspace"
ROOT=$(pwd)

echo "▶ Pulling $IMAGE..."
container image pull "$IMAGE"

echo "▶ Running swift test inside container"
container run \
  --memory 8G \
  --cpus 6 \
  --volume "$ROOT":"$WORKDIR" \
  -w "$WORKDIR" \
  --env SWIFTPM_BUILD_FLAGS="--jobs 2" \
  "$IMAGE" \
  /opt/swift/6.2/usr/bin/swift test
