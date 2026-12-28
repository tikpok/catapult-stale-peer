#!/usr/bin/env bash
# Compare 47 files in the built image with the tested 2026-12-22 reference.
set -euo pipefail
cd "$(dirname "$0")/.."
source scripts/env.sh
docker run --pull never --rm -i --network none --read-only --cap-drop ALL \
    --security-opt no-new-privileges --workdir /usr/catapult --user 1001:1001 \
    --entrypoint /usr/bin/sha256sum "$image" -c - < reference-runtime.sha256
echo 'All reference runtime files match'
