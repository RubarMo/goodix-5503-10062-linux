# Goodix 27c6:5503 Fingerprint Driver for Linux (Firmware 10062 / ThinkPad E14 Gen 3)

> **Upstream attribution & license:** This project is a derivative of [**Duro02/goodix-5503-linux**](https://github.com/Duro02/goodix-5503-linux) under [`LGPL-2.1-or-later`](LICENSE), with the full upstream git history and license preserved. Huge thanks to **Duro02** for reverse-engineering the protocol and building the C `libfprint` driver, TLS/PSK pairing flow, white-box emulation, Arch packaging, and SIGFM matcher integration — nearly all of the engineering in this repository is theirs.

## Why this repository exists

Many Lenovo laptops — including the **Lenovo ThinkPad E14 Gen 3** — ship with the Goodix `27c6:5503` fingerprint sensor running application firmware **`GF3208_RTSEC_APP_10062`** (instead of `10063`). Upstream `Duro02/goodix-5503-linux` strictly pins `10063` and refuses to pair or activate `10062` devices:

```text
goodix-5503-setup: unsupported firmware/IAP: 'GF3208_RTSEC_APP_10062' / 'MILAN_RTSEC_IAP_10027'
```

Hardware validation on a ThinkPad E14 Gen 3 (`20Y700AHGE`) showed that `GF3208_RTSEC_APP_10062` shares the same MCU chip ID (`0x220f`, `GF3258 DN2`), IAP (`MILAN_RTSEC_IAP_10027`), OTP/DAC derivation, POV check (`0xD6`), R-family PSK verification/write (`0xE4`/`0xE0`), TLS handshake (`0xD0`), runtime config upload (`0x90`), FDT, and encrypted image capture (`0x20`/`0xB2`). Extending the firmware pin allows the full driver, enrollment, `fprintd-verify`, and PAM (`sudo`, `polkit`, lock screen) to work **without flashing or downgrading sensor firmware**.

This repository also fixes the Arch Linux package audit check for **OpenCV 5.1** (`libopencv_*.so.501`) and documents the required `glib2-devel` (`glib-mkenums`) build dependency.

## Tested hardware & supported firmware

| Field | Value |
| --- | --- |
| **USB ID** | `27c6:5503` (Shenzhen Goodix Technology Co., Ltd.) |
| **MCU Chip ID** | `0x220f` (`GF3258 DN2`) |
| **Supported App Firmware** | `GF3208_RTSEC_APP_10062`, `GF3258_RTSEC_APP_10062`, `GF3208_RTSEC_APP_10063`, `GF3258_RTSEC_APP_10063` |
| **Supported IAP** | `MILAN_RTSEC_IAP_10027` |
| **Verified Laptop** | Lenovo ThinkPad E14 Gen 3 (`20Y700AHGE`, AMD Ryzen 7 5700U) |
| **Verified OS** | Arch Linux / Omarchy (OpenCV 5.1, `fprintd` 1.94.5) |

Other Goodix USB PIDs, chip IDs, or IAP versions are not supported.

## Changes from upstream (`Duro02/goodix-5503-linux`)

| File | Change |
| --- | --- |
| [`libfprint/drivers/goodix5503.c`](libfprint/drivers/goodix5503.c) | Accept `GF3258_RTSEC_APP_10062` and `GF3208_RTSEC_APP_10062` alongside both `10063` identity strings. |
| [`src/goodix5503/provision.py`](src/goodix5503/provision.py) | Add `SUPPORTED_FIRMWARES` including `10062` while keeping `MILAN_RTSEC_IAP_10027` and confirmation gates intact. |
| [`src/goodix5503/setup.py`](src/goodix5503/setup.py) | Check against `SUPPORTED_FIRMWARES` in `_root_check()`. |
| [`packaging/arch/audit-package.sh`](packaging/arch/audit-package.sh) | Match `libopencv_{core,features,imgproc}.so.<n>` so Arch's OpenCV 5.1 (`.so.501`) passes the package audit. |

## Step-by-step installation (Arch Linux / Omarchy)

### 1. Check your sensor and install prerequisites

Confirm your laptop has the `27c6:5503` device and install build dependencies (including `glib2-devel` for `glib-mkenums` and `opencv` for SIGFM):

```bash
lsusb -d 27c6:5503

sudo pacman -S --needed base-devel git meson ninja gobject-introspection \
  cairo opencv libgudev libgusb openssl pixman glib2-devel python python-pip curl innoextract
```

Clone this repository:

```bash
git clone https://github.com/RubarMo/goodix-5503-10062-linux.git
cd goodix-5503-10062-linux
```

### 2. Optional read-only probe (no writes)

Create the Python virtual environment and run the strictly read-only probe to check your firmware, IAP, and PSK state before changing anything:

```bash
python -m venv .venv
.venv/bin/pip install -e '.[whitebox]'
sudo .venv/bin/goodix-5503-probe --check-psk-state
```

Expect `"firmware": "GF3208_RTSEC_APP_10062"` (or `10063`) and `"iap": "MILAN_RTSEC_IAP_10027"`.

### 3. Build and install `libfprint-goodix5503`

Build the reproducible Arch package (runs protocol, SIGFM, and audit checks twice) and install it:

```bash
bash packaging/arch/build-package.sh
sudo pacman -U --overwrite "*" .tools/packages/libfprint-goodix5503-*.pkg.tar.zst
sudo systemctl restart fprintd.service
fprintd-list "$USER"
```

`fprintd-list "$USER"` should detect `Goodix GF3258 Milan 5503`. The package also installs systemd helpers (fprintd keep-alive, core-dump prevention, suspend/resume restart hook, and an optional warm-up unit — see [`packaging/systemd/README.md`](packaging/systemd/README.md)).

### 4. One-time PSK pairing

The host and sensor must share a 32-byte PSK before TLS image capture can work. Download and extract the official Lenovo Windows driver package (used locally via Unicorn emulation of `SecWhiteEncrypt` — never installed or flashed to the sensor), then run the interactive setup tool **as your normal desktop user (not `sudo`)**:

```bash
bash scripts/download-windows-drivers.sh
bash scripts/extract-windows-drivers.sh
.venv/bin/goodix-5503-setup
```

> **Important:** `goodix-5503-setup` **never modifies or flashes sensor firmware**, and never runs silently on install. It backs up readable sensor PSK records to `artifacts/device-backup/`, warns you that replacing the sensor PSK will break existing Windows Hello pairing, requires typing `REPLACE WINDOWS PAIRING` to confirm, writes the new random PSK once, verifies readback, and installs `/var/lib/fprint/goodix5503/psk.bin` (`0600`, root-owned).

### 5. Enroll, verify, and manage fingerprints

- **On Omarchy** (enrolls and configures PAM for `sudo`, `polkit`, and lock screen):
  ```bash
  omarchy setup security fingerprint
  ```
- **Guided terminal enrollment** (works on any Arch setup with `fprintd` PAM already configured; ~49 presses, lift fully between presses):
  ```bash
  goodix5503-enroll --finger right-index-finger
  ```
- **Manage and test enrolled fingers**:
  ```bash
  fprintd-list "$USER"
  fprintd-verify
  fprintd-delete "$USER" -f right-index-finger
  ```

## Safety guarantees & rollback

- **No firmware writes:** Nothing in this repo erases or flashes sensor firmware.
- **No secrets in git:** [`.gitignore`](.gitignore) excludes `artifacts/device-backup/`, `artifacts/windows-driver/`, `.tools/`, and `.venv/`.
- **Rollback to distro `libfprint` at any time:**
  ```bash
  sudo pacman -S libfprint   # or libfprint-git on Omarchy
  sudo systemctl restart fprintd.service
  ```

## Documentation & tests

- Upstream design, enrollment, and protocol notes in [`docs/`](docs/):
  - [Fresh enrolment design and validation](docs/fresh-enrollment-2026-09-22.md)
  - [Driver & matcher architecture](docs/libfprint-driver-plan.md)
  - [10063 protocol sequence & evidence](docs/official-10063-sequence.md)
  - [Systemd helpers](packaging/systemd/README.md)
  - [Upstream Chinese README](README_zh.md)
- Offline test suites (no hardware required):
  ```bash
  PYTHONPATH=src .venv/bin/python -m unittest discover -s tests -v
  bash scripts/test-libfprint-proto.sh
  ```

## Credits & license

All credit for the reverse engineering, driver architecture, security model, and SIGFM integration goes to [**Duro02/goodix-5503-linux**](https://github.com/Duro02/goodix-5503-linux) and the open-source projects it builds upon:

- [libfprint](https://gitlab.freedesktop.org/libfprint/libfprint) (`LGPL-2.1-or-later`): driver framework, state machine, enrolment/verification flow (pinned to upstream commit `80a4b5ec...`; not vendored in this repo).
- [goodix-fp-linux-dev/goodix-fp-dump](https://github.com/goodix-fp-linux-dev/goodix-fp-dump) ([MIT](https://github.com/goodix-fp-linux-dev/goodix-fp-dump/blob/master/LICENSE), reference commits `cc43bb3b`, `718ee3c1`): 5503 protocol framing reference (`0xa0` outer frame, checksums, command set).
- [goodix-fp-linux-dev/libfprint SIGFM branch](https://github.com/goodix-fp-linux-dev/libfprint/tree/0x00002a/libfprint-sigfm) (`LGPL-2.1-or-later`, reference commit `7ebe0c80`): SIFT + CLAHE + geometric matching (`sigfm.cpp/hpp` retain upstream copyright headers).
- [AndyHazz/goodix53x5-libfprint](https://github.com/AndyHazz/goodix53x5-libfprint) (reference commit `309d4c69`): referenced only for SIGFM integration wiring.

This project is licensed under [`LGPL-2.1-or-later`](LICENSE). Proprietary Windows binaries, device credentials (PSK/backups/templates), and local fingerprint images are not distributed with this repository.
