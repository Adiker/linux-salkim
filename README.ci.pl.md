# Linux Salkim Zen 3 dla Arch Linux i EndeavourOS

[English](README.ci.md) · **Polski**

Ten fork buduje osobny pakiet kernela Salkim dla Ryzenów Zen 3, w tym Ryzen 7 5700X. Nie zastępuje oficjalnego pakietu Arch `linux` ani jego modułów. Możesz zachować kernel Arch jako domyślny i uruchamiać Salkim tylko wtedy, gdy chcesz go użyć.

## Co i kiedy buduje CI

- Źródłem jest [linux-salkim](https://github.com/nanomatters/linux-salkim), a nie najnowszy rozwojowy kernel ze strony kernel.org. Automat wybiera najwyższe **stabilne** wydanie przygotowane w upstreamowym PKGBUILD; wydania `-rc` pomija.
- Harmonogram sprawdza upstream codziennie o 03:37 UTC (GitHub może uruchomić zadanie później). Ciężka kompilacja uruchamia się, jeśli zmieniły się wejścia i nie ma jeszcze opublikowanego wydania dla tej wersji wejść. Nowe uruchomienie możesz zlecić również przez **Actions → workflow budowania kernela → Run workflow**.
- Build nie stosuje `-march=native` z procesu GitHub Runnera. Kompilacja kernela celuje w `znver3`, bez wycinania sterowników na podstawie konfiguracji maszyny budującej. Paczki są przeznaczone dla procesorów zgodnych z tym zestawem instrukcji, nie dla każdego CPU x86-64.
- Kompilacja używa standardowego, bezpłatnego runnera publicznego `ubuntu-24.04`, Arch Linux w kontenerze, wszystkich dostępnych rdzeni oraz ograniczonego cache `ccache`. Po 60 dniach bez aktywności w publicznym repo GitHub może wyłączyć harmonogram; można go włączyć ponownie w Actions.
- [GitHub Releases](https://github.com/Adiker/linux-salkim/releases) zawiera kernel, pasujące headers w formacie `.pkg.tar.zst` oraz sumy SHA-256. Informacje o wersji źródeł i pliki potrzebne do odtworzenia kompilacji są publikowane obok pakietów. SHA-256 pozwala porównać pobrany plik z plikiem z wydania; nie jest podpisem pakietu Arch ani podpisem UEFI.

## Instalacja i aktualizacja

### Opcja 1: AUR (`linux-salkim-zen3-bin`)

Gotowe pakiety z GitHub Releases są dostępne także w AUR jako pakiet dzielony (`linux-salkim-zen3-bin` i `linux-salkim-zen3-headers-bin`), aktualizowany automatycznie po publikacji nowego wydania:

```bash
yay -S linux-salkim-zen3-bin linux-salkim-zen3-headers-bin
# lub z paru:
paru -S linux-salkim-zen3-bin linux-salkim-zen3-headers-bin
```

Kolejne aktualizacje wykonuje Twój helper AUR (`yay -Syu` / `paru -Syu`). Po instalacji sprawdź punkty 3–4 poniżej (initramfs, bootloader i moduły).

### Opcja 2: Ręczna instalacja z GitHub Releases

1. Z [wybranego wydania](https://github.com/Adiker/linux-salkim/releases) pobierz **oba pakiety z tej samej wersji** (`linux-salkim-zen3` i `linux-salkim-zen3-headers`) oraz `SHA256SUMS` do pustego katalogu. Zostaw zainstalowany oficjalny kernel Arch.
2. Zweryfikuj sumy i zainstaluj oba pakiety. W wyniku komendy z sumami muszą być dwie osobne pozycje `.pkg.tar.zst: OK`; pozostałych assetów nie musisz pobierać do instalacji:

   ```bash
   sha256sum --check --ignore-missing SHA256SUMS
   ```

   Dopiero gdy obie paczki mają wynik `OK`, uruchom:

   ```bash
   sudo pacman -U ./linux-salkim-zen3-[0-9]*.pkg.tar.zst \
                  ./linux-salkim-zen3-headers-[0-9]*.pkg.tar.zst
   ```

3. Przed restartem sprawdź, czy initramfs i wpis rozruchowy Salkim powstały (patrz niżej). Na pierwszy start wybierz ręcznie **Salkim** z menu. Nie zmieniaj domyślnego wpisu, dopóki nie sprawdzisz działania.
4. Po uruchomieniu sprawdź, czy działa właściwe jądro i czy moduły są dostępne:

   ```bash
   uname -r
   modinfo -k "$(uname -r)" amdgpu
   modinfo -k "$(uname -r)" ntsync
   dkms status                        # jeśli używasz DKMS
   ```

Aktualizacja: pobierz obie nowe paczki z jednego wydania, sprawdź sumy i powtórz `pacman -U`. Zwykłe `pacman -Syu` nie pobiera plików z GitHub Releases. Zatrzymaj poprzednią parę pobranych paczek, jeśli chcesz mieć możliwość powrotu do wcześniejszego Salkima.

### Initramfs: dracut lub mkinitcpio

Pakiet używa archowego układu `/usr/lib/modules/<wersja-kernela>/` z własnym `pkgbase` i `vmlinuz`. **Nie przełączaj generatora initramfs tylko dla tego kernela.**

- **EndeavourOS z GRUB i `eos-dracut`:** hook pacmana generuje initramfs dla nowego `pkgbase` przy instalacji. Sprawdź `/boot/vmlinuz-linux-salkim-zen3` oraz `/boot/initramfs-linux-salkim-zen3.img`. Czytaj błędy hooka; jeśli obraz nie powstał, nie restartuj do Salkima, dopóki nie naprawisz generowania.
- **mkinitcpio:** sprawdź output hooka i pliki startowe; jeśli powstał preset `/etc/mkinitcpio.d/linux-salkim-zen3.preset`, możesz lokalnie odtworzyć initramfs poleceniem `sudo mkinitcpio -p linux-salkim-zen3`. Nazwy i ścieżki obrazów zależą od presetu.
- **Instalacje używające `kernel-install`:** pliki mogą być w układzie BLS lub UKI zamiast w powyższych ścieżkach. Powinien istnieć osobny wpis dla poprawnego `kernelrelease`; zweryfikuj go przez `bootctl list`.

### Bootloader

- **GRUB:** jeśli Salkim nie pojawił się po instalacji, a używasz standardowej ścieżki GRUB w Arch/EndeavourOS, odtwórz menu: `sudo grub-mkconfig -o /boot/grub/grub.cfg`. Sprawdź także, czy zwykły kernel nadal jest obecny i wskazany jako domyślny. Przy `GRUB_DEFAULT=0` pierwszy wpis może się zmienić po odtworzeniu menu; przed restartem nie zakładaj, że pozostał ten sam.
- **systemd-boot:** dodaj osobny wpis typu BLS z obrazem i initramfs Salkima dostępnych na ESP lub XBOOTLDR, albo wygeneruj lokalny UKI zgodnie z istniejącą konfiguracją `kernel-install`. Zachowaj poprawne opcje root i ewentualnego odblokowania dysku ze swojego działającego wpisu. Nie nadpisuj plików startowych kernela Arch. Przed kopiowaniem sprawdź pojemność ESP; mała partycja EFI współdzielona z Windowsem nie musi pomieścić drugiego kompletu obrazów.

### Secure Boot i DKMS

- CI **nie podpisuje pliku EFI Twoim kluczem** i niczego nie dodaje do kluczy UEFI. Przy włączonym Secure Boot podpisz lokalnie rzeczywisty kernel/UKI, który ładuje Twój bootloader, zgodnie ze swoim obecnym sposobem podpisywania, np. z `sbctl`. Upewnij się ponownie po każdej aktualizacji, że ładowany plik jest podpisany. Nie usuwaj istniejących kluczy w ramach tej instalacji. Bez Twojego zaufanego podpisu system może odmówić uruchomienia kernela.
- **Podpis UEFI, podpisy modułów i sumy SHA-256 nie są tym samym.** Jeśli działający kernel wymaga podpisów modułów, używane moduły DKMS muszą być podpisane kluczem, któremu on ufa; samo podpisanie vmlinuz nie wystarczy.
- Używaj pasujących `linux-salkim-zen3-headers` z tego samego wydania. Obecność headers nie gwarantuje, że każdy zewnętrzny moduł obsłuży nową wersję kernela. Ufaj wynikowi budowania konkretnego modułu DKMS; przy błędzie nie przechodź na ten kernel, jeśli moduł jest niezbędny.
- **To nie jest kernel CachyOS EAC.** Lokalny podpis może wystarczyć do Twojego Secure Boot, ale nie jest podpisem uznawanym przez Epic dla Fortnite.

### AMDGPU i Proton Salkim

Kod Sparse Mapping i User Queues jest z kernela Salkim, a AMDGPU i rozszerzony NTSync IOCP wchodzą do pakietu jako moduły. Sam fakt, że moduł jest w paczce, nie potwierdza jeszcze wykorzystania funkcji na konkretnej maszynie. Użyj aktualnego firmware dla Radeon (na Arch `linux-firmware-amdgpu`), zgodnego RADV i [Proton Salkim](https://github.com/nanomatters/proton-salkim). `AMD_USERQ=1` to opcja uruchomienia po stronie Protona/RADV i nie zmienia kernela na dysku. Sprawdź log aplikacji przy porównaniu A/B tej samej gry. NTSync jest dostępny dla użytkownika po załadowaniu modułu i utworzeniu `/dev/ntsync`; sprawdź urządzenie i uprawnienia, nie wymuszaj ich globalnie.

## Powrót do kernela Arch i odinstalowanie

1. W menu GRUB lub systemd-boot wybierz zwykły kernel Arch. `uname -r` nie powinno wskazywać Salkima.
2. Usuń **tylko** pakiety Salkima:

   ```bash
   # Jeśli instalowano z AUR:
   sudo pacman -R linux-salkim-zen3-headers-bin linux-salkim-zen3-bin
   # Jeśli instalowano ręcznie z GitHub Releases:
   sudo pacman -R linux-salkim-zen3-headers linux-salkim-zen3
   ```

3. Zweryfikuj menu. Jeśli dodałeś oddzielny wpis systemd-boot lub UKI ręcznie, usuń wyłącznie swój wpis i pliki Salkima. W GRUB w razie braku hooka wygeneruj menu ponownie. Nie usuwaj kernela `linux`, jego initramfs ani kluczy Secure Boot.

## Autorzy i licencje

Pakowanie opiera się na pracy autorów Arch Linux, CachyOS i [nanomatters/linux-salkim](https://github.com/nanomatters/linux-salkim). Zachowane są oryginalne uwagi o autorach, patche i licencje. [`LICENSE`](LICENSE) dotyczy repozytorium pakowania; kompilowany Linux jest [GPL-2.0-only z wyjątkiem dla wywołań systemowych](https://www.kernel.org/doc/html/latest/process/license-rules.html), z dodatkowymi licencjami poszczególnych plików zgodnie z ich SPDX. W Releases źródła i metadane pochodzenia przypisane są do konkretnego buildu. Do zgłoszenia błędu dołącz wersję pakietów, `uname -r` i link do przebiegu Actions.

Dokumentacja: [mkinitcpio](https://wiki.archlinux.org/title/Mkinitcpio), [dracut](https://wiki.archlinux.org/title/Dracut), [kernel-install](https://wiki.archlinux.org/title/Kernel-install), [systemd-boot](https://www.freedesktop.org/software/systemd/man/latest/systemd-boot.html), [moduły i podpisy](https://www.kernel.org/doc/html/latest/admin-guide/module-signing.html).
