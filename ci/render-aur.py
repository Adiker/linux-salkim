#!/usr/bin/env python3
"""Render the AUR PKGBUILD and .SRCINFO for linux-salkim-zen3-bin."""
import argparse
import pathlib
import re
import sys

REPO_URL = "https://github.com/Adiker/linux-salkim"
PKGBASE = "linux-salkim-zen3-bin"
HEADERS_PKG = "linux-salkim-zen3-headers-bin"
UPSTREAM_PKGBASE = "linux-salkim-zen3"
DEFAULT_MAINTAINER = "Adiker <40745238+Adiker@users.noreply.github.com>"

KERNEL_DEPENDS = ("coreutils", "kmod", "initramfs")
KERNEL_OPTDEPENDS = (
    "wireless-regdb: to set the correct wireless channels of your country",
    "linux-firmware: firmware images needed for some devices",
    "modprobed-db: Keeps track of EVERY kernel module that has ever been probed - useful for those of us who make localmodconfig",
    "scx-scheds: to use sched-ext schedulers",
)
KERNEL_PROVIDES = (
    "VIRTUALBOX-GUEST-MODULES",
    "WIREGUARD-MODULE",
    "KSMBD-MODULE",
    "NTSYNC-MODULE",
)
HEADERS_DEPENDS = (
    "binutils",
    "clang",
    "glibc",
    "libelf",
    "libgcc",
    "lld",
    "llvm",
    "openssl",
    "pahole",
    "xxhash",
    "zlib",
    "zstd",
)


def parse_version(version: str) -> tuple[str, str]:
    match = re.fullmatch(r"([0-9]+\.[0-9]+(?:\.[0-9]+)?)-([0-9]+(?:\.[0-9]+)?)", version)
    if not match:
        raise ValueError(f"invalid release version: {version!r}")
    return match.group(1), match.group(2)


def validate_sha256(value: str, label: str) -> str:
    if not re.fullmatch(r"[0-9a-f]{64}", value):
        raise ValueError(f"invalid {label} sha256: {value!r}")
    return value


def parse_sha256sums(path: pathlib.Path, version: str) -> tuple[str, str]:
    kernel_name = f"{UPSTREAM_PKGBASE}-{version}-x86_64.pkg.tar.zst"
    headers_name = f"{UPSTREAM_PKGBASE}-headers-{version}-x86_64.pkg.tar.zst"
    found: dict[str, str] = {}
    for line in path.read_text(encoding="utf-8").splitlines():
        line = line.strip()
        if not line:
            continue
        parts = line.split(maxsplit=1)
        if len(parts) != 2:
            raise ValueError(f"malformed SHA256SUMS line: {line!r}")
        digest, name = parts[0], parts[1].lstrip("*")
        found[name] = validate_sha256(digest, name)
    for name in (kernel_name, headers_name):
        if name not in found:
            raise ValueError(f"missing {name} in {path}")
    return found[kernel_name], found[headers_name]


def render_pkgbuild(
    pkgver: str,
    pkgrel: str,
    tag: str,
    kernel_sha256: str,
    headers_sha256: str,
    maintainer: str,
) -> str:
    optdepends_lines = "\n    ".join(f"'{item}'" for item in KERNEL_OPTDEPENDS)
    headers_depends_lines = "\n    ".join(HEADERS_DEPENDS)
    return f"""# Maintainer: {maintainer}
# Prebuilt AMD Zen 3 (znver3) Linux Salkim kernel packages from GitHub Releases.

pkgbase={PKGBASE}
pkgname=('{PKGBASE}' '{HEADERS_PKG}')
pkgver={pkgver}
pkgrel={pkgrel}
_tag='{tag}'
_upstream_pkgbase='{UPSTREAM_PKGBASE}'
pkgdesc='Linux Salkim kernel with AMDGPU and ntsync IOCP improvements (prebuilt for AMD Zen 3)'
arch=('x86_64')
url='{REPO_URL}'
license=('GPL-2.0-only')
options=('!strip' '!debug' '!lto')
source_x86_64=(
  "${{url}}/releases/download/${{_tag}}/${{_upstream_pkgbase}}-${{pkgver}}-${{pkgrel}}-x86_64.pkg.tar.zst"
  "${{url}}/releases/download/${{_tag}}/${{_upstream_pkgbase}}-headers-${{pkgver}}-${{pkgrel}}-x86_64.pkg.tar.zst"
)
noextract=(
  "${{_upstream_pkgbase}}-${{pkgver}}-${{pkgrel}}-x86_64.pkg.tar.zst"
  "${{_upstream_pkgbase}}-headers-${{pkgver}}-${{pkgrel}}-x86_64.pkg.tar.zst"
)
sha256sums_x86_64=(
  '{kernel_sha256}'
  '{headers_sha256}'
)

package_{PKGBASE}() {{
  pkgdesc='The Linux Salkim kernel and modules with AMDGPU and ntsync IOCP improvements (prebuilt for AMD Zen 3)'
  depends=({' '.join(f"'{d}'" for d in KERNEL_DEPENDS)})
  optdepends=(
    {optdepends_lines}
  )
  provides=(
    {' '.join(KERNEL_PROVIDES)}
    "${{_upstream_pkgbase}}=${{pkgver}}-${{pkgrel}}"
  )
  conflicts=("${{_upstream_pkgbase}}")

  bsdtar -xf "${{srcdir}}/${{_upstream_pkgbase}}-${{pkgver}}-${{pkgrel}}-x86_64.pkg.tar.zst" \\
    --exclude='.BUILDINFO' --exclude='.MTREE' --exclude='.PKGINFO' \\
    -C "${{pkgdir}}"
}}

package_{HEADERS_PKG}() {{
  pkgdesc='Headers and scripts for building modules for the Linux Salkim kernel (prebuilt for AMD Zen 3)'
  depends=(
    {headers_depends_lines}
    "{PKGBASE}=${{pkgver}}-${{pkgrel}}"
  )
  provides=(
    LINUX-HEADERS
    "${{_upstream_pkgbase}}-headers=${{pkgver}}-${{pkgrel}}"
  )
  conflicts=("${{_upstream_pkgbase}}-headers")

  bsdtar -xf "${{srcdir}}/${{_upstream_pkgbase}}-headers-${{pkgver}}-${{pkgrel}}-x86_64.pkg.tar.zst" \\
    --exclude='.BUILDINFO' --exclude='.MTREE' --exclude='.PKGINFO' \\
    -C "${{pkgdir}}"
}}
"""


