#!/usr/bin/env bash
# Only stage approved build outputs. Do not send the workspace to the Docker daemon.
set -euo pipefail
cd "$(dirname "$0")/.."
source scripts/env.sh
test "$(docker image inspect --format '{{.Id}}' "$base")" = "$base_id"
test "$(git -C source rev-parse HEAD)" = 4e27a429aac13b870e6dac5e29eb53ecab41bd67
git -C source diff --abbrev=7 HEAD | cmp - patches/stale-peer.patch
sha256sum -c reports/gcc16/input.sha256
echo "$patchsum  patches/stale-peer.patch" | sha256sum -c -
if docker image inspect "$image" >/dev/null 2>&1; then
    echo "Tag already exists: $image" >&2
    exit 1
fi
stage=$(mktemp -d "$PWD/build/gcc16/image.XXXXXXXX")
mkdir -p "$stage"/{bin,lib}
cp build/gcc16/bin/catapult.{server,broker,recovery,importer} "$stage/bin/"
cp build/gcc16/bin/lib{catapult.plugins.*,catapult.mongo.plugins.*,extension.*}.so "$stage/lib/"
for module in finalization packetserver partialtransaction sync syncsource; do
    grep -aqF 'ignoring stale connection result for service' "$stage/lib/libextension.$module.so"
done
( cd "$stage"; sha256sum bin/* lib/* > SHA256SUMS )
cp "$stage/SHA256SUMS" reports/gcc16/runtime.sha256
cat > "$stage/Dockerfile" <<'DOCKER'
FROM symbolplatform/symbol-server@sha256:081f5a7525e5005a520b106400ea016221519f48bfd853449c2c315613d5d1ba
LABEL org.opencontainers.image.title="Catapult 1.0.3.11 local stale peer fix" \
      org.opencontainers.image.revision="4e27a429aac13b870e6dac5e29eb53ecab41bd67" \
      lab.patch.sha256="c1786bfc4cd09141b2a6d1a8770d46579bae4ed0b6fa079d5bbabb5f02203e1b"
COPY --chown=1000:1000 bin/ /usr/catapult/bin/
COPY --chown=1000:1000 lib/ /usr/catapult/lib/
COPY --chown=1000:1000 SHA256SUMS /usr/catapult/lab.sha256
USER ubuntu
DOCKER
docker build --network none --pull=false --iidfile "$stage.id" "$stage"
candidate=$(cat "$stage.id")
image_tag=$image
image=$candidate
docker image inspect "$image" --format '{{.Id}} {{.Config.User}}' | tee reports/gcc16/image-id.txt
docker run --rm --pull never --network none --read-only --cap-drop ALL --security-opt no-new-privileges \
    --entrypoint /bin/bash "$image" -ec '
    set -o pipefail
    sha256sum --check lab.sha256
    for binary in bin/catapult.{server,broker,recovery,importer} lib/*.so; do
        status=$(ldd -r "$binary" 2>&1)
        if grep -Eq "not found|undefined symbol" <<< "$status"; then
            echo "$binary" >&2
            echo "$status" >&2
            exit 1
        fi
    done
    echo "runtime linkage OK"
    ' | tee reports/gcc16/linkage.log
SMOKE_IMAGE="$candidate" scripts/release-smoke.sh patched | tee reports/gcc16/smoke.log
if docker image inspect "$image_tag" >/dev/null 2>&1; then echo "Tag exists: $image_tag" >&2; exit 1; fi
docker tag "$candidate" "$image_tag"
echo "Verified image $image_tag ($candidate)"
