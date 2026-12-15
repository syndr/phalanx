#!/bin/bash
# Configuration for Hyprland desktop environment

# COPR Repos and packages needed from them
# lionheartp/Hyprland - hyprland, hyprpolkitagent, swww, cliphist, waybar-git
# erikreider/SwayNotificationCenter - SwayNotificationCenter
# errornointernet/packages - wallust
# tofik/nwg-shell - nwg-displays, nwg-look

# List of COPR repositories to be added and enabled
# solopasha/hyprland   # No longer getting updated
# Replaced with sdegler/hypr-test 11/21/2025
# Replaced sdegler/hypr-test with lionheartp/Hyprland  11/24/25

copr_repos=(
    # Enable for Fedora 43 and later
    lionheartp/Hyprland

    # Original source, maintainer appears to be AWOL!
    #solopasha/hyprland

    erikreider/SwayNotificationCenter
    errornointernet/packages
    tofik/nwg-shell

    # For swww
    alebastr/sway-extras

    # swaylock-plugin (+ -screensaver tooling, windowtolayer) F44 RPMs for the
    # xscreensaver lockscreen
    syndr/swaylock-plugin
)

# need to add: swww, hyprland-qtutils
# Package list for Hyprland configuration
hyprland_packages=(
  # Core Hyprland (polkit agent added conditionally below due to Qt conflicts on NVIDIA)
  hyprland

  # Terminal and launchers
  kitty wlogout

  # Theming and appearance
  kvantum qt5ct qt6ct qt6-qtsvg nwg-look hyprcursor hyprland-guiutils

  # Wallpaper and color
  swww wallust

  # Desktop components
  # waybar-git (lionheartp/alebastr COPRs): Fedora's waybar 0.15.0 predates Lua
  # dispatch, so workspace clicks fail on a Lua-configured Hyprland.
  waybar-git SwayNotificationCenter nwg-displays quickshell

  # Lan Mouse GitHub binary runtime deps (installed under non-RPM paths to avoid RPM collisions)
  libadwaita gtk4 libX11 libXtst

  # Screen locking and power management
  hyprlock hypridle

  # Screensaver lockscreen (swaylock-plugin + xscreensaver hacks, incl. GL)
  # swaylock-plugin/-screensaver/windowtolayer come from the syndr/swaylock-plugin
  # COPR; the xscreensaver-* hacks come from Fedora. hyprlock stays the fallback.
  # swaylock-plugin-screensaver (>= 1.8.6.2) ships the canonical lock launcher,
  # rofi hack picker, and thumbnail generator in /usr/bin (the dotfiles' copies
  # become thin wrappers around them). Xvfb powers the thumbnail generator;
  # ImageMagick, its other half, is already under "Scripting and helper tools".
  swaylock-plugin swaylock-plugin-screensaver windowtolayer
  xscreensaver-extras xscreensaver-extras-gss
  xscreensaver-gl xscreensaver-gl-base
  xorg-x11-server-Xvfb

  # Screenshot tools
  grim slurp swappy

  # Audio and media
  pavucontrol pamixer pipewire-alsa pipewire-utils playerctl
  mpv mpv-mpris cava

  # System utilities
  brightnessctl btop gnome-system-monitor nvtop
  network-manager-applet gvfs gvfs-mtp
  inxi fastfetch loupe mousepad qalculate-gtk yad

  # Scripting and helper tools (curl/jq are also used to resolve the Lan Mouse GitHub release)
  bc curl findutils gawk git ImageMagick jq openssl unzip wget2
  wl-clipboard cliphist xdg-user-dirs xdg-utils
  python3-requests python3-pip python3-pyquery

  # Extras
  hyprutils hyprgraphics hyprlang aquamarine
)

