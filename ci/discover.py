"""Find unbuilt multi-platform releases of 1panel/openresty on Docker Hub."""
import hashlib
import json
import os
import re
import subprocess
import time
import urllib.request

HUB = "https://hub.docker.com/v2/namespaces/1panel/repositories/openresty/tags"
TAG = re.compile(r"[0-9]+(?:\.[0-9]+){3}(?:-[0-9]+)+-[a-z][a-z0-9]*")
ARCHES = ("amd64", "arm64")
# Start with the current version, then include every new push, even a backport.
FIRST = "1.31.9.1-2-1-noble"
SINCE = "2026-12-26"
MODULE_SHA = "6f4a4ec1e123827427bfe8deb61dbca0da99c6f8"


def hub_tags():
    page = 1
    while True:
        url = f"{HUB}?page_size=100&page={page}"
        for delay in (2, 6, 18, None):
            try:
                with urllib.request.urlopen(url, timeout=30) as res:
                    data = json.load(res)
                break
            except (OSError, ValueError):
                if delay is None:
                    raise
                time.sleep(delay)
        yield from data["results"]
        if not data.get("next"):
            break
        page += 1


def published():
    # Read private releases with the job token. Never send it to Docker Hub.
    query = '.[] | select(.draft == false) | .tag_name'
    return set(subprocess.check_output([
        "gh", "api", "--paginate", "repos/{owner}/{repo}/releases?per_page=100",
        "--jq", query,
    ], text=True).splitlines())


def plan(rows, existing, requested=""):
    if requested and not TAG.fullmatch(requested):
        raise ValueError("Expected a full 1Panel version, e.g. " + FIRST)
    jobs = {}
    found = False
    for row in rows:
        tag = row["name"]
        if (requested and tag != requested) or tag == "latest":
            continue
        pushed = row.get("tag_last_pushed") or row["last_updated"]
        if not requested and tag != FIRST and pushed[:10] < SINCE:
            continue
        if not TAG.fullmatch(tag):
            if not tag.endswith(("-amd64", "-arm64")):
                print(f"::warning::Unrecognized 1Panel tag, check naming convention: {tag}")
            continue
        found = True
        digests = {img["architecture"]: img["digest"] for img in row["images"]
                   if img["os"] == "linux" and img["architecture"] in ARCHES}
        if not all(re.fullmatch(r"sha256:[0-9a-f]{64}", digests.get(a, "")) for a in ARCHES):
            if requested:
                raise ValueError(f"Missing image manifest for {tag}")
            print(f"::warning::Waiting for both image manifests for {tag}")
            continue
        identity = "|".join([MODULE_SHA, *(digests[a] for a in ARCHES)])
        revision = hashlib.sha256(identity.encode()).hexdigest()[:16]
        release = f"1panel-{tag}-{revision}"
        if release not in existing:
            jobs[tag] = dict(tag=tag, release=release, module=MODULE_SHA, **digests)
    if not found:
        raise ValueError("No matching 1Panel tags. Check Docker Hub and the tag format.")
    return list(jobs.values())


if __name__ == "__main__":
    # Outside CI this prints the candidates without accessing a private repository.
    output = os.environ.get("GITHUB_OUTPUT")
    targets = plan(hub_tags(), published() if output else set(),
                   os.environ.get("REQUESTED_TAG", "").strip())
    print(json.dumps(targets, indent=2))
    if output:
        with open(output, "a", encoding="utf-8") as f:
            print("targets=" + json.dumps(targets, separators=(",", ":")), file=f)
        with open(os.environ["GITHUB_STEP_SUMMARY"], "a", encoding="utf-8") as f:
            print("待构建版本为 " + ("、".join(t["tag"] for t in targets) or "无"), file=f)
