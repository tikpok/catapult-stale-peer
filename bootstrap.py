#!/usr/bin/env python3
"""Edit one Bootstrap Compose file only. Never start, stop, pull or remove anything."""
import argparse
import copy
import json
import os
from pathlib import Path
import re
import stat
import subprocess
import sys
import tempfile

OFFICIAL = "symbolplatform/symbol-server:gcc-1.0.3.11"
BASE_ID = "sha256:bd950a1fa7f22b3a09772bbd75d754935635e6c8ed96b40b5b6b9433ee887dc3"
IMAGE = "catapult-community/server:gcc-1.0.3.11-stale-peer-c1786bfc"
PATCH = "c1786bfc4cd09141b2a6d1a8770d46579bae4ed0b6fa079d5bbabb5f02203e1b"
REV = "4e27a429aac13b870e6dac5e29eb53ecab41bd67"
FILE = Path("target/docker/docker-compose.yml")
BACKUP = Path(".stale-peer-c1786bfc.compose.bak")


def require(condition, text):
    if not condition:
        raise ValueError(text)


def docker(*args):
    proc = subprocess.run(["docker", *args], capture_output=True, timeout=45, text=True)
    # Compose output can contain credentials. Never print its raw JSON or stderr.
    require(not proc.returncode, "Docker command failed (" + " ".join(args[:2]) + "). Check Compose v2 and local images.")
    return proc.stdout.strip()


def image_id(tag):
    item = json.loads(docker("image", "inspect", tag))[0]
    require((item["Os"], item["Architecture"]) == ("linux", "amd64"), "Expected linux/amd64")
    if tag == OFFICIAL:
        require(item["Id"] == BASE_ID, "Official image ID differs from the tested base")
    else:
        require(tag == IMAGE, "Unsupported image")
        labels = item["Config"]["Labels"] or {}
        require(labels.get("lab.patch.sha256") == PATCH and labels.get("org.opencontainers.image.revision") == REV,
                "Candidate source or patch label mismatch")
        base = json.loads(docker("image", "inspect", OFFICIAL))[0]["RootFS"]["Layers"]
        layers = item["RootFS"]["Layers"]
        require(layers[:len(base)] == base and len(layers) > len(base), "Candidate base layers differ")
    return item["Id"]


def config(file):
    return json.loads(docker("compose", "-f", str(file), "config", "--format", "json"))


def running(expected):
    cid = docker("compose", "-f", str(FILE), "ps", "-q", "node")
    require(re.fullmatch("[0-9a-f]{12,64}", cid), "Expected one running node in this Compose project")
    fmt = '{{.Image}} {{.State.Running}} {{index .Config.Labels "com.docker.compose.project.config_files"}}'
    actual, state, files = docker("inspect", "-f", fmt, cid).split(" ", 2)
    require(actual == expected and state == "true", "Running node image or container state differs")
    require(files == str(FILE.resolve()), "Running project uses a different path or multiple Compose files")
    print("Running node verified", cid[:12], actual[:19])


def edit(data):
    lines = data.decode("utf-8").splitlines(keepends=True)
    in_services = False
    service_indent = None
    in_node = False
    found = []
    for i, line in enumerate(lines):
        text = line.split("#", 1)[0].rstrip()
        if not text:
            continue
        indent = len(text) - len(text.lstrip(" "))
        if not indent:
            in_services = text == "services:"
            service_indent = None
            in_node = False
            continue
        if not in_services:
            continue
        if service_indent is None:
            service_indent = indent
        if indent == service_indent:
            in_node = text.strip() == "node:"
        elif in_node and text.strip().startswith("image:"):
            value = text.strip()[6:].strip()
            require(value in (OFFICIAL, "'" + OFFICIAL + "'", '"' + OFFICIAL + '"'),
                    "Expected the literal official 1.0.3.11 image under services.node")
            found.append(i)
    require(len(found) == 1, "Expected one plain services.node.image")
    i = found[0]
    newline = "\r\n" if lines[i].endswith("\r\n") else "\n"
    prefix = lines[i][:len(lines[i]) - len(lines[i].lstrip(" "))]
    lines[i] = lines[i].replace(OFFICIAL, IMAGE, 1).rstrip("\r\n") + newline + prefix + "pull_policy: never" + newline
    return "".join(lines).encode("utf-8")