# Build dependencies for hyprpm (Hyprland plugin manager), installed in the
# image so plugins compile on the host. See
# docs/adr/ship-hyprpm-build-deps-in-hyprland-image.md.
#
# hyprland-git-devel ships the headers + hyprland.pc for the exact commit of
# the hyprland-git binary and pulls every -devel the headers need (aquamarine,
# hypr*, wayland, xcb, pango, ...). cmake/meson/ninja cover the build systems
# plugins use (and hyprpm's own header build). The rest is already in the
# bazzite base; it is listed so the requirement is explicit - hyprpm refuses
# to run without cmake, cpio, hyprwayland-scanner, pkg-config, git, g++, gcc.
hyprland_plugin_build_deps=(
  hyprland-git-devel
  cmake meson ninja-build
  gcc-c++ git-core cpio make pkgconf-pkg-config

  # Libraries plugins commonly build against that Hyprland's own headers do
  # not pull: hyprlang (hyprchroma, hyprtasking, Hyprspace), glm (hyprgrass,
  # via its wf-touch subproject).
  hyprlang-devel glm-devel
)

# Bazzite replaces some Fedora libraries with its own builds and excludes the
# Fedora ones, so the matching -devel packages only exist in the repos those
# builds come from - which are disabled by default:
#   terra-mesa        - mesa-libgbm-devel (Fedora mesa-* is excluded); see the
#                       "Mesa skew" step below for when it runs ahead of the base
#   fedora-multimedia - libheif-devel (else dnf downgrades libheif to Fedora's)
hyprland_plugin_build_repos=(
  terra-mesa
  fedora-multimedia
)

# Check for -v argument in $@
if [[ " $@ " =~ " -v " ]]; then
  TRACE=1
fi

if [[ "${TRACE:-0}" -ne 0 ]]; then
  set -ouex pipefail
else
  set -oue pipefail
fi

RELEASE="$(rpm -E %fedora)"
SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"

echo "Running base configuration for Fedora $RELEASE"
source ../base/build.sh

# Configure COPR repositories
echo "Enabling required COPR repositories"
for repo in "${copr_repos[@]}"; do
  echo "Enabling COPR repository: $repo"
  dnf5 copr enable -y "$repo"
done

# Add Qt-coupled Hyprland helpers only when the base image Qt is new enough.
# bazzite-nvidia can lag Fedora's Qt updates. dnf can replace qt6-qtbase in
# the rootfs (unlike rpm-ostree), but we keep the gate so the nvidia base's
# Qt stack is not upgraded under it.
QT_VERSION=$(rpm -q qt6-qtbase --queryformat '%{VERSION}' 2>/dev/null || echo "unknown")
echo "Detected Qt version: $QT_VERSION"
if [[ "$QT_VERSION" == "unknown" ]] ||
   [[ "$(printf '%s\n' "6.11" "$QT_VERSION" | sort -V | head -n1)" != "6.11" ]]; then
  echo "Qt $QT_VERSION is below 6.11 - using polkit-kde from the base image and skipping hyprland-qt-support"
else
  echo "Using Hyprland Qt support packages"
  hyprland_packages+=(hyprland-qt-support hyprpolkitagent)
fi

# Bazzite's base image ships Terra X (terra-xorg-x11-server-Xwayland), which
# conflicts with the xorg-x11-server-Xwayland that the Hyprland copr builds
# require. Swap it atomically for the classic Xorg Xwayland server (the same
# pattern bazzite itself uses for switcheroo-control -> cardwire). A plain
# `dnf5 remove` cascades on fc45: plasma-workspace and kwin require the
# xorg-x11-server-Xwayland capability and Terra X is the base's only provider
# of it, so the remove drags the whole login stack (plasmashell/plasmalogin/
# kwin) out of the image - the image would ship with no greeter. The swap
# keeps the capability satisfied in one transaction. Uses the copr's hyprland-git
# build (newer than the 0.56.2 stable); note it is a moving git snapshot - a
# broken snapshot fails the build in CI rather than shipping.
if rpm -q terra-xorg-x11-server-Xwayland >/dev/null 2>&1; then
  echo "Base image ships Terra X - swapping it for Xorg Xwayland"
  dnf5 swap -y terra-xorg-x11-server-Xwayland xorg-x11-server-Xwayland
fi
hyprland_packages[0]=hyprland-git

echo "Installing Hyprland and dependencies"
dnf5 install -y "${hyprland_packages[@]}"

# Canary: the login stack must survive the package operations above. If a
# future base change re-introduces the removal cascade (or drops the stack
# entirely), fail the build instead of shipping an image with no greeter.
command -v plasmalogin >/dev/null || { echo "FATAL: plasmalogin missing from image"; exit 1; }
command -v kwin_wayland >/dev/null || { echo "FATAL: kwin_wayland missing from image"; exit 1; }
test -L /etc/systemd/system/display-manager.service || { echo "FATAL: display-manager alias missing"; exit 1; }

