"""Bind an annotated release tag to Air's main branch, versions and Mac bundle."""

import os
import plistlib
import re
import subprocess
from pathlib import Path

REPO = "acg-box/air"
REMOTE = f"https://github.com/{REPO}"
PLIST = Path("apps/mac/Resources/Info.plist")
APP = Path("build/release/Air.app")
STABLE = re.compile(r"v(0|[1-9][0-9]*)\.(0|[1-9][0-9]*)\.(0|[1-9][0-9]*)")


def require(condition, message):
    if not condition:
        raise ValueError(message)


def version(tag):
    match = STABLE.fullmatch(tag)
    require(match, f"Expected a stable vX.Y.Z tag, got {tag!r}")
    return tuple(map(int, match.groups()))


def git(*args):
    return subprocess.check_output(["git", *args], text=True).strip()


def check_versions(tag):
    # Only the Linux source check and local preflight need Python 3.11.
    import tomllib

    def read(name):
        return tomllib.loads(Path(name).read_text())

    workspace = read("Cargo.toml")["workspace"]["package"]
    core = read("packages/air-core/Cargo.toml")["package"]
    locked = [p["version"] for p in read("Cargo.lock")["package"] if p["name"] == "air-core"]
    require(workspace["version"] == tag[1:] and locked == [tag[1:]], "Cargo version mismatch")
    require(core["version"] == {"workspace": True}, "air-core must inherit the workspace version")
    check_info(PLIST.read_bytes(), tag)


def check_info(data, tag):
    info = plistlib.loads(data)
    expected = {
        "CFBundleIdentifier": "box.acg.air",
        "CFBundleExecutable": "Air",
        "CFBundlePackageType": "APPL",
        "CFBundleShortVersionString": tag[1:],
        "LSMinimumSystemVersion": "26.0",
    }
    for key, value in expected.items():
        require(info.get(key) == value, f"Unexpected {key}")
    build = info["CFBundleVersion"]
    require(re.fullmatch("[1-9][0-9]*", build), "Expected a positive build number")
    require(build == plistlib.loads(PLIST.read_bytes())["CFBundleVersion"], "Build number mismatch")


def check_git(tag, *, before_push=False):
    version(tag)
    ref = "refs/tags/" + tag
    remote = git("remote", "get-url", "origin").removesuffix(".git")
    require(remote in (REMOTE, f"git@github.com:{REPO}"), "Unexpected origin")
    oid = git("rev-parse", "--verify", ref)
    require(git("cat-file", "-t", oid) == "tag", "Use git tag -a for releases")
    headers = git("cat-file", "tag", oid).split("\n\n", 1)[0].splitlines()
    sha = git("rev-parse", "HEAD")
    require(headers[:3] == ["object " + sha, "type commit", "tag " + tag],
            "The annotated tag must name HEAD directly")
    if not before_push:
        env = os.environ
        require(env["GITHUB_REPOSITORY"] == REPO and env["GITHUB_REF"] == ref
                and env["GITHUB_EVENT_NAME"] == "push", "Unexpected release event")
        require(env["GITHUB_SHA"] in (sha, oid) and env.get("AIR_TAG_OID", oid) == oid
                and env.get("AIR_COMMIT", sha) == sha,
                "Checkout or tag changed since the push")
    require(not git("status", "--porcelain", "--untracked-files=no"), "Tracked source changed")
    git("fetch", "--quiet", "--no-tags", "origin", "+refs/heads/main:refs/remotes/origin/main")
    git("merge-base", "--is-ancestor", sha, "refs/remotes/origin/main")
    tags = {}
    for line in git("ls-remote", "--refs", "--tags", "origin").splitlines():
        value, name = line.split()
        tags[name.removeprefix("refs/tags/")] = value
    if before_push:
        require(tag not in tags, "This tag already exists on GitHub")
    else:
        require(tags.get(tag) == oid, "The remote tag changed or disappeared")
    return oid, tags


def check_stage(tag):
    check_git(tag)
    check_info((APP / "Contents/Info.plist").read_bytes(), tag)
    binary = APP / "Contents/MacOS/Air"
    arch = subprocess.check_output(["lipo", "-archs", binary], text=True).strip()
    require(arch == "arm64", "Expected an Apple Silicon build")
    require(not any(f.is_symlink() for f in APP.rglob("*")), "Unexpected bundle symlink")
    subprocess.run(["codesign", "--verify", "--strict", "--deep", APP], check=True)


if __name__ == "__main__":
    check_stage(os.environ["GITHUB_REF_NAME"])
