#!/usr/bin/env python3
"""Resolve the highest, statically declared stable Arch recipe without sourcing it."""
import argparse
import hashlib
import pathlib
import re
import subprocess


def git(*args: str) -> bytes:
    return subprocess.check_output(("git", *args))


def assignment(text: str, name: str) -> str:
    match = re.search(
        rf"(?m)^[ \t]*{re.escape(name)}=(?:'([^'\n]*)'|\"([^\"\n]*)\"|([^\s#]+))[ \t]*(?:#.*)?$",
        text,
    )
    return next(v for v in match.groups() if v is not None) if match else ""


def feed(h, name: str, data: bytes) -> None:
    h.update(name.encode())
    h.update(b"\0" + str(len(data)).encode() + b"\0" + data)


def resolve(ref: str) -> dict[str, str]:
    revision = git("rev-parse", "--verify", f"{ref}^{{commit}}").decode().strip()
    candidates = []
    for path in git("ls-tree", "-r", "--name-only", "-z", revision).decode().split("\0"):
        match = re.fullmatch(r"(linux-salkim-([0-9]+)\.([0-9]+))/PKGBUILD", path)
        if not match:
            continue
        recipe = git("show", f"{revision}:{path}").decode()
        version, release = (assignment(recipe, key) for key in ("pkgver", "pkgrel"))
        if not re.fullmatch(r"[0-9]+\.[0-9]+(?:\.[0-9]+)?", version):
            if re.fullmatch(r"[0-9]+\.[0-9]+[._-]?rc[0-9]+", version):
                continue
            raise ValueError(f"{path}: unrecognized pkgver {version!r}")
        if version.split(".")[:2] != list(match.groups()[1:]):
            raise ValueError(f"{path}: version does not match series: {version}")
        pin = assignment(recipe, "_kernel_commit")
        if not re.fullmatch(r"[0-9]+(?:\.[0-9]+)?", release) or not re.fullmatch(r"[a-f0-9]{40}", pin):
            raise ValueError(f"{path}: missing or invalid pkgrel or kernel pin")
        key = tuple(map(int, version.split("."))), tuple(map(int, release.split(".")))
        candidates.append((key, match[1], f"{version}-{release}", pin))
    if not candidates:
        raise ValueError("No versioned stable Salkim Arch PKGBUILD found")

    _, pkgdir, package_version, pin = max(candidates)
    fingerprint = hashlib.sha256()
    feed(fingerprint, "recipe/series", pkgdir.encode())
    for path in git("ls-tree", "-r", "--name-only", "-z", revision, "--", pkgdir, "LICENSE").decode().split("\0"):
        if not path or pathlib.PurePosixPath(path).name == ".SRCINFO" or path.endswith(".spec"):
            continue
        feed(fingerprint, f"upstream/{path}", git("show", f"{revision}:{path}"))
    for path in sorted([pathlib.Path("ci/build.sh"), *pathlib.Path("ci").glob("package-*")]):
        feed(fingerprint, str(path), path.read_bytes())
    digest = fingerprint.hexdigest()
    return dict(upstream_sha=revision, pkgdir=pkgdir, version=package_version, kernel_sha=pin,
                fingerprint=digest, tag=f"zen3-v{package_version}-{digest[:16]}")


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("ref", help="already fetched upstream commit or ref")
    args = parser.parse_args()
    try:
        for key, value in resolve(args.ref).items():
            print(f"{key}={value}")
    except (ValueError, subprocess.CalledProcessError) as error:
        parser.exit(1, f"resolver: {error}\n")
