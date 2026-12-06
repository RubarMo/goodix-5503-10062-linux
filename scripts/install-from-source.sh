#!/usr/bin/env bash
set -euo pipefail

repo_dir=$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")/.." && pwd)
pinned_source_commit="80a4b5ec612892c5c056c48dddaa561452cf37ec"
libfprint_repo_url="https://gitlab.freedesktop.org/libfprint/libfprint.git"

build_only=0
destdir=""
libdir=""
fprintd_bin=""

usage() {
  cat <<'EOF'
Usage: scripts/install-from-source.sh [OPTIONS]

Build and optionally install the Goodix 27c6:5503 (10062/10063) libfprint
driver from pinned upstream libfprint v1.94.100 on any Linux distribution.

Options:
  --build-only          Build and run unit/SIGFM tests without installing
  --destdir DIR         Stage installation into DIR (for packaging)
  --libdir RELPATH      Override meson --libdir relative to /usr
  --fprintd-bin PATH    Override fprintd binary path in systemd drop-in
  -h, --help            Show this help message
EOF
}

while [[ $# -gt 0 ]]; do
  case "$1" in
    --build-only)
      build_only=1
      shift
      ;;
    --destdir)
      destdir=${2:?--destdir requires a path}
      shift 2
      ;;
    --libdir)
      libdir=${2:?--libdir requires a relative path}
      shift 2
      ;;
    --fprintd-bin)
      fprintd_bin=${2:?--fprintd-bin requires a path}
      shift 2
      ;;
    -h|--help)
      usage
      exit 0
      ;;
    *)
      printf 'Unknown option: %s\n' "$1" >&2
      usage >&2
      exit 1
      ;;
  esac
done

if [[ $build_only -eq 0 && -z $destdir && $EUID -ne 0 ]]; then
  printf 'Please run with sudo to install system-wide, or pass --build-only / --destdir.\n' >&2
  exit 1
fi

for cmd in git patch meson ninja pkg-config python3; do
  if ! command -v "$cmd" >/dev/null 2>&1; then
    printf 'Missing required tool: %s\n' "$cmd" >&2
    exit 1
  fi
done

if ! pkg-config --exists opencv5 && ! pkg-config --exists opencv4; then
  printf 'OpenCV 4 or 5 development files are required (pkg-config opencv4/opencv5).\n' >&2
  exit 1
fi

