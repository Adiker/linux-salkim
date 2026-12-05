#!/usr/bin/env bash
# Build the pinned upstream stable Salkim recipe as an unprivileged user.
# SPDX-License-Identifier: GPL-3.0-only
set -Eeuo pipefail

die() { printf 'error: %s\n' "$*" >&2; exit 1; }
[[ $# = 4 ]] || die 'usage: ci/build.sh UPSTREAM_SHA PKGDIR VERSION OUTDIR'
rev=$1
series=$2
version=$3
out=$4
[[ $rev =~ ^[0-9a-f]{40}$ && $series =~ ^linux-salkim-[0-9]+\.[0-9]+$ &&
   $version =~ ^[0-9]+\.[0-9]+(\.[0-9]+)?-[0-9]+(\.[0-9]+)?$ && $out = /* ]] ||
  die 'expected a pinned upstream commit, stable package series/version and an absolute output directory'
[[ $version = "${series#linux-salkim-}".* || $version = "${series#linux-salkim-}"-* ]] || die 'stable version does not match package series'
[[ $EUID != 0 ]] || die 'use a non-root makepkg user'
[[ $(uname -m) = x86_64 ]] || die 'x86_64 build host required'

root=$(git rev-parse --show-toplevel)
[[ $(realpath -- "$out") = "$out" ]] || die 'output path must be canonical'
mkdir -p -- "$out"
[[ -z $(find "$out" -mindepth 1 -maxdepth 1 -print -quit) ]] ||
  die 'output directory must be empty'
work=$(mktemp -d "${TMPDIR:-/tmp}/salkim-build.XXXXXXXX")
trap 'rm -rf -- "$work"' EXIT
base=linux-salkim-zen3
recipe=$work/recipe
mkdir -p -- "$recipe" "$work/upstream" "$work/download" "$work/pkgs" "$work/rebuild"
git -C "$work/upstream" init -q
git -C "$work/upstream" fetch --no-tags --depth=1 https://github.com/nanomatters/linux-salkim.git "$rev"
[[ $(git -C "$work/upstream" rev-parse FETCH_HEAD) = "$rev" ]] || die 'packaging commit did not match'
git -C "$work/upstream" archive "$rev" "$series" LICENSE | tar -xf - -C "$work/rebuild"
mv -- "$work/rebuild/$series" "$work/rebuild/upstream-recipe"
cp -a -- "$work/rebuild/upstream-recipe/." "$recipe/"

# Adapt the package, not the kernel patches. Fail closed if upstream changes the
# recipe format. Force a fixed target rather than compiling for the runner CPU.
python - "$recipe/PKGBUILD" "$version" <<'PY'
import pathlib
import re
import sys

path = pathlib.Path(sys.argv[1])
text = path.read_text()
version = re.findall(r"^pkgver=([0-9]+(?:\.[0-9]+){1,2})$", text, re.M)
release = re.findall(r"^pkgrel=([0-9]+(?:\.[0-9]+)?)$", text, re.M)
if len(version) != 1 or len(release) != 1 or f"{version[0]}-{release[0]}" != sys.argv[2]:
    sys.exit("upstream recipe is not the selected stable pkgver-pkgrel")
if not re.search(r'^_srcname=kernel-salkim$', text, re.M):
    sys.exit("upstream kernel source naming changed")
old = 'pkgbase="linux-$_pkgsuffix"'
if text.count(old) != 1:
    sys.exit("upstream package naming changed")
text = text.replace(old, "pkgbase=linux-salkim-zen3")
text, n = re.subn(r"^        CC=clang$", "        'CC=ccache clang'", text, flags=re.M)
if n != 1:
    sys.exit("upstream ThinLTO compiler invocation changed")
old = "thin) scripts/config -e LTO_CLANG_THIN;;"
if text.count(old) != 1:
    sys.exit("upstream ThinLTO configuration changed")
text = text.replace(old, "thin) scripts/config -d LTO_NONE -d LTO_CLANG_FULL "
                         "-d LTO_CLANG_THIN_DIST -e LTO_CLANG_THIN;;")
path.write_text(text)
PY
kernel_rev=$(sed -nE 's/^_kernel_commit=([0-9a-f]{40})$/\1/p' "$recipe/PKGBUILD")
[[ $kernel_rev =~ ^[0-9a-f]{40}$ ]] || die 'kernel source must be pinned by full commit SHA'
head_epoch=$(git -C "$work/upstream" show -s --format=%ct "$rev")

# Preseed makepkg's source mirror with the exact commit instead of cloning years
# of Linux history, and let makepkg validate all its upstream source checksums.
git init -q --bare "$work/download/kernel-salkim"
git -C "$work/download/kernel-salkim" remote add origin https://github.com/nanomatters/kernel-salkim.git
git -C "$work/download/kernel-salkim" fetch --no-tags --depth=1 origin "$kernel_rev:refs/heads/salkim-source"
git -C "$work/download/kernel-salkim" symbolic-ref HEAD refs/heads/salkim-source
[[ $(git -C "$work/download/kernel-salkim" rev-parse HEAD) = "$kernel_rev" ]] ||
  die 'kernel commit did not match'

export SOURCE_DATE_EPOCH=$head_epoch
export SRCDEST=$work/download PKGDEST=$work/pkgs BUILDDIR=$recipe
export PACKAGER='Adiker Linux Salkim CI'
export _processor_opt=generic _use_llvm_lto=thin _use_current=no
export _build_debug=no _localmodcfg=no _makenconfig=no _makexconfig=no
export KCFLAGS='-march=znver3 -mtune=znver3'
export CCACHE_DIR=${CCACHE_DIR:-$work/ccache} CCACHE_BASEDIR=$work
export CCACHE_COMPILERCHECK=content CCACHE_NOHASHDIR=true
MAKEFLAGS="-j$(nproc)"
export MAKEFLAGS
mkdir -p -- "$CCACHE_DIR"
ccache --max-size "${CCACHE_MAXSIZE:-2G}"
ccache --zero-stats
clang -march=znver3 -mtune=znver3 -x c -fsyntax-only /dev/null

# Preserve Arch defaults but avoid disproportionately expensive package
# compression. Module compression remains controlled by upstream.
cat > "$work/makepkg.conf" <<'CONF'
source /etc/makepkg.conf
PKGEXT='.pkg.tar.zst'
COMPRESSZST=(zstd -c -T2 -8 -)
CONF
cd -- "$recipe"
makepkg --config "$work/makepkg.conf" --nobuild --holdver --noconfirm
src=$recipe/src/kernel-salkim
[[ $(git -C "$src" rev-parse HEAD) = "$kernel_rev" ]] || die 'prepared checkout kernel SHA changed'
krel=$(<"$src/version")
[[ $krel =~ ^[0-9][0-9A-Za-z._+-]*-salkim-zen3$ ]] || die "unexpected kernel ABI: $krel"
grep -Fxq 'CONFIG_LTO_CLANG_THIN=y' "$src/.config"
grep -Fxq '# CONFIG_X86_NATIVE_CPU is not set' "$src/.config"
grep -Fxq 'CONFIG_DRM_AMDGPU=m' "$src/.config"
grep -Fxq 'CONFIG_NTSYNC=m' "$src/.config"
grep -Fq 'NTSYNC_IOC_CREATE_IOCP' "$src/include/uapi/linux/ntsync.h"
grep -Eq '^#define[[:space:]]+AMDGPU_SALKIM_OP_VA_BATCH[[:space:]]' "$src/include/uapi/drm/amdgpu_salkim.h"
grep -Eq '^#define[[:space:]]+AMDGPU_SALKIM_OP_USERQ_CREATE[[:space:]]' "$src/include/uapi/drm/amdgpu_salkim.h"

# Provide the corresponding prepared source, exact config, release recipe,
# original packaging/patches, applicable source snapshots and build scripts.
mkdir -p -- "$work/rebuild/build-recipe" "$work/rebuild/ci" "$work/rebuild/source-inputs"
cp -- "$recipe/PKGBUILD" "$recipe/config" "$work/makepkg.conf" "$work/rebuild/build-recipe/"
cp -- "$src/.config" "$work/rebuild/build-recipe/prepared.config"
cp -- "$root/ci/build.sh" "$work/rebuild/ci/"
[[ ! -f $root/ci/resolve.py ]] || cp -- "$root/ci/resolve.py" "$work/rebuild/ci/"
if [[ -d $root/.github/workflows ]]; then
  mkdir -p -- "$work/rebuild/.github"
  cp -a -- "$root/.github/workflows" "$work/rebuild/.github/"
fi
find "$work/download" -maxdepth 1 -type f -name '*.patch' \
  -exec cp -- {} "$work/rebuild/source-inputs/" \;
cat > "$work/rebuild/BUILDING.md" <<DESC
# Corresponding source for $base $version

Packaging upstream: https://github.com/nanomatters/linux-salkim/tree/$rev
Kernel upstream: https://github.com/nanomatters/kernel-salkim/tree/$kernel_rev
Kernel release: $krel. CPU target: AMD Zen 3, not a generic x86-64 build.
Kernel licensing is described in kernel-salkim/COPYING; packaging license is rebuild/LICENSE.

The kernel-salkim directory is the complete prepared source tree and contains
the exact .config. Patches are already applied. To compile this tree with the
dependency set listed in build-recipe/PKGBUILD:

    cd kernel-salkim
    make LLVM=1 CC="ccache clang" KCFLAGS="-march=znver3 -mtune=znver3" LOCALVERSION="" -j"\$(nproc)" all

The exact packaging orchestration is in rebuild/ci/build.sh and the original
packaging inputs are in upstream-recipe and source-inputs.
DESC
source_asset=$base-$version-corresponding-source.tar.zst
tar --sort=name --mtime="@$SOURCE_DATE_EPOCH" --owner=0 --group=0 --numeric-owner \
  --exclude='kernel-salkim/.git' -C "$recipe/src" -cf - kernel-salkim -C "$work" rebuild |
  zstd -q -T2 -8 -o "$work/$source_asset"
(( $(stat -c %s "$work/$source_asset") < 2147483648 )) ||
  die 'corresponding source exceeds GitHub Releases per-asset limit'

# Build from exactly the source tree already captured above.
makepkg --config "$work/makepkg.conf" --noextract --holdver --noconfirm
grep -Eq -- '(^|[[:space:]])-march=znver3([[:space:]]|$)' "$src/init/.main.o.cmd" ||
  die 'could not verify the actual kernel compiler target'
grep -Eq -- '(^|[[:space:]])-mtune=znver3([[:space:]]|$)' "$src/init/.main.o.cmd" ||
  die 'could not verify the actual kernel compiler tuning'
ccache --show-stats

kernel=$base-$version-x86_64.pkg.tar.zst
headers=$base-headers-$version-x86_64.pkg.tar.zst
module_dir=usr/lib/modules/$krel
for name in "$kernel" "$headers"; do
  [[ -s $work/pkgs/$name ]] || die "missing expected package: $name"
  (( $(stat -c %s "$work/pkgs/$name") < 2147483648 )) ||
    die "$name exceeds GitHub Releases per-asset limit"
  bsdtar -xOf "$work/pkgs/$name" .PKGINFO > "$work/$name.pkginfo"
  grep -Fxq "pkgver = $version" "$work/$name.pkginfo"
  grep -Fxq 'arch = x86_64' "$work/$name.pkginfo"
  if grep -Eq '^(conflict|replaces) = linux($|[<>=])' "$work/$name.pkginfo"; then
    die "package conflicts with the standard Arch kernel: $name"
  fi
  bsdtar -tf "$work/pkgs/$name" > "$work/$name.files"
  [[ $(awk -F/ '$1=="usr" && $2=="lib" && $3=="modules" && length($4) {print $4}' \
      "$work/$name.files" | sort -u) = "$krel" ]] || die "package includes a different module ABI: $name"
done
grep -Fxq "pkgname = $base" "$work/$kernel.pkginfo"
grep -Fxq "pkgname = $base-headers" "$work/$headers.pkginfo"
grep -Fxq "depend = $base" "$work/$headers.pkginfo"
for leaf in vmlinuz pkgbase; do
  grep -Fxq "$module_dir/$leaf" "$work/$kernel.files"
done
grep -Eq '/amdgpu\.ko(\.(zst|xz|gz))?$' "$work/$kernel.files"
grep -Eq '/ntsync\.ko(\.(zst|xz|gz))?$' "$work/$kernel.files"
[[ $(bsdtar -xOf "$work/pkgs/$kernel" "$module_dir/pkgbase") = "$base" ]]
for leaf in Makefile Module.symvers .config include/generated/utsrelease.h; do
  grep -Fxq "$module_dir/build/$leaf" "$work/$headers.files"
done
grep -Fxq "usr/src/$base" "$work/$headers.files"

# Compile an external module against the packaged headers just as DKMS would;
# never install or load either the kernel or this test module on the runner.
mkdir -p -- "$work/extracted" "$work/smoke"
bsdtar -xf "$work/pkgs/$headers" -C "$work/extracted"
cat > "$work/smoke/Makefile" <<'MAKE'
obj-m := salkim_ci_smoke.o
MAKE
cat > "$work/smoke/salkim_ci_smoke.c" <<'C'
#include <linux/module.h>
static int __init salkim_ci_init(void) { return 0; }
static void __exit salkim_ci_exit(void) {}
module_init(salkim_ci_init);
module_exit(salkim_ci_exit);
MODULE_LICENSE("GPL");
C
make LLVM=1 -C "$work/extracted/$module_dir/build" M="$work/smoke" modules
vermagic=$(modinfo -F vermagic "$work/smoke/salkim_ci_smoke.ko")
[[ $vermagic = "$krel "* ]] || die "external module ABI mismatch: $vermagic"

{
  printf 'Packaging upstream: %s\nKernel upstream: %s\n' "$rev" "$kernel_rev"
  printf 'Build automation: %s\n' "$(git -C "$root" rev-parse HEAD)"
  printf 'Version: %s\nPackage base: %s\nKernel release: %s\n' "$version" "$base" "$krel"
  printf 'Architecture: x86_64, -march=znver3 -mtune=znver3\nCompiler mode: Clang ThinLTO\n'
  printf 'Kernel config: CONFIG_DRM_AMDGPU=m, CONFIG_NTSYNC=m\n'
  printf 'Source checks: AMDGPU sparse mapping, User Queues, NTSync IOCP\n'
  printf 'External LLVM module build passed; vermagic: %s\n' "$vermagic"
  printf 'Secure Boot: no UEFI signature; apply your own trusted signing procedure.\n'
  printf '\nToolchain versions:\n'
  clang --version
  ld.lld --version
  rustc --version
  pahole --version
} > "$work/build-info.txt"
mv -- "$work/pkgs/$kernel" "$work/pkgs/$headers" "$work/$source_asset" "$work/build-info.txt" "$out/"
cd -- "$out"
sha256sum "$kernel" "$headers" "$source_asset" build-info.txt > SHA256SUMS
sha256sum --check SHA256SUMS
