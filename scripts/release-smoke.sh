#!/usr/bin/env bash
# Private offline testnet in an ephemeral tmpfs. Test keys never leave it.
set -euo pipefail
cd "$(dirname "$0")/.."
source scripts/env.sh
case ${1:-patched} in
    original) image=$base ;;
    patched) image=${SMOKE_IMAGE:-$image} ;;
    *) exit 2 ;;
esac
docker run --pull never --rm -i --network none --read-only --cap-drop ALL --security-opt no-new-privileges \
  --user 1000:1000 --cpus 2 --memory 3g --pids-limit 512 --ulimit core=0:0 \
  --tmpfs /tmp:rw,nosuid,nodev,size=1g --env HOME=/tmp \
  --mount "type=bind,src=$PWD/source/client/catapult/resources,dst=/sample,readonly" \
  --mount "type=bind,src=$PWD/source/client/catapult/seed/testnet,dst=/test-seed,readonly" \
  --entrypoint /bin/bash "$image" -es <<'INNER'
set -euo pipefail
umask 077
cd /tmp
mkdir data seed resources certificate votingkeys run
cp /sample/*.properties resources/
cp -R /test-seed/. seed/
printf '{"knownPeers":[]}\n' > resources/peers-p2p.json
cp resources/peers-p2p.json resources/peers-api.json
sed -i 's|^pluginsDirectory = .*|pluginsDirectory = /usr/catapult/lib|' resources/config-user.properties
sed -i 's/^enableVoting = .*/enableVoting = false/' resources/config-finalization.properties
sed -i 's/^extension.harvesting = .*/extension.harvesting = false/;s/^extension.partialtransaction = .*/extension.partialtransaction = true/' resources/config-extensions-server.properties
sed -i 's/^colorMode = .*/colorMode = None/;s/^level = Info/level = Debug/' resources/config-logging-server.properties
sed -i '/^\[connect peers task for service Finalization\]/,/^$/s/^repeatDelay = .*/repeatDelay = 2s/' resources/config-task.properties
cd certificate
( unset OPENSSL_MODULES LD_LIBRARY_PATH
  openssl genpkey -algorithm ED25519 -out ca.key.pem
  openssl pkey -in ca.key.pem -pubout -out ca.pubkey.pem
  openssl req -x509 -new -key ca.key.pem -days 1 -subj /CN=LabTestCA -out ca.crt.pem
  openssl genpkey -algorithm ED25519 -out node.key.pem
  openssl req -new -key node.key.pem -subj /CN=LabDemo -out node.csr.pem
  openssl x509 -req -in node.csr.pem -CA ca.crt.pem -CAkey ca.key.pem -set_serial 2 -days 1 -out node.crt.pem
)
cat node.crt.pem ca.crt.pem > node.full.crt.pem
cd ../run
for round in 1 2; do
    log="server-$round.log"
    /usr/catapult/bin/catapult.server .. > "$log" 2>&1 &
    pid=$!
    for ((i=0; i<150; ++i)); do
        grep -q 'waiting for termination signal' "$log" && break
        if ! kill -0 "$pid" 2>/dev/null; then tail -35 "$log"; exit 1; fi
        sleep 0.2
    done
    grep -q 'waiting for termination signal' "$log" || { tail -35 "$log"; exit 1; }
    sleep 7
    kill -TERM "$pid"
    wait "$pid" || { tail -35 "$log"; exit 1; }
    grep -E '1\.0\.3\.11|waiting for termination signal|SHUTTING DOWN PROCESS|[Ff]inalization|no add candidates' "$log" | tail -30
    grep -q 'SHUTTING DOWN PROCESS' "$log"
    test "$(grep -c 'no add candidates for service 46494E4C' "$log")" -ge 3
    if grep -E '<(error|fatal)>' "$log"; then exit 1; fi
    echo "offline boot and graceful stop $round passed"
done
INNER
