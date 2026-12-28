#!/usr/bin/env bash
# Test Compose changes in a disposable project with two network-disabled sleep processes.
set -euo pipefail
cd "$(dirname "$0")/.."
kit=$PWD
source scripts/env.sh
unset COMPOSE_FILE COMPOSE_PROJECT_NAME COMPOSE_PROFILES
docker image inspect "$image" symbolplatform/symbol-server:gcc-1.0.3.11 >/dev/null
work=$(mktemp -d "$kit/compose-test.XXXXXXXX")
cd "$work"
mkdir -p target/docker
file=target/docker/docker-compose.yml
project=stalepeercheck$(basename "$work" | tr -cd 'a-zA-Z0-9' | tr '[:upper:]' '[:lower:]')
cat > "$file" <<YAML
name: $project
services:
    node:
        image: symbolplatform/symbol-server:gcc-1.0.3.11
        entrypoint: ["/bin/sleep", "600"]
        network_mode: none
        read_only: true
        cap_drop: ["ALL"]
    broker:
        image: symbolplatform/symbol-server:gcc-1.0.3.11
        entrypoint: ["/bin/sleep", "600"]
        network_mode: none
        read_only: true
        cap_drop: ["ALL"]
YAML
cp "$file" original.yml
compose() { docker compose -p "$project" -f "$file" "$@"; }
run_tool() { python3 "$kit/bootstrap.py" "$1"; }
must_fail() {
    if run_tool "$1"; then echo "Expected refusal: $1"; exit 1; fi
}
swap_node() {
    compose stop -t 15 node
    compose up -d --no-deps --pull never node
    run_tool verify
    test "$broker" = "$(compose ps -q broker)"
}
test -z "$(docker ps -aq --filter "label=com.docker.compose.project=$project")"
trap 'docker compose -p "$project" -f original.yml down -t 10' EXIT
compose up -d --pull never
broker=$(compose ps -q broker)
test -n "$broker"
run_tool plan
cmp original.yml "$file"
run_tool apply
cmp original.yml .stale-peer-c1786bfc.compose.bak
test "$(stat -c %a .stale-peer-c1786bfc.compose.bak)" = 600
cp "$file" patched.yml
must_fail apply
swap_node
printf '# operator change\n' >> "$file"
must_fail rollback
grep -q 'operator change' "$file"
cp patched.yml "$file"
run_tool rollback
cmp original.yml "$file"
swap_node
sed -i '0,/gcc-1\.0\.3\.11/s//gcc-1.0.3.10/' "$file"
must_fail apply
cp original.yml "$file"
echo 'Isolated Compose plan, apply, verify, rollback, drift and version checks passed'
