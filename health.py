#!/usr/bin/env python3
"""Read local REST without printing addresses, keys or raw JSON."""
import argparse
import hashlib
import json
import sys
import urllib.request
from datetime import datetime


class LocalOnly(urllib.request.HTTPRedirectHandler):
    def redirect_request(self, *args, **kwargs):
        return None


client = urllib.request.build_opener(urllib.request.ProxyHandler({}), LocalOnly())
parser = argparse.ArgumentParser(description=__doc__)
parser.add_argument("--port", type=int, default=3000)
parser.add_argument("--unlocked", action="store_true", help="also print only a count and fingerprint")
args = parser.parse_args()


def get(path):
    with client.open(f"http://127.0.0.1:{args.port}/{path}", timeout=6) as r:
        return json.load(r)


try:
    status = get("node/health")["status"]
    info = get("chain/info")
    last = info["latestFinalizedBlock"]
    height, finalized = int(info["height"]), int(last["height"])
    print(datetime.now().astimezone().isoformat(timespec="seconds"),
          "api", status["apiNode"], "db", status["db"], "height", height, "finalized", finalized,
          "gap", height - finalized, "epoch", int(last["finalizationEpoch"]), "point", int(last["finalizationPoint"]))
    if args.unlocked:
        keys = sorted(k.upper() for k in get("node/unlockedaccount")["unlockedAccount"])
        print("unlocked", len(keys), "sha256", hashlib.sha256("\n".join(keys).encode()).hexdigest())
    if status["apiNode"] != "up" or status["db"] != "up":
        sys.exit(1)
except (OSError, ValueError, KeyError, TypeError, AttributeError):
    sys.exit("REST unavailable or unexpected response. Check the local port and optional unlocked endpoint.")
