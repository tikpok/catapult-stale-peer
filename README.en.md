# Catapult 1.0.3.11 stale peer fix · community r1

**tikpok + Codex**

Unofficial source kit for the GCC Linux amd64 build of Symbol Catapult. [Japanese guide](README.md) · [Patch](patches/stale-peer.patch) · [Release record](RELEASE.md).

Use this only after diagnosing the connection task problem. A peer can disappear or change while an asynchronous connection batch is pending. Recording an old result can throw `cannot provision connection state for unknown node`. This can interrupt scheduled peer replenishment. The patch skips results whose host and public key no longer match the current entry. It continues processing the other results. It leaves the strict API in place.

Look for the exception followed by a persistent loss of writers, a drop in the task count and stalled proof saves. A single zero counter is insufficient evidence. This release does not change consensus, voting, proof validation, idle socket handling, connection age or monitoring traffic. It cannot guarantee catch-up. Avoid downgrading a newer node.

## Using a Git checkout

This independent patch modifies Catapult peer management as of 2026-12-22. The kit code is licensed under [LGPL-3.0-or-later](LICENSE). See the [GPLv3 text](licenses/COPYING) and [upstream notices and changes](RELEASE.md).

Review the files in the repository root and run the checks below. Skip the release archive extraction block and proceed to the KIT and BOOT variables in the same shell. The separate r1 release asset has the same patch and scripts. Git settings, a root license, checkout notes and matching checksums are specific to the repository.

```bash
sha256sum -c SHA256SUMS &&
python3 -B tests/test_bootstrap.py
```

### Prerequisites

- Linux x86-64 CPU compatible with GCC `-march=skylake`, local Docker Engine, Compose v2, Git, Bash, GNU coreutils and tar, cmp, curl, Python 3.9+.
- Tested with a standard Symbol Bootstrap 1.1.14 layout and a running `node` using the pinned `symbolplatform/symbol-server:gcc-1.0.3.11` image. The helper expects a single file, no custom project selection, no override or symlinked paths, and no existing pull policy. Other layouts need individual review.
- The two upstream Docker images occupy about 14 GB unpacked. Allow additional space for source, build and Docker storage. The compiler container has a 16 GiB limit. The test machine has 32 GiB RAM. Consider a separate build host.

### Inspect, build and test

Check the archive hash against an independently trusted copy. Checksums alone do not identify the publisher. Review the code before using a Docker-enabled account. Extract into an empty location separate from Bootstrap. Run each block only after the previous step succeeds.

```bash
sha256sum -c catapult-stale-peer-1.0.3.11-r1.tar.gz.sha256 &&
tar -xzf catapult-stale-peer-1.0.3.11-r1.tar.gz &&
cd catapult-stale-peer-1.0.3.11-r1 &&
sha256sum -c SHA256SUMS
```

Use the same shell. Set BOOT to the existing Bootstrap directory.

```bash
KIT="$PWD"
BOOT="$HOME/platform"
cd "$BOOT" && python3 "$KIT/bootstrap.py" plan
```

```bash
cd "$KIT" && JOBS=4 ./build.sh &&
./tests/check-runtime.sh &&
./tests/compose-test.sh
```

The build downloads pinned dependencies and sources, then uses containers with networking disabled for compilation and testing. JOBS accepts 1–8. If using an existing trusted clone with the official tag and the OpenSSL release tarball, set SYMBOL_REPO to an absolute file URL and OPENSSL_TAR to an absolute path. Review any differences from the reference files before proceeding. The Compose test uses two temporary network-disabled sleep containers. The separate build smoke test runs Catapult twice with isolated test data.

To transfer a local build between your own machines, use `docker image save` and `docker image load` for `catapult-community/server:gcc-1.0.3.11-stale-peer-c1786bfc`. Check the archive hash, avoid replacing an existing tag and compare image IDs across the two machines. Keep the official image available for rollback.

### Apply

First test on a non-production instance. Schedule downtime and take a consistent backup including configuration, keys, delegated harvesting data, chain and database. If local REST is available, note the health, heights and unlocked-account fingerprint before and after. Omit `--unlocked` where unsupported. Use `--port` for a nondefault port. Keep all local backups and logs private.

```bash
cd "$BOOT" && python3 "$KIT/health.py" --unlocked
```

```bash
cd "$BOOT" && python3 "$KIT/bootstrap.py" apply
```

This saves the original as `.stale-peer-c1786bfc.compose.bak` in BOOT and changes only `services.node.image` and `services.node.pull_policy` in `target/docker/docker-compose.yml`. Review the change locally. Then recreate only the node. Allow more shutdown time if needed. Investigate forced termination before restarting.

```bash
cd "$BOOT" &&
docker compose -f target/docker/docker-compose.yml stop -t 300 node &&
docker compose -f target/docker/docker-compose.yml up -d --no-deps --pull never node &&
python3 "$KIT/bootstrap.py" verify
```

After startup, repeat the health check several times over 10–30 minutes. Verify the expected account set, chain and finalized heights, proof saves and absence of repeated errors. Compare with a trusted node on the same network. Check the startup marker `4e27a42 [lab/stale-peer]`. The verification command checks image identity only. The usual `symbol-bootstrap run -d` remains available. Compose regeneration can discard local edits. Revert before an upgrade. Avoid resetting data, deleting volumes or changing the shared server image.

### Roll back

```bash
cd "$BOOT" &&
python3 "$KIT/bootstrap.py" rollback &&
docker compose -f target/docker/docker-compose.yml stop -t 300 node &&
docker compose -f target/docker/docker-compose.yml up -d --no-deps --pull never node &&
python3 "$KIT/bootstrap.py" verify
```

Repeat the health checks. Rollback restores Compose and switches the node image. It leaves persistent state in place. If the file has changed since apply, the helper refuses to overwrite it. Compare with the backup and reverse only the two node settings by hand.