def render_srcinfo(
    pkgver: str,
    pkgrel: str,
    tag: str,
    kernel_sha256: str,
    headers_sha256: str,
) -> str:
    kernel_file = f"{UPSTREAM_PKGBASE}-{pkgver}-{pkgrel}-x86_64.pkg.tar.zst"
    headers_file = f"{UPSTREAM_PKGBASE}-headers-{pkgver}-{pkgrel}-x86_64.pkg.tar.zst"
    lines = [
        f"pkgbase = {PKGBASE}",
        "\tpkgdesc = Linux Salkim kernel with AMDGPU and ntsync IOCP improvements (prebuilt for AMD Zen 3)",
        f"\tpkgver = {pkgver}",
        f"\tpkgrel = {pkgrel}",
        f"\turl = {REPO_URL}",
        "\tarch = x86_64",
        "\tlicense = GPL-2.0-only",
        f"\tnoextract = {kernel_file}",
        f"\tnoextract = {headers_file}",
        "\toptions = !strip",
        "\toptions = !debug",
        "\toptions = !lto",
        f"\tsource_x86_64 = {REPO_URL}/releases/download/{tag}/{kernel_file}",
        f"\tsource_x86_64 = {REPO_URL}/releases/download/{tag}/{headers_file}",
        f"\tsha256sums_x86_64 = {kernel_sha256}",
        f"\tsha256sums_x86_64 = {headers_sha256}",
        "",
        f"pkgname = {PKGBASE}",
        "\tpkgdesc = The Linux Salkim kernel and modules with AMDGPU and ntsync IOCP improvements (prebuilt for AMD Zen 3)",
        *(f"\tdepends = {d}" for d in KERNEL_DEPENDS),
        *(f"\toptdepends = {o}" for o in KERNEL_OPTDEPENDS),
        *(f"\tprovides = {p}" for p in KERNEL_PROVIDES),
        f"\tprovides = {UPSTREAM_PKGBASE}={pkgver}-{pkgrel}",
        f"\tconflicts = {UPSTREAM_PKGBASE}",
        "",
        f"pkgname = {HEADERS_PKG}",
        "\tpkgdesc = Headers and scripts for building modules for the Linux Salkim kernel (prebuilt for AMD Zen 3)",
        *(f"\tdepends = {d}" for d in HEADERS_DEPENDS),
        f"\tdepends = {PKGBASE}={pkgver}-{pkgrel}",
        "\tprovides = LINUX-HEADERS",
        f"\tprovides = {UPSTREAM_PKGBASE}-headers={pkgver}-{pkgrel}",
        f"\tconflicts = {UPSTREAM_PKGBASE}-headers",
        "",
    ]
    return "\n".join(lines)


def main() -> int:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--version", required=True, help="Release version (pkgver-pkgrel), e.g. 7.4.0-7")
    parser.add_argument("--tag", required=True, help="GitHub Release tag")
    parser.add_argument("--sha256sums", type=pathlib.Path, help="Path to release SHA256SUMS file")
    parser.add_argument("--kernel-sha256", help="SHA-256 of kernel .pkg.tar.zst")
    parser.add_argument("--headers-sha256", help="SHA-256 of headers .pkg.tar.zst")
    parser.add_argument("--maintainer", default=DEFAULT_MAINTAINER, help="Maintainer header value")
    parser.add_argument("--outdir", type=pathlib.Path, required=True, help="Output directory for PKGBUILD and .SRCINFO")
    args = parser.parse_args()

    if not re.fullmatch(r"[A-Za-z0-9._+-]+", args.tag):
        parser.error(f"invalid tag: {args.tag!r}")
    pkgver, pkgrel = parse_version(args.version)

    if args.sha256sums:
        kernel_sha256, headers_sha256 = parse_sha256sums(args.sha256sums, args.version)
    elif args.kernel_sha256 and args.headers_sha256:
        kernel_sha256 = validate_sha256(args.kernel_sha256, "kernel")
        headers_sha256 = validate_sha256(args.headers_sha256, "headers")
    else:
        parser.error("provide either --sha256sums or both --kernel-sha256 and --headers-sha256")

    args.outdir.mkdir(parents=True, exist_ok=True)
    (args.outdir / "PKGBUILD").write_text(
        render_pkgbuild(pkgver, pkgrel, args.tag, kernel_sha256, headers_sha256, args.maintainer),
        encoding="utf-8",
    )
    (args.outdir / ".SRCINFO").write_text(
        render_srcinfo(pkgver, pkgrel, args.tag, kernel_sha256, headers_sha256),
        encoding="utf-8",
    )
    return 0


if __name__ == "__main__":
    try:
        raise SystemExit(main())
    except ValueError as error:
        print(f"render-aur: {error}", file=sys.stderr)
        raise SystemExit(1)
