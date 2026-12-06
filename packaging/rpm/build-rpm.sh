#!/usr/bin/env bash
set -euo pipefail

repo_dir=$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")/../.." && pwd)
pkgdest="$repo_dir/.tools/packages"

runtime_root=$(mktemp -d --tmpdir goodix5503-rpm-build.XXXXXX)
trap 'rm -rf -- "$runtime_root"' EXIT
stage="$runtime_root/stage"
topdir="$runtime_root/rpmbuild"

bash "$repo_dir/scripts/test-libfprint-proto.sh"
bash "$repo_dir/scripts/install-from-source.sh" \
  --destdir "$stage" \
  --libdir lib64 \
  --fprintd-bin /usr/libexec/fprintd

mkdir -p "$topdir"/{BUILD,BUILDROOT,RPMS,SOURCES,SPECS,SRPMS} "$pkgdest"

file_list="$runtime_root/files.list"
{
  echo "%dir /usr/include/libfprint-2"
  echo "%dir /usr/lib/systemd/system/fprintd.service.d"
  (cd "$stage" && find . \( -type f -o -type l \) | sort | sed 's|^\.||')
} > "$file_list"

spec="$topdir/SPECS/libfprint-goodix5503.spec"
cat > "$spec" <<EOF
%define debug_package %{nil}

Name:           libfprint-goodix5503
Version:        1.94.100
Release:        45%{?dist}
Summary:        libfprint with Goodix 27c6:5503 (10062/10063) SIGFM support
License:        LGPL-2.1-or-later
URL:            https://github.com/RubarMo/goodix-5503-10062-linux
Provides:       libfprint = %{version}-%{release}
Provides:       libfprint(x86-64) = %{version}-%{release}
Conflicts:      libfprint
Requires:       python3-gobject
Recommends:     fprintd libnotify

%description
Custom build of libfprint v1.94.100 with the Goodix GF3258/GF3208 27c6:5503
driver supporting firmware 10062 and 10063, based on Duro02/goodix-5503-linux.
Requires a one-time local PSK pairing step via goodix-5503-setup.

%install
rm -rf %{buildroot}
cp -a "${stage}/." %{buildroot}/

%post
/sbin/ldconfig
udevadm hwdb --update || :
udevadm control --reload || :
systemctl daemon-reload || :
systemctl try-restart fprintd.service || :

%postun
/sbin/ldconfig
udevadm hwdb --update || :
udevadm control --reload || :
systemctl daemon-reload || :
systemctl try-restart fprintd.service || :

%files -f ${file_list}
EOF

rpmbuild --define "_topdir $topdir" -bb "$spec"
find "$topdir/RPMS" -name '*.rpm' -exec cp -v {} "$pkgdest/" \;
