#!/usr/bin/env bash
set -euo pipefail
cd "$(dirname "$0")/.."
source scripts/env.sh
cd deps/openssl403
test "$(docker image inspect --format '{{.Id}}' "$base")" = sha256:bd950a1fa7f22b3a09772bbd75d754935635e6c8ed96b40b5b6b9433ee887dc3
echo '325b5c806167c13b40b1ffeadfe0248197c00eccc4cf123ec1e28d2d2fd216d9  openssl-4.0.3.tar.gz' | sha256sum -c -
mkdir -p prefix
docker run --rm --network none --read-only --pull never --cap-drop ALL --security-opt no-new-privileges \
  --entrypoint /bin/tar "$base" -C /usr/catapult/deps -cf - libcrypto.so libcrypto.so.4 libssl.so libssl.so.4 ossl-modules \
  | tar -C prefix --no-same-owner -xf -
docker run --rm -i --network none --read-only --pull never --cap-drop ALL --security-opt no-new-privileges \
  --user "$(id -u):$(id -g)" --cpus "$jobs" --memory 3g --tmpfs /tmp:rw,nosuid,nodev,size=1g \
  --mount "type=bind,src=$PWD,dst=/work" --workdir /work --entrypoint /bin/bash "$builder" -es -- "$jobs" <<'INNER'
set -euo pipefail
tar -xzf openssl-4.0.3.tar.gz
cd openssl-4.0.3
CFLAGS=-march=skylake perl ./Configure linux-x86_64 --prefix=/usr/catapult/deps --openssldir=/usr/catapult/deps --libdir=/usr/catapult/deps
nice -n 12 make -j"$1" build_generated > ../headers.log 2>&1 || { tail -20 ../headers.log; exit 1; }
mkdir -p ../prefix/include/openssl
cp include/openssl/*.h ../prefix/include/openssl/
grep 'define OPENSSL_VERSION_STR ' ../prefix/include/openssl/opensslv.h
INNER
(cd prefix; sha256sum lib*.so.4 include/openssl/*.h > ../manifest.sha256)
