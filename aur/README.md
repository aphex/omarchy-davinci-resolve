# Building the AUR package by hand

The AUR `davinci-resolve-studio` package needs Blackmagic's zip dropped into
its build directory by hand, since the download sits behind a registration
form. Sometimes the PKGBUILD also trails Blackmagic's releases: when 21.1
shipped the AUR was still pinned to 21.0.4, so `pkgver` and the checksum had to
be bumped by hand. For 21.2 the AUR was already current (`962222b`,
`Updated package davinci-resolve-studio 21.2-1`) and only the library-glob fix
below was needed. For 21.2.1 the AUR was behind again (still `962222b`, 21.2-1):
bump `pkgver` and the first checksum, and the same patch applies unchanged.
For 21.2.2 the AUR was current (`849ccce`) and the patch applied unchanged.

yay wipes and re-clones its cache directory on every update, so local edits do
not survive. That is why the patch lives here.

[`pkgbuild-21.2.patch`](pkgbuild-21.2.patch) is the diff against AUR commit
`962222b`.

## Recipe

Work in yay's checkout, `~/.cache/yay/davinci-resolve-studio`, or a fresh
`git clone https://aur.archlinux.org/davinci-resolve-studio.git`.

1. Update the checkout and apply the patch:

   ```sh
   git pull --ff-only
   git apply /path/to/this/repo/aur/pkgbuild-21.2.patch
   ```

2. Download the Linux zip from Blackmagic and put it in the build dir as
   `DaVinci_Resolve_Studio_<version>_Linux.zip`. A hard link avoids a second
   11 GB copy:

   ```sh
   ln ~/Downloads/DaVinci_Resolve_Studio_21.2_Linux.zip .
   ```

   If the AUR is behind, bump `pkgver` and replace the **first** `sha256sums`
   entry with `sha256sum` of the zip. The second entry is for
   `davinci-control-panels-setup.sh` and does not change between releases.

   Verified hashes:

   | Version | sha256 |
   | --- | --- |
   | 21.2.2 | `8cb1aea1c3d564f004a006c44c8f3fdc4f21b0cb14e8a598900a3f20e17db3cf` |
   | 21.2.1 | `e2c35f53e9987f9d5271da7c1d10ab4a4ff3693ad3f2b44476dee7474465b795` |
   | 21.2   | `6f90643d81c9db57f248d910ce1ec55247779f3e07123e719bafd84dec6c4a2d` |
   | 21.1.1 | `d4f87af1a28a283bba7d824684402b7447f922e5b8f68d56d131732ea12790a5` |
   | 21.1   | `06e9ac88060a95d81908f3ca334b0464e6d9a82761b4cb9654ad54aee802ff97` |

3. Confirm the sources validate *before* starting a 20-minute build:

   ```sh
   makepkg -f --verifysource
   ```

4. Build, then install with Resolve closed. The pacman hook re-applies
   `omarchy-resolve-fix` as part of the install:

   ```sh
   makepkg -f
   sudo pacman -U davinci-resolve-studio-21.2-1-x86_64.pkg.tar.zst
   omarchy-resolve-fix --check
   ```

   `makepkg` stops at once with `Missing dependencies: -> patchelf` if
   `patchelf` has been removed since the last build (an orphan cleanup will do
   it). Run `sudo pacman -S --needed patchelf` to put it back.

## Building once for several machines

The package isn't tied to the machine that built it, so build it on the fastest
one, copy the `.pkg.tar.zst` over and check its `sha256sum` matches. The other
machine then needs neither the zip, `patchelf`, nor the ~39 GB of build space.
Keep Omarchy at the same version on both.

## Two traps

**The checksum array.** Writing `sha256sums=('SKIP','<hash>'` produces a single
element, `SKIP,<hash>`, because bash does not split on the comma. That is
neither `SKIP` nor a valid hash, so the build only proceeds under
`--skipinteg` and the zip is never verified at all. Check what you actually
wrote:

```sh
( source ./PKGBUILD; printf '%s\n' "${sha256sums[@]}" )
```

**The bundled-library globs.** Upstream's `prepare()` removes Resolve's bundled
glib and libc++ by exact filename, including the soversion (`.6800.4` in
21.0.4, `.8200.4` in 21.2):

```sh
rm squashfs-root/libs/libglib-2.0.so.0{,.8200.4}
```

That breaks the moment Blackmagic bumps the bundled glib, which is what the
patch fixes: `rm -f ...so*` works whatever the version, and `ln -sf` makes the
relinking idempotent on a re-run.

## Cleanup

`makepkg` leaves `src/` (the unpacked `.run`) and `pkg/` (the staging tree)
behind, about 39 GB together. Both are regenerable from the zip:

```sh
rm -rf src pkg
```

Keep the zip (re-downloading means filling in the registration form again) and
the built `.pkg.tar.zst`. The previous release's package is your rollback:
`sudo pacman -U davinci-resolve-studio-<old>-x86_64.pkg.tar.zst`.
