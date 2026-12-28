#!/usr/bin/env bash
# Build in a fresh private directory. No access to bootstrap or running nodes.
set -euo pipefail
cd "$(dirname "$0")"
source scripts/env.sh
sha256sum -c SHA256SUMS
for tool in git docker tar sha256sum cmp curl; do command -v "$tool" >/dev/null; done
[[ $(uname -ms) == 'Linux x86_64' ]] || { echo 'Requires Linux amd64.' >&2; exit 1; }
[[ $PWD != *,* ]] || { echo 'Docker bind path must not contain a comma.' >&2; exit 1; }
[[ $(docker info --format '{{.OSType}}') == linux ]]
if docker image inspect "$image" >/dev/null 2>&1; then
    echo "Image already exists: $image. No overwrite." >&2
    exit 1
fi
for ref in "$base" "$builder"; do
    docker image inspect "$ref" >/dev/null 2>&1 || docker pull --platform linux/amd64 "$ref"
    test "$(docker image inspect -f '{{.Os}}/{{.Architecture}}' "$ref")" = linux/amd64
done
test "$(docker image inspect -f '{{.Id}}' "$base")" = "$base_id"
work=$(mktemp -d "$PWD/work.XXXXXXXX")
echo "Working directory: $work"
cp -R scripts patches tests "$work/"
cd "$work"
mkdir -p deps/openssl403
if [[ -n ${OPENSSL_TAR:-} ]]; then
    cp "$OPENSSL_TAR" deps/openssl403/openssl-4.0.3.tar.gz
else
    curl --proto '=https' --proto-redir '=https' --retry 3 -fsSL \
        https://github.com/openssl/openssl/releases/download/openssl-4.0.3/openssl-4.0.3.tar.gz \
        -o deps/openssl403/openssl-4.0.3.tar.gz
fi
git -c core.autocrlf=false clone --depth 1 --single-branch --branch client/catapult/v1.0.3.11 \
    "${SYMBOL_REPO:-https://github.com/symbol/symbol.git}" source
test "$(git -C source rev-parse HEAD)" = "$revision"
git -C source switch -c lab/stale-peer
echo "$patchsum  patches/stale-peer.patch" | sha256sum -c -
git -C source apply --check ../patches/stale-peer.patch
git -C source apply ../patches/stale-peer.patch
scripts/release-deps.sh
scripts/release-build.sh 2>&1 | tee build.log
scripts/release-image.sh
