# Goodix `27c6:5503` Fingerprint Driver for Linux (`10062` & `10063`)

> **Big thanks & upstream credit:** This project is based on [**Duro02/goodix-5503-linux**](https://github.com/Duro02/goodix-5503-linux) (`LGPL-2.1-or-later`), with the full git history and [LICENSE](LICENSE) preserved. Nearly all of the reverse engineering, C driver, TLS/PSK pairing, white-box emulation, and SIGFM matching code was written by **Duro02**.

If your laptop has a Goodix `27c6:5503` fingerprint scanner (like the **Lenovo ThinkPad E14 Gen 3**) and upstream setup fails with:

```text
goodix-5503-setup: unsupported firmware/IAP: 'GF3208_RTSEC_APP_10062' / 'MILAN_RTSEC_IAP_10027'
```

this repository fixes that error so your fingerprint reader works on **Arch/Omarchy, Ubuntu, Debian, Fedora, openSUSE, and other Linux distros** — **without flashing or changing your sensor's firmware**.

---

## Does this work on my laptop?

Run this command in your terminal:

```bash
lsusb -d 27c6:5503
```

If it prints `Shenzhen Goodix Technology Co.,Ltd. Goodix FingerPrint Device` (`27c6:5503`), your laptop uses this sensor family.

| Component | Supported values |
| --- | --- |
| **USB ID** | `27c6:5503` |
| **MCU Chip ID** | `0x220f` (`GF3258 DN2`) |
| **App Firmware** | `GF3208_RTSEC_APP_10062`, `GF3258_RTSEC_APP_10062`, `GF3208_RTSEC_APP_10063`, `GF3258_RTSEC_APP_10063` |
| **IAP** | `MILAN_RTSEC_IAP_10027` |
| **Verified Laptop** | Lenovo ThinkPad E14 Gen 3 (`20Y700AHGE`, AMD Ryzen 7 5700U) on Arch / Omarchy |

> Other Goodix USB IDs or chip revisions (e.g. `0x2503` WN2) are automatically rejected safely with no writes.

---

## Step 1 — Install the driver

### Option A: Download a prebuilt package (easiest)

Download the matching file from the [**Releases page**](https://github.com/RubarMo/goodix-5503-10062-linux/releases) and install it:

- **Arch Linux / Omarchy:**
  ```bash
  sudo pacman -U --overwrite "*" libfprint-goodix5503-*.pkg.tar.zst
  sudo systemctl restart fprintd.service
  ```
- **Ubuntu 24.04 LTS / Debian 12 (Bookworm):**
  ```bash
  sudo apt install ./libfprint-goodix5503_*_amd64.deb
  ```
- **Fedora 41 / 42:**
  ```bash
  sudo dnf install --allowerasing ./libfprint-goodix5503-*.x86_64.rpm
  ```

### Option B: Build and install from source (works on *any* Linux distro)

If your distro isn't listed above (e.g. Linux Mint, Pop!_OS, openSUSE, newer Ubuntu/Fedora, NixOS/etc.), install the build tools and run the universal installer:

1. **Install prerequisites for your distro:**

   - **Arch / Manjaro / EndeavourOS / Omarchy:**
     ```bash
     sudo pacman -S --needed base-devel git meson ninja gobject-introspection \
       cairo opencv libgudev libgusb openssl pixman glib2-devel python python-pip \
       python-gobject fprintd curl innoextract
     ```
   - **Ubuntu / Debian / Mint / Pop!_OS:**
     ```bash
     sudo apt update
     sudo apt install -y build-essential git patch meson ninja-build pkg-config udev \
       gobject-introspection libgirepository1.0-dev libglib2.0-dev libcairo2-dev \
       libopencv-dev libgudev-1.0-dev libgusb-dev libssl-dev libpixman-1-dev \
       python3 python3-venv python3-pip python3-gi fprintd libpam-fprintd curl innoextract
     ```
   - **Fedora:**
     ```bash
     sudo dnf install -y gcc gcc-c++ git patch meson ninja-build pkgconf-pkg-config \
       gobject-introspection-devel glib2-devel cairo-devel opencv-devel \
       libgudev-devel libgusb-devel openssl-devel pixman-devel \
       python3 python3-pip python3-gobject fprintd curl innoextract
     ```
   - **openSUSE Tumbleweed:**
     ```bash
     sudo zypper install -y gcc gcc-c++ git patch meson ninja pkg-config \
       gobject-introspection-devel glib2-devel cairo-devel opencv-devel \
       libgudev-1_0-devel libgusb-devel libopenssl-devel pixman-devel \
       python3 python3-pip python3-gobject fprintd curl innoextract
     ```

2. **Clone and run the installer:**
   ```bash
   git clone https://github.com/RubarMo/goodix-5503-10062-linux.git
   cd goodix-5503-10062-linux
   sudo bash scripts/install-from-source.sh
   ```

Check that `fprintd` sees the sensor:

```bash
fprintd-list "$USER"
```

You should see `Goodix GF3258 Milan 5503` (with no fingers enrolled yet).

---

## Step 2 — Pair your sensor once

> **Why is this needed?** The sensor encrypts fingerprint images with a secret 32-byte key (PSK). Linux must share that key with the sensor once before fingerprint capture can work.
>
> **Important safety notes:**
> - This **never flashes or modifies sensor firmware**.
> - On dual-boot laptops, replacing the PSK will stop **Windows Hello** fingerprint login from working until you re-enroll in Windows.

Run these commands **as your normal user (do NOT put `sudo` in front of `goodix-5503-setup`)**:

```bash
git clone https://github.com/RubarMo/goodix-5503-10062-linux.git  # skip if already cloned
cd goodix-5503-10062-linux

python3 -m venv .venv
.venv/bin/pip install -e '.[whitebox]'

bash scripts/download-windows-drivers.sh
bash scripts/extract-windows-drivers.sh
.venv/bin/goodix-5503-setup
```

When prompted, type `REPLACE WINDOWS PAIRING` and enter your `sudo` password when requested. Look for `"operation": "pairing-ready"` and `"pairing": "matched"` at the end.

*(Want to inspect your sensor first without making any changes? Run `sudo .venv/bin/goodix-5503-probe --check-psk-state`.)*

---

## Step 3 — Enroll and use your fingerprint

1. **Enable fingerprint login (PAM):**
   - **Omarchy:** `omarchy setup security fingerprint` (handles both enrollment and PAM for `sudo`, polkit, and lock screen)
   - **Ubuntu / Debian:** `sudo pam-auth-update` → check **Fingerprint authentication**
   - **Fedora:** `sudo authselect enable-feature with-fingerprint`
   - **GNOME / KDE:** Open **Settings → Users → Fingerprint Login**

2. **Enroll a finger:**
   Use your desktop Settings app, or run the guided terminal helper (~49 presses with the same finger, lifting completely between presses):
   ```bash
   goodix5503-enroll --finger right-index-finger
   ```

3. **Test & manage fingerprints:**
   ```bash
   fprintd-verify                                # test matching
   fprintd-list "$USER"                          # list enrolled fingers
   fprintd-delete "$USER" -f right-index-finger  # delete one specific finger
   fprintd-delete "$USER"                        # delete all enrolled fingers
   ```

---

## Uninstall / Rollback to distro `libfprint`

- **Arch / Omarchy:**
  ```bash
  sudo pacman -S libfprint   # or: sudo pacman -S libfprint-git
  sudo systemctl restart fprintd.service
  ```
- **Ubuntu / Debian:**
  ```bash
  sudo apt install --reinstall libfprint-2-2
  sudo systemctl restart fprintd.service
  ```
- **Fedora:**
  ```bash
  sudo dnf swap libfprint-goodix5503 libfprint
  sudo systemctl restart fprintd.service
  ```

---

## What changed compared to `Duro02/goodix-5503-linux`

| File | Change |
| --- | --- |
| [`libfprint/drivers/goodix5503.c`](libfprint/drivers/goodix5503.c) | Accept `GF3258_RTSEC_APP_10062` and `GF3208_RTSEC_APP_10062` alongside both `10063` strings. |
| [`src/goodix5503/provision.py`](src/goodix5503/provision.py) | Accept `10062` alongside `10063` while keeping `MILAN_RTSEC_IAP_10027` and confirmation gates intact. |
| [`src/goodix5503/setup.py`](src/goodix5503/setup.py) | Check against `SUPPORTED_FIRMWARES` in `_root_check()`. |
| [`packaging/arch/audit-package.sh`](packaging/arch/audit-package.sh) | Accept distro OpenCV sonames (`libopencv_*.so.500`, `.so.501`, etc.). |
| [`scripts/install-from-source.sh`](scripts/install-from-source.sh) | Universal source build & install script for all Linux distros. |
| [`packaging/debian/build-deb.sh`](packaging/debian/build-deb.sh), [`packaging/rpm/build-rpm.sh`](packaging/rpm/build-rpm.sh) | Automated `.deb` (Ubuntu/Debian) and `.rpm` (Fedora) packagers. |

---

## Offline tests & deeper docs

Run the offline unit and C protocol tests (no hardware needed):

```bash
PYTHONPATH=src .venv/bin/python -m unittest discover -s tests -v
bash scripts/test-libfprint-proto.sh
```

More technical details from upstream:
- [Fresh enrolment design & validation](docs/fresh-enrollment-2026-09-22.md)
- [Driver & SIGFM matcher plan](docs/libfprint-driver-plan.md)
- [Protocol sequence & evidence](docs/official-10063-sequence.md)
- [Systemd drop-ins & sleep hook](packaging/systemd/README.md)
- [Upstream Chinese README](README_zh.md)

---

## Credits & License

All core driver, protocol, security, and matcher work belongs to [**Duro02/goodix-5503-linux**](https://github.com/Duro02/goodix-5503-linux) and the open-source projects it builds on:

- [libfprint](https://gitlab.freedesktop.org/libfprint/libfprint) (`LGPL-2.1-or-later`) — driver framework (pinned to commit `80a4b5ec...`; downloaded during build, not vendored here).
- [goodix-fp-linux-dev/goodix-fp-dump](https://github.com/goodix-fp-linux-dev/goodix-fp-dump) ([MIT](https://github.com/goodix-fp-linux-dev/goodix-fp-dump/blob/master/LICENSE), reference commits `cc43bb3b`, `718ee3c1`) — `0xa0` framing & command reference.
- [goodix-fp-linux-dev/libfprint SIGFM branch](https://github.com/goodix-fp-linux-dev/libfprint/tree/0x00002a/libfprint-sigfm) (`LGPL-2.1-or-later`, reference commit `7ebe0c80`) — SIFT + CLAHE + geometric matching (`sigfm.cpp/hpp`).
- [AndyHazz/goodix53x5-libfprint](https://github.com/AndyHazz/goodix53x5-libfprint) (reference commit `309d4c69`) — referenced for SIGFM wiring only.

Licensed under [`LGPL-2.1-or-later`](LICENSE). Proprietary Windows binaries (`artifacts/windows-driver/`) and personal PSK backups (`artifacts/device-backup/`) are excluded via [`.gitignore`](.gitignore) and never distributed.
