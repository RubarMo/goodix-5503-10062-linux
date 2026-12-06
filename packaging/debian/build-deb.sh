#!/usr/bin/env bash
set -euo pipefail

repo_dir=$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")/../.." && pwd)
pkgdest="$repo_dir/.tools/packages"
version="1:1.94.100-45"

if [[ -z ${DISTRO_TAG:-} ]]; then
  if [[ -r /etc/os-release ]]; then
    # shellcheck disable=SC1091
    . /etc/os-release
    DISTRO_TAG="${ID:-linux}${VERSION_ID:-}"
  else
    DISTRO_TAG="linux"
  fi
fi

runtime_root=$(mktemp -d --tmpdir goodix5503-deb-build.XXXXXX)
trap 'rm -rf -- "$runtime_root"' EXIT
stage="$runtime_root/stage"
shlib_work="$runtime_root/shlib"

bash "$repo_dir/scripts/test-libfprint-proto.sh"
bash "$repo_dir/scripts/install-from-source.sh" \
  --destdir "$stage" \
  --libdir lib/x86_64-linux-gnu \
  --fprintd-bin /usr/libexec/fprintd

mkdir -p "$shlib_work/debian"
cat > "$shlib_work/debian/control" <<'EOF'
Source: libfprint-goodix5503
Section: libs
Priority: optional
Maintainer: RubarMo <96107174+RubarMo@users.noreply.github.com>

Package: libfprint-goodix5503
Architecture: amd64
EOF

shlib_deps=$(
  cd "$shlib_work"
  dpkg-shlibdeps -O "$stage/usr/lib/x86_64-linux-gnu/libfprint-2.so.2.0.0" \
    | sed 's/^shlibs:Depends=//'
)

mkdir -p "$stage/DEBIAN" "$pkgdest"
cat > "$stage/DEBIAN/control" <<EOF
Package: libfprint-goodix5503
Version: ${version}
Section: libs
Priority: optional
Architecture: amd64
Maintainer: RubarMo <96107174+RubarMo@users.noreply.github.com>
Homepage: https://github.com/RubarMo/goodix-5503-10062-linux
Provides: libfprint-2-2 (= ${version}), libfprint-2-tod1 (= ${version})
Conflicts: libfprint-2-2
Replaces: libfprint-2-2
Depends: ${shlib_deps}, python3, python3-gi
Recommends: fprintd, libnotify-bin
Description: libfprint with Goodix 27c6:5503 (10062/10063) SIGFM support
 Custom build of libfprint v1.94.100 with the Goodix GF3258/GF3208 27c6:5503
 driver supporting firmware 10062 and 10063, based on Duro02/goodix-5503-linux.
 Requires a one-time local PSK pairing step via goodix-5503-setup.
EOF

cat > "$stage/DEBIAN/postinst" <<'EOF'
#!/bin/sh
set -e
ldconfig
udevadm hwdb --update || true
udevadm control --reload || true
if [ -d /run/systemd/system ]; then
  systemctl daemon-reload || true
  systemctl try-restart fprintd.service || true
fi
EOF
chmod 0755 "$stage/DEBIAN/postinst"

cat > "$stage/DEBIAN/postrm" <<'EOF'
#!/bin/sh
set -e
ldconfig
udevadm hwdb --update || true
udevadm control --reload || true
if [ -d /run/systemd/system ]; then
  systemctl daemon-reload || true
  systemctl try-restart fprintd.service || true
fi
EOF
chmod 0755 "$stage/DEBIAN/postrm"

out_deb="$pkgdest/libfprint-goodix5503_1.94.100-45_${DISTRO_TAG}_amd64.deb"
dpkg-deb --build --root-owner-group "$stage" "$out_deb"
dpkg-deb --info "$out_deb"
printf 'Built Debian package: %s\n' "$out_deb"
