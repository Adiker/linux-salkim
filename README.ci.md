# Linux Salkim Zen 3 for Arch Linux and EndeavourOS

**English** · [Polski](README.ci.pl.md)

This fork builds a separate Salkim kernel package for Zen 3 Ryzen processors, including the Ryzen 7 5700X. It does not replace Arch's official `linux` package or its modules. You can keep the Arch kernel as the default and boot Salkim only when you want to use it.

## What CI builds and when

- The source is [linux-salkim](https://github.com/nanomatters/linux-salkim), not the latest development kernel from kernel.org. CI selects the newest **stable** release packaged in the upstream PKGBUILD and skips `-rc` releases.
- The schedule checks upstream daily at 03:37 UTC (GitHub may start the job later). The kernel build runs when the inputs have changed and there is no published release for those inputs. You can also start a run from **Actions → Build Salkim (Zen 3) → Run workflow**.
- The build does not use `-march=native` on the GitHub runner. It targets `znver3` and does not strip drivers based on the build machine's configuration. These packages require a processor that supports the target instruction set; they are not for every x86-64 CPU.
- The build uses a standard free public `ubuntu-24.04` runner, an Arch Linux container, all available cores, and a size-limited `ccache`. GitHub may disable the schedule after 60 days without activity in a public repository. You can enable it again in Actions.
- [GitHub Releases](https://github.com/Adiker/linux-salkim/releases) includes the kernel, matching headers as `.pkg.tar.zst` packages, and SHA-256 checksums. The source version and files needed to reproduce the build are published alongside the packages. A SHA-256 checksum lets you compare your download against the release. It is not an Arch package signature or a UEFI signature.

## Installation and updates

### Option 1: AUR (`linux-salkim-zen3-bin`)

Prebuilt packages from GitHub Releases are also available on the AUR as a split package (`linux-salkim-zen3-bin` and `linux-salkim-zen3-headers-bin`), updated automatically when a new release is published:

```bash
yay -S linux-salkim-zen3-bin linux-salkim-zen3-headers-bin
# or with paru:
paru -S linux-salkim-zen3-bin linux-salkim-zen3-headers-bin
```

Subsequent updates are handled automatically by your AUR helper (`yay -Syu` / `paru -Syu`). After installation, follow steps 3–4 below to verify initramfs, bootloader, and running modules.

### Option 2: Manual installation from GitHub Releases

1. Download **both packages from the same release** (`linux-salkim-zen3` and `linux-salkim-zen3-headers`) and `SHA256SUMS` from your [chosen release](https://github.com/Adiker/linux-salkim/releases) into an empty directory. Keep the official Arch kernel installed.
2. Verify the checksums, then install both packages. The checksum command must report two separate `.pkg.tar.zst: OK` lines. You do not need the other release assets to install:

   ```bash
   sha256sum --check --ignore-missing SHA256SUMS
   ```

   Only after both packages show `OK`, run:

   ```bash
   sudo pacman -U ./linux-salkim-zen3-[0-9]*.pkg.tar.zst \
                  ./linux-salkim-zen3-headers-[0-9]*.pkg.tar.zst
   ```

3. Before rebooting, check that the Salkim initramfs and boot entry were created (see below). For the first boot, select **Salkim** manually from the boot menu. Do not change the default entry until you have tested it.
4. After booting, verify that the expected kernel is running and that the modules are available:

   ```bash
   uname -r
   modinfo -k "$(uname -r)" amdgpu
   modinfo -k "$(uname -r)" ntsync
   dkms status                        # if you use DKMS
   ```

To update, download both new packages from the same release, verify their checksums, and repeat `pacman -U`. A regular `pacman -Syu` does not download files from GitHub Releases. Keep the previous pair of packages if you want to be able to roll back to an earlier Salkim build.

### Initramfs: dracut or mkinitcpio

The package uses Arch's `/usr/lib/modules/<kernel-version>/` layout and has its own `pkgbase` and `vmlinuz`. **Do not switch initramfs generators just for this kernel.**

- **EndeavourOS with GRUB and `eos-dracut`:** the pacman hook generates the initramfs for the new `pkgbase` during installation. Check for `/boot/vmlinuz-linux-salkim-zen3` and `/boot/initramfs-linux-salkim-zen3.img`. Read any hook errors. If the image was not generated, fix the problem before booting Salkim.
- **mkinitcpio:** check the hook output and boot files. If the hook created `/etc/mkinitcpio.d/linux-salkim-zen3.preset`, you can regenerate the initramfs locally with `sudo mkinitcpio -p linux-salkim-zen3`. Image names and paths depend on the preset.
- **Installations using `kernel-install`:** files may use a BLS or UKI layout instead of the paths above. There should be a separate entry for the correct `kernelrelease`; verify it with `bootctl list`.

### Bootloader

- **GRUB:** if Salkim does not appear after installation and your Arch or EndeavourOS installation uses the standard GRUB path, regenerate the menu with `sudo grub-mkconfig -o /boot/grub/grub.cfg`. Check that the regular kernel is still present and set as the default. With `GRUB_DEFAULT=0`, regenerating the menu may change the first entry. Check it before rebooting.
- **systemd-boot:** create a separate BLS entry with the Salkim kernel and initramfs available on the ESP or XBOOTLDR, or build a local UKI using your existing `kernel-install` configuration. Keep the correct root and disk-unlock options from your working entry. Do not overwrite the Arch kernel's boot files. Check the free space on the ESP before copying anything. A small EFI partition shared with Windows may not have room for a second set of images.

### Secure Boot and DKMS

- CI **does not sign the EFI file with your key** or add keys to UEFI. If Secure Boot is enabled, sign the actual kernel or UKI your bootloader loads using your existing local signing setup, such as `sbctl`. After each update, check again that the loaded file is signed. Do not remove existing keys as part of this installation. Without a trusted signature, your system may refuse to boot the kernel.
- **UEFI signatures, kernel module signatures, and SHA-256 checksums are not interchangeable.** If the running kernel requires signed modules, sign any DKMS modules you use with a key that the kernel trusts. Signing `vmlinuz` alone is not enough.
- Use matching `linux-salkim-zen3-headers` from the same release. The headers do not guarantee that every external module supports the new kernel. Check the build result for the specific DKMS module. If a module you need fails to build, do not switch to this kernel.
- **This is not the CachyOS EAC kernel.** A local signature may work with your Secure Boot setup, but it is not a signature that Epic accepts for Fortnite.

### AMDGPU and Proton Salkim

Sparse Mapping and User Queues come from the Salkim kernel. AMDGPU and the extended NTSync IOCP support are packaged as modules. Having a module in the package does not mean a particular machine is using those features. Use up-to-date Radeon firmware (`linux-firmware-amdgpu` on Arch), a compatible RADV driver, and [Proton Salkim](https://github.com/nanomatters/proton-salkim). `AMD_USERQ=1` is a Proton/RADV launch option; it does not modify the kernel on disk. Check the application log when A/B testing the same game. NTSync becomes available to userspace after the module loads and `/dev/ntsync` is created. Check the device and its permissions rather than changing them globally.

## Returning to the Arch kernel and uninstalling

1. Select the regular Arch kernel in GRUB or systemd-boot. `uname -r` should not show Salkim.
2. Remove **only** the Salkim packages:

   ```bash
   # If installed from AUR:
   sudo pacman -R linux-salkim-zen3-headers-bin linux-salkim-zen3-bin
   # If installed manually from GitHub Releases:
   sudo pacman -R linux-salkim-zen3-headers linux-salkim-zen3
   ```

3. Verify the boot menu. If you manually added a separate systemd-boot entry or UKI, remove only that entry and the Salkim files you added. If there is no GRUB hook, regenerate its menu. Do not remove the `linux` kernel, its initramfs, or your Secure Boot keys.

## Credits and licenses

The packaging builds on work by the Arch Linux, CachyOS, and [nanomatters/linux-salkim](https://github.com/nanomatters/linux-salkim) contributors. Original credits, patches, and licenses are preserved. [`LICENSE`](LICENSE) applies to the packaging repository. The built Linux kernel is [GPL-2.0-only with the syscall exception](https://www.kernel.org/doc/html/latest/process/license-rules.html), with additional licenses for individual files as indicated by their SPDX identifiers. Each release includes the source and build provenance for that specific build. When reporting a problem, include the package versions, the output of `uname -r`, and a link to the Actions run.

References: [mkinitcpio](https://wiki.archlinux.org/title/Mkinitcpio), [dracut](https://wiki.archlinux.org/title/Dracut), [kernel-install](https://wiki.archlinux.org/title/Kernel-install), [systemd-boot](https://www.freedesktop.org/software/systemd/man/latest/systemd-boot.html), [kernel module signing](https://www.kernel.org/doc/html/latest/admin-guide/module-signing.html).
