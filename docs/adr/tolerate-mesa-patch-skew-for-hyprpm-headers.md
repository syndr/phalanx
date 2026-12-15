# Tolerate mesa patch-level skew for the hyprpm headers

## Status

Proposed — 2026-12-15. Amends the "a lag fails the image build" consequence of
[Ship hyprpm build dependencies in the hyprland image](ship-hyprpm-build-deps-in-hyprland-image.md)
for `mesa-libgbm-devel` only.

## Context

`hyprland-git-devel` requires `pkgconfig(gbm)`, which `mesa-libgbm-devel`
provides. That package requires the exact EVR of `mesa-libgbm`, and the two
sides of that requirement move independently:

- Bazzite **version-locks** mesa to the build in its base image
  (`/etc/dnf/versionlock.toml`), and excludes Fedora's `mesa-*`.
- `terra-mesa`, the only repository carrying a matching `-devel`, keeps **only
  its latest build**.

So from the moment `terra-mesa` publishes a new mesa until the next
`bazzite:stable` is cut, no installable `mesa-libgbm-devel` matches the base.
On 2026-12-15 the base shipped `1:26.3.1-2.fc45` (stable of 2026-12-07) while
`terra-mesa` had only `1:26.3.2-1.fc45`; the hyprpm build-dependency
transaction could not resolve and every hyprland and workstation image —
including the nofun and nvidia variants — stopped building.

The hyprpm ADR accepted this as "fails the image build (by design)". In practice
the window opens on every mesa release, lasts up to a bazzite stable cycle, and
holds back all updates to those images for the sake of one header package.

## Decision

1. **Detect the skew before the transaction**: compare the installed
   `mesa-libgbm` EVR against the `mesa-libgbm-devel` builds the enabled
   repositories offer. If one matches, nothing changes.
2. **On a patch-level skew, install `terra-mesa`'s newer `mesa-libgbm-devel`
   without its exact-version dependency** (`dnf5 download`, signature checked
   against the base's terra-mesa key, `rpm -Uvh --nodeps`). The regular
   transaction then resolves `pkgconfig(gbm)` from the installed package. The
   mesa libraries themselves are left exactly as bazzite ships them.
3. **Fail the build on anything larger**: the fallback applies only when the
   `major.minor` of the two versions is equal (e.g. `26.3.1` / `26.3.2`). A
   minor or major jump, or `terra-mesa` offering no package, still fails.
4. **Make the skew visible**: the build emits a `::warning::` annotation naming
   both versions, and a `pkg-config --exists gbm` canary joins the others.

## Consequences

- Hyprland and workstation images keep building through a mesa point release,
  and hyprpm keeps working on them.
- During a skew the image carries gbm headers one patch level ahead of
  `libgbm.so`. `gbm.h` is a small, stable API and plugins link the library that
  is actually installed, so this is harmless in practice — but it is no longer
  guaranteed by package metadata.
- During a skew the image's rpmdb holds one package with an unmet dependency
  (`mesa-libgbm-devel` → `mesa-libgbm = <newer>`). `dnf check` reports it; later
  transactions in the build are unaffected. It disappears on the first build
  after bazzite catches up, when the strict path is taken again.
- The other lag conditions from the hyprpm ADR are unchanged and still fail the
  build: `hyprland-git-devel` missing for the current `hyprland-git`, a
  `libheif` downgrade, or a new bazzite override without a matching `-devel`.