def prepare(original):
    node = original["services"]["node"]
    require(node.get("image") == OFFICIAL, "Expected an unmodified 1.0.3.11 node")
    require(not ({"pull_policy", "build", "extends"} & node.keys()), "Custom node configuration requires manual review")
    result = copy.deepcopy(original)
    result["services"]["node"].update(image=IMAGE, pull_policy="never")
    return result


def owned(path):
    info = path.lstat()
    require(stat.S_ISREG(info.st_mode) and info.st_nlink == 1 and info.st_uid == os.geteuid(),
            "Expected a regular, owned file with no hard links or symlinks")
    return info


def run(action):
    require(not any(os.environ.get(k) for k in ("COMPOSE_FILE", "COMPOSE_PROFILES", "COMPOSE_PROJECT_NAME")),
            "Custom Compose environment requires manual review")
    require(FILE.resolve() == FILE.absolute(), "Symlinked path requires manual review")
    info = owned(FILE)
    current = FILE.read_bytes()
    before = config(FILE)
    tag = before["services"]["node"]["image"]
    require(tag in (OFFICIAL, IMAGE), "Unsupported node image")
    base = image_id(OFFICIAL)
    if action == "verify":
        running(base if tag == OFFICIAL else image_id(tag))
        print("Effective node image", tag)
        return

    if action == "rollback":
        owned(BACKUP)
        data = BACKUP.read_bytes()
        require(edit(data) == current, "Compose changed after apply. Refusing to overwrite other changes.")
    else:
        running(base)
        data = edit(current)
        if os.path.lexists(BACKUP):
            owned(BACKUP)
            require(BACKUP.read_bytes() == current, "Existing backup differs. Preserve it and review manually.")
        if action == "apply":
            print("Candidate", image_id(IMAGE))

    with tempfile.NamedTemporaryFile(dir=FILE.parent, suffix=".yml", delete=False) as f:
        temp = Path(f.name)
    try:
        with temp.open("wb") as f:
            f.write(data)
            f.flush()
            os.fsync(f.fileno())
        after = config(temp)
        if action == "rollback":
            require(prepare(after) == before, "Rollback would alter other settings")
        else:
            require(prepare(before) == after, "Rendered settings changed outside the allowed two fields")
        print("node.image", tag, "->", after["services"]["node"]["image"])
        print("Only node.image and node.pull_policy differ")
        if action == "plan":
            print("Plan only. Candidate image checked during apply.")
            return
        if action == "apply" and not os.path.lexists(BACKUP):
            with open(BACKUP, "xb", opener=lambda path, flags: os.open(path, flags, 0o600)) as f:
                f.write(current)
                f.flush()
                os.fsync(f.fileno())
        owned(BACKUP)
        require(BACKUP.read_bytes() == (data if action == "rollback" else current), "Backup changed")
        require(owned(FILE).st_ino == info.st_ino and FILE.read_bytes() == current, "Concurrent edit")
        os.chown(temp, -1, info.st_gid)
        os.chmod(temp, stat.S_IMODE(info.st_mode) & 0o777)
        os.replace(temp, FILE)
        print("Compose updated. No container was restarted. Backup retained at", BACKUP)
    finally:
        temp.unlink(missing_ok=True)


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("action", choices=("plan", "apply", "verify", "rollback"))
    try:
        run(parser.parse_args().action)
    except (ValueError, OSError, KeyError, IndexError, TypeError, subprocess.SubprocessError) as exc:
        sys.exit("Stopped: " + str(exc))
