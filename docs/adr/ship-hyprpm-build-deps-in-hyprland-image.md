# Ship hyprpm build dependencies in the hyprland image

## Status

Proposed — 2026-12-07. Build-verified locally against `bazzite:stable`
(Fedora 45).

## Context

`hyprpm`, Hyprland's plugin manager, compiles plugins on the user's machine
against the headers of the exact Hyprland commit that is running. The hyprland
image ships the `hyprpm` binary but, until now, none of what it needs to build
anything: no Hyprland headers, no `-devel` packages, no cmake/meson/ninja.

The previous answer was a `ujust setup-hyprland-build` recipe that created a
Fedora distrobox, installed the toolchain there, and copied hyprpm's cache
(headers, state, built `.so` files) between container and host with `init` /
`sync` / `sync-force` actions. It existed because installing the build
dependencies on the image was recorded as failing with "gcc version conflicts".
In practice the recipe was a multi-step round trip that had to be repeated after
every Hyprland update, depended on patching `hyprland.pc` on the host, and went
unused.

Two things have changed since:

- **The recorded blocker is gone.** The bootc-native fc45 base
  ([Build on bootc-native bazzite bases](build-on-bootc-native-bases.md))
  ships `gcc` and `gcc-c++` itself, and packages are installed with plain
  `dnf5` rather than layered with `rpm-ostree`.
- **hyprpm can use system headers.** `hyprpm update --system-headers` builds
  against headers found through `pkg-config` instead of cloning and configuring
  the Hyprland source tree. The `lionheartp/Hyprland` COPR publishes
  `hyprland-git-devel` from the same build as the `hyprland-git` binary the
  image already installs.

The real obstacle turned out to be Bazzite's library overrides. Bazzite replaces
some Fedora libraries with its own builds and *excludes* the Fedora ones, so a
`-devel` package that requires the exact matching library version can only come
from the repository the override came from — and those repositories are
disabled by default:

| Override | `-devel` needed | Repository | Without it |
|---|---|---|---|
| `mesa-*` 26.3.x | `mesa-libgbm-devel` | `terra-mesa` | depsolve fails (Fedora `mesa-*` is excluded) |
| `libheif` (epoch 1) | `libheif-devel` | `fedora-multimedia` | dnf silently **downgrades** `libheif` to Fedora's build |

## Decision

1. **Install the hyprpm build dependencies in the hyprland image**:
   `hyprland-git-devel`, `cmake`, `meson`, `ninja-build`, plus the tools the
   base already carries (`gcc-c++`, `git-core`, `cpio`, `make`,
   `pkgconf-pkg-config`), listed explicitly. `hyprland-git-devel` pulls the
   `-devel` packages Hyprland's own headers need. Libraries that popular
   plugins build against but Hyprland does not require are added by hand:
   `hyprlang-devel` (hyprchroma, hyprtasking, Hyprspace) and `glm-devel`
   (hyprgrass). Test-only dependencies (`doctest`) and unpackaged ones that
   plugins vendor as subprojects (`wf-touch`) stay out.
2. **Source override-matching `-devel` packages from Bazzite's own repos** by
   enabling `terra-mesa` and `fedora-multimedia` for that one transaction only
   (`--enablerepo`), so they cannot change the main package set. A repo that is
   absent from a given base is skipped rather than failing the build.
3. **Never downgrade to satisfy a `-devel`.** The transaction runs with
   `--no-allow-downgrade`; if Bazzite adds another override, the build fails
   instead of shipping a regressed library.
4. **Fail the build if hyprpm would not work**: canaries assert that
   `hyprland-git` and `hyprland-git-devel` are the same build, that
   `pkg-config` resolves `hyprland`, that every tool hyprpm checks for is on
   `PATH`, that the plugin libraries resolve (`hyprlang-devel` matching the
   installed `hyprlang`), and that the login stack survived.
5. **Remove the distrobox recipe** (`build/hyprland/justfiles/60-custom.just`).

## Consequences

- hyprpm works on a fresh install: `hyprpm update --system-headers`, then
  `hyprpm add` / `hyprpm enable`. Plain `hyprpm update` (hyprpm clones Hyprland
  and manages its own headers) also works, since its dependencies are a subset.
- The hyprland image, and the workstation variants built on it, grow by roughly
  120 packages / 250 MiB, and carry a compiler toolchain plus headers.
- The build now depends on `terra-mesa` and `fedora-multimedia` publishing
  `-devel` packages that match the base image's libraries, and on the COPR
  publishing `hyprland-git-devel` alongside every `hyprland-git` build. A lag
  in either fails the image build (by design) rather than shipping a broken
  hyprpm.
- Plugins still have to be rebuilt (`hyprpm update --system-headers`) after any
  image update that moves the Hyprland commit — which, tracking a git snapshot
  with daily builds, is often. hyprpm refuses to load plugins built for a
  different ABI, so a stale plugin is skipped rather than crashing the session.
- A plugin can fail to compile because its source has not caught up with the
  `hyprland-git` snapshot's API. That is a property of tracking git, not of the
  image, and no dependency change fixes it.
- `ujust setup-hyprland-build` is gone. Anyone with an existing `hyprland-build`
  distrobox can remove it with `distrobox rm hyprland-build`.