# hyprpm plugin build dependencies. A separate transaction, so the extra repos
# below cannot influence the main package set above. --no-allow-downgrade fails
# the build instead of silently regressing a bazzite-overridden library if the
# base grows another override whose -devel we do not yet source correctly.
plugin_repo_args=()
# Captured first: `grep -q` closing a live pipe early would trip pipefail.
known_repos="$(dnf5 repo list --all | awk '{print $1}')"
for repo in "${hyprland_plugin_build_repos[@]}"; do
  if grep -qx "$repo" <<<"$known_repos"; then
    plugin_repo_args+=("--enablerepo=$repo")
  else
    echo "Repository $repo not present in this base - not enabling it"
  fi
done

# Mesa skew. Bazzite version-locks mesa to the build in the base image, while
# terra-mesa keeps only its latest build - so between a terra-mesa bump and the
# next bazzite stable no mesa-libgbm-devel matches the installed mesa-libgbm
# (the -devel requires the exact EVR) and the transaction below cannot resolve.
# For a patch-level skew, install terra-mesa's newer headers without the
# exact-version dependency instead of failing every hyprland/workstation build
# until bazzite catches up. A major.minor difference still fails the build.
# See docs/adr/tolerate-mesa-patch-skew-for-hyprpm-headers.md.
arch="$(rpm -E %_arch)"
gbm_evr="$(rpm -q --qf '%{EVR}' "mesa-libgbm.$arch")"
gbm_version="$(rpm -q --qf '%{VERSION}' "mesa-libgbm.$arch")"
gbm_devel_evrs="$(dnf5 repoquery -q "${plugin_repo_args[@]}" --qf '%{evr}\n' "mesa-libgbm-devel.$arch")"
if grep -qxF "$gbm_evr" <<<"$gbm_devel_evrs"; then
  echo "mesa-libgbm-devel $gbm_evr is available - no mesa skew"