if [[ -z $libdir ]]; then
  pc_libdir=$(pkg-config --variable=libdir libfprint-2 2>/dev/null || true)
  if [[ $pc_libdir == /usr/* ]]; then
    libdir=${pc_libdir#/usr/}
  elif [[ -d /usr/lib/x86_64-linux-gnu ]]; then
    libdir="lib/x86_64-linux-gnu"
  elif [[ -d /usr/lib64 && ! -L /usr/lib64 ]]; then
    libdir="lib64"
  else
    libdir="lib"
  fi
fi

if [[ -z $fprintd_bin ]]; then
  for candidate in /usr/libexec/fprintd /usr/lib/fprintd /usr/lib/x86_64-linux-gnu/fprintd; do
    if [[ -x $candidate ]]; then
      fprintd_bin=$candidate
      break
    fi
  done
  fprintd_bin=${fprintd_bin:-/usr/libexec/fprintd}
fi

if [[ -n ${LIBFPRINT_SOURCE:-} ]]; then
  source_dir=$LIBFPRINT_SOURCE
else
  source_dir="$repo_dir/.tools/libfprint-v1.94.100-source"
  if [[ ! -f "$source_dir/libfprint/meson.build" ]] ||
     [[ $(git -C "$source_dir" rev-parse HEAD 2>/dev/null || true) != "$pinned_source_commit" ]]; then
    rm -rf -- "$source_dir"
    mkdir -p -- "$source_dir"
    git -C "$source_dir" init -q
    git -C "$source_dir" remote add origin "$libfprint_repo_url"
    git -C "$source_dir" fetch --depth 1 origin "$pinned_source_commit"
    git -C "$source_dir" checkout --detach -q FETCH_HEAD
  fi
fi

if [[ ! -f "$source_dir/libfprint/meson.build" ]]; then
  printf 'libfprint source not found at %s\n' "$source_dir" >&2
  exit 1
fi
if [[ $(git -C "$source_dir" rev-parse HEAD 2>/dev/null || true) != "$pinned_source_commit" ]] ||
   [[ -n $(git -C "$source_dir" status --porcelain=v1 2>/dev/null || true) ]]; then
  printf 'libfprint source must be a clean checkout of %s\n' "$pinned_source_commit" >&2
  exit 1
fi

work_dir="$repo_dir/.tools/libfprint-source-build"
rm -rf -- "$work_dir"
mkdir -p -- "$work_dir"
cp -a -- "$source_dir/." "$work_dir/source"

patch -d "$work_dir/source" -p1 --forward --batch \
  < "$repo_dir/libfprint/patches/sigfm-core-v1.94.100.patch"
cp -a -- "$repo_dir/libfprint/sigfm" "$work_dir/source/libfprint/"
cp -- "$repo_dir/libfprint/drivers"/goodix5503* "$work_dir/source/libfprint/drivers/"
cp -- "$repo_dir/libfprint/tests"/test-goodix5503-sigfm* "$work_dir/source/tests/"

python3 - "$work_dir/source" <<'PY'
from pathlib import Path
import sys

source = Path(sys.argv[1])
top = source / "meson.build"
text = top.read_text()
old = "    'goodixmoc': {},\n"
new = "    'goodix5503': { 'helper': ['openssl'] },\n" + old
if text.count(old) != 1:
    raise SystemExit("unexpected driver metadata map")
top.write_text(text.replace(old, new))

lib = source / "libfprint/meson.build"
text = lib.read_text()
old_drivers = "    'goodixmoc' : files(\n        'drivers/goodixmoc/goodix.c',\n        'drivers/goodixmoc/goodix_proto.c',\n    ),\n"
new_drivers = "    'goodix5503' : files(\n        'drivers/goodix5503.c', 'drivers/goodix5503-proto.c',\n        'drivers/goodix5503-config.c', 'drivers/goodix5503-security.c',\n        'drivers/goodix5503-image.c', 'drivers/goodix5503-tls.c',\n    ),\n" + old_drivers
if text.count(old_drivers) != 1:
    raise SystemExit("unexpected libfprint driver source map")
text = text.replace(old_drivers, new_drivers)

old_headers = """    opencv_headers = declare_dependency(
        compile_args: ['-I' + opencv_pkg.get_variable(pkgconfig: 'includedir')],
    )"""
new_headers = """    opencv_cflags = run_command('pkg-config', '--cflags-only-I', opencv_pkg.name(), check: true).stdout().split()
    opencv_headers = declare_dependency(
        compile_args: opencv_cflags,
    )"""
if text.count(old_headers) != 1:
    raise SystemExit("unexpected opencv header snippet")
text = text.replace(old_headers, new_headers)

lib.write_text(text)
PY

meson setup "$work_dir/build" "$work_dir/source" \
  --prefix=/usr \
  --libdir="$libdir" \
  --buildtype=release \
  -Db_lto=true \
  -Ddrivers=goodix5503 \
  -Dintrospection=true \
  -Dinstalled-tests=false \
  -Ddoc=false \
  -Dudev_rules=enabled \
  -Dudev_hwdb=enabled

meson compile -C "$work_dir/build"
meson compile -C "$work_dir/build" udev-hwdb
cp "$work_dir/build/libfprint/autosuspend.hwdb" "$work_dir/source/data/autosuspend.hwdb"

python3 - "$work_dir/source/data/autosuspend.hwdb" <<'PY'
from pathlib import Path
import sys

text = Path(sys.argv[1]).read_text()
marker = '# Supported by libfprint driver goodix5503\n'
entry = marker + 'usb:v27C6p5503*\n ID_AUTOSUSPEND=1\n ID_PERSIST=0\n'
if text.count(marker) != 1 or text.count('usb:v27C6p5503*') != 1 or entry not in text:
    raise SystemExit('generated hwdb does not classify 27c6:5503 as supported')
unsupported = text.split('# Known unsupported devices', 1)
if len(unsupported) == 2 and 'usb:v27C6p5503*' in unsupported[1]:
    raise SystemExit('27c6:5503 remains in the unsupported hwdb section')
PY

meson test -C "$work_dir/build" --print-errorlogs \
  goodix5503-sigfm goodix5503-sigfm-core goodix5503-sigfm-detection \
  goodix5503-sigfm-gallery

if [[ $build_only -eq 1 ]]; then
  printf 'Build and all tests succeeded in %s/build\n' "$work_dir"
  exit 0
fi

install_args=()
if [[ -n $destdir ]]; then
  mkdir -p -- "$destdir"
  install_args+=(--destdir "$destdir")
  systemd_dropin_dir="$destdir/usr/lib/systemd/system/fprintd.service.d"
else
  systemd_dropin_dir="/etc/systemd/system/fprintd.service.d"
fi

meson install -C "$work_dir/build" "${install_args[@]}"

root_prefix=${destdir:-}
install -Dm0755 "$repo_dir/tools/goodix_enroll.py" \
  "$root_prefix/usr/bin/goodix5503-enroll"
install -Dm0644 "$repo_dir/packaging/systemd/fprintd.service.d/10-goodix-no-core.conf" \
  "$systemd_dropin_dir/10-goodix5503-no-core.conf"
install -d -m 0755 "$systemd_dropin_dir"
cat > "$systemd_dropin_dir/20-goodix5503-keep-running.conf" <<EOF
[Service]
ExecStart=
ExecStart=${fprintd_bin} --no-timeout
EOF
chmod 0644 "$systemd_dropin_dir/20-goodix5503-keep-running.conf"

install -Dm0755 "$repo_dir/packaging/systemd/goodix5503-fprintd-restart.sh" \
  "$root_prefix/usr/lib/systemd/system-sleep/goodix5503-fprintd-restart"
install -Dm0644 "$repo_dir/packaging/systemd/goodix-warmup.service" \
  "$root_prefix/usr/lib/systemd/user/goodix-warmup.service"

if [[ -z $destdir ]]; then
  ldconfig
  udevadm hwdb --update || true
  udevadm control --reload || true
  systemctl daemon-reload || true
  systemctl try-restart fprintd.service || true
  printf 'Installed libfprint-goodix5503 (libdir=%s, fprintd=%s)\n' "$libdir" "$fprintd_bin"
else
  printf 'Staged libfprint-goodix5503 into %s (libdir=%s, fprintd=%s)\n' "$destdir" "$libdir" "$fprintd_bin"
fi
