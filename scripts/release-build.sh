#!/usr/bin/env bash
set -euo pipefail
cd "$(dirname "$0")/.."
source scripts/env.sh
test "$(git -C source rev-parse HEAD)" = "$revision"
git -C source diff --check "$revision"
git -C source diff --abbrev=7 "$revision" | cmp - patches/stale-peer.patch
test -z "$(git -C source ls-files --others --exclude-standard client/catapult)"
mkdir -p build/gcc16 reports/gcc16
sha256sum patches/stale-peer.patch > reports/gcc16/input.sha256
docker run --pull never --rm -i --network none --read-only --cap-drop ALL \
    --security-opt no-new-privileges --user "$(id -u):$(id -g)" --cpus "$jobs" --memory 16g --pids-limit 512 \
    --tmpfs /tmp:rw,nosuid,nodev,size=3g --env HOME=/tmp --env TMPDIR=/tmp \
    --mount "type=bind,src=$PWD/source,dst=/src,readonly" \
    --mount "type=bind,src=$PWD/tests,dst=/lab,readonly" \
    --mount "type=bind,src=$PWD/deps/openssl403/prefix,dst=/usr/catapult/deps,readonly" \
    --mount "type=bind,src=$PWD/build/gcc16,dst=/build" \
    --workdir /build --entrypoint /bin/bash "$builder" -es -- "$jobs" <<'INNER'
set -euo pipefail
g++ --version
cmake --version
export BOOST_ROOT=/mybuild GTEST_ROOT=/usr/local
cmake -G Ninja -S /src/client/catapult -B /build \
    -DCMAKE_INSTALL_PREFIX=/build/install -DCMAKE_BUILD_TYPE=RelWithDebInfo \
    -DCATAPULT_BUILD_RELEASE=ON -DARCHITECTURE_NAME=skylake -DOPENSSL_ROOT_DIR=/usr/catapult/deps \
    -DCATAPULT_DOCKER_TESTS=ON -DCATAPULT_TEST_DB_URL=mongodb://db:27017 \
    -DNO_CCACHE=ON -DENABLE_TESTS=ON -DCMAKE_EXPORT_COMPILE_COMMANDS=ON -DCMAKE_PROJECT_catapult_server_INCLUDE=/lab/release.cmake
export NINJA_STATUS='[%f/%t %es] '
nice -n 12 ninja -j"$1" server extension.finalization extension.sync extension.syncsource extension.packetserver extension.partialtransaction
nice -n 12 ninja -j"$1" plugins extensions mongo
nice -n 12 ninja -j"$1" tests.catapult.extensions tests.catapult.ionet tests.catapult.finalization
export LD_LIBRARY_PATH="/build/bin:/mybuild/lib:/usr/catapult/deps:/usr/local/lib:/usr/local/lib64:${LD_LIBRARY_PATH:-}"
export OPENSSL_MODULES=/usr/catapult/deps/ossl-modules
mkdir -p /build/results /tmp/suites/tests
cp -R /src/client/catapult/{resources,seed} /tmp/suites/
cd /tmp/suites/tests
for name in extensions ionet finalization; do
    timeout 240s "/build/bin/tests.catapult.$name" /build/bin --gtest_color=no \
        --gtest_output="xml:/build/results/$name.xml" > "/build/results/$name.log" 2>&1 || {
        tail -30 "/build/results/$name.log"
        exit 1
    }
    tail -4 "/build/results/$name.log"
done
timeout 120s /build/bin/tests.catapult.extensions --gtest_filter='ReleasePeerTests.*' --gtest_repeat=100 \
    --gtest_shuffle --gtest_color=no > /build/results/repeat.log 2>&1
test "$(grep -c 'PASSED.*2 tests' /build/results/repeat.log)" = 100
echo "ReleasePeerTests x100 passed"
INNER