else
  echo "No mesa-libgbm-devel matches the installed mesa-libgbm $gbm_evr"
  gbm_devel_latest="$(dnf5 repoquery -q --disablerepo='*' --enablerepo=terra-mesa --latest-limit=1 \
    --qf '%{version} %{evr}\n' "mesa-libgbm-devel.$arch" || true)"
  read -r gbm_devel_version gbm_devel_evr <<<"$gbm_devel_latest" || true
  if [[ -z "${gbm_devel_evr:-}" ]]; then
    echo "FATAL: terra-mesa offers no mesa-libgbm-devel to fall back to"
    exit 1
  fi
  if [[ "${gbm_devel_version%.*}" != "${gbm_version%.*}" ]]; then
    echo "FATAL: mesa-libgbm-devel $gbm_devel_evr is not a patch-level match for mesa-libgbm $gbm_evr"
    exit 1
  fi
  echo "::warning::mesa skew: base ships mesa-libgbm $gbm_evr, installing mesa-libgbm-devel $gbm_devel_evr headers"
  gbm_devel_dir="$(mktemp -d)"
  dnf5 download --disablerepo='*' --enablerepo=terra-mesa --destdir "$gbm_devel_dir" \
    "mesa-libgbm-devel-${gbm_devel_evr}.$arch"
  rpmkeys --import "/etc/pki/rpm-gpg/RPM-GPG-KEY-terra${RELEASE}-mesa"
  rpmkeys --checksig "$gbm_devel_dir"/*.rpm
  rpm -Uvh --nodeps "$gbm_devel_dir"/*.rpm
  rm -rf "$gbm_devel_dir"
fi

echo "Installing hyprpm plugin build dependencies"
dnf5 install -y --no-allow-downgrade "${plugin_repo_args[@]}" "${hyprland_plugin_build_deps[@]}"

# Canaries: hyprpm must be usable from first boot.
# Headers must be from the same build as the compositor, or every plugin
# compiled against them is rejected (or worse, loaded with a mismatched ABI).
hypr_evr="$(rpm -q --qf '%{EVR}' hyprland-git)"
hypr_devel_evr="$(rpm -q --qf '%{EVR}' hyprland-git-devel)"
if [[ "$hypr_evr" != "$hypr_devel_evr" ]]; then
  echo "FATAL: hyprland-git ($hypr_evr) and hyprland-git-devel ($hypr_devel_evr) differ"
  exit 1
fi
pkg-config --exists gbm || { echo "FATAL: pkg-config cannot resolve gbm (mesa-libgbm-devel)"; exit 1; }
pkg-config --exists hyprland || { echo "FATAL: pkg-config cannot resolve hyprland (missing -devel dependency?)"; exit 1; }
for dep in hyprpm cmake cpio hyprwayland-scanner pkg-config git g++ gcc; do
  command -v "$dep" >/dev/null || { echo "FATAL: hyprpm dependency missing from image: $dep"; exit 1; }
done
# Plugin libraries. hyprlang-devel must match the installed hyprlang, not
# Fedora's older build. glm ships no .pc; meson finds it through its CMake config.
pkg-config --exists hyprlang || { echo "FATAL: pkg-config cannot resolve hyprlang"; exit 1; }
hyprlang_evr="$(rpm -q --qf '%{EVR}' hyprlang)"
hyprlang_devel_evr="$(rpm -q --qf '%{EVR}' hyprlang-devel)"
if [[ "$hyprlang_evr" != "$hyprlang_devel_evr" ]]; then
  echo "FATAL: hyprlang ($hyprlang_evr) and hyprlang-devel ($hyprlang_devel_evr) differ"
  exit 1
fi
test -e /usr/share/cmake/glm/glmConfig.cmake || { echo "FATAL: glm CMake config missing (glm-devel)"; exit 1; }
# ...and installing ~120 -devel packages must not have disturbed the login stack.
command -v plasmalogin >/dev/null || { echo "FATAL: plasmalogin missing after plugin build deps"; exit 1; }
command -v kwin_wayland >/dev/null || { echo "FATAL: kwin_wayland missing after plugin build deps"; exit 1; }

echo "Installing Lan Mouse"
"${SCRIPT_DIR}/install-lan-mouse.sh"

# swaylock-plugin screensaver lockscreen runtime bits.
#
# /var/lib/xkb: swaylock-plugin's nested Xwayland compiles its keymap to
# /var/lib/xkb/server-N.xkm. /var is machine-local state (not in the ostree
# image), so the directory is created at boot via systemd-tmpfiles rather than
# mkdir here. See files/tmpfiles.d/swaylock-plugin-xkb.conf.
echo "Installing swaylock-plugin xkb tmpfiles config"
install -Dm644 "${SCRIPT_DIR}/files/tmpfiles.d/swaylock-plugin-xkb.conf" \
  /usr/lib/tmpfiles.d/swaylock-plugin-xkb.conf

# Portal backends must not be D-Bus-activated outside a graphical session:
# at logout under Hyprland/uwsm the compositor dies first, then
# xdg-desktop-portal re-activates its backends while closing portal sessions,
# and the doomed start ("cannot open display") leaves the unit failed for
# fumon to report at the next login. See files/systemd-user/ for details.
echo "Installing portal-backend graphical-session drop-ins"
for unit in xdg-desktop-portal-gtk plasma-xdg-desktop-portal-kde xdg-desktop-portal-hyprland; do
  install -Dm644 "${SCRIPT_DIR}/files/systemd-user/graphical-session-only.conf" \
    "/usr/lib/systemd/user/${unit}.service.d/10-graphical-session-only.conf"
done

# PAM: the swaylock-plugin RPM ships /etc/pam.d/swaylock-plugin as a
# %config(noreplace) file (lands in /usr/etc under ostree and merges at boot).
# Only write a fallback if it is somehow absent, so we never conflict with the
# RPM-owned file.
if [[ ! -e /etc/pam.d/swaylock-plugin && ! -e /usr/etc/pam.d/swaylock-plugin ]]; then
  echo "swaylock-plugin PAM file missing from RPM; installing fallback"
  install -Dm644 /dev/stdin /etc/pam.d/swaylock-plugin <<'EOF'
auth include login
EOF
else
  echo "swaylock-plugin PAM file provided by RPM"
fi
