# Distribution adapters

Everything that depends on the distribution lives here, one folder each. The rest of Skein loads the right one through
`lib/distro.sh` and uses the names below, so it never asks which system it is on.

| Folder | For |
|---|---|
| `fedora/` | Fedora. Nobara is built on it, but is refused |
| `nixos/` | NixOS. Nix supplies the package and replaces the installer |
| `arch/` | Arch Linux and CachyOS, with `yay` for the AUR |

## What a folder has

**`adapter.sh`**, used by the installer and by the running system:

| Name | What it is |
|---|---|
| `DISTRO_PACKAGE_MANAGER` | Its name, as shown to people |
| `DISTRO_CHROMIUM` | Chromium's command, and the name of its desktop file |
| `DISTRO_POLKIT_AGENT` | Path of the program that asks for a password |
| `DISTRO_VIM_PACKAGE` | The package with Vim |
| `DISTRO_WIFI` | `iwd` or `networkmanager` |
| `DISTRO_OLD_LOGIN_MANAGER` | The login manager `skein-greeter rollback` returns to, if any |
| `DISTRO_FIDO2_PACKAGES`, `DISTRO_FIDO2_REMOVE`, `DISTRO_FINGERPRINT_PACKAGES` | Packages for security keys and fingerprint readers |
| `DISTRO_PKG_AVAILABLE_INFO`, `DISTRO_PKG_INSTALLED_INFO` | Commands that describe the package `{1}` |
| `distro_require_mutable` | Fails before sudo or changes on a declarative system. Defaults to success in the loader |
| `distro_pkg_install` | Install packages without asking |
| `distro_pkg_install_ask`, `distro_pkg_remove_ask` | Install or remove packages, asking first |
| `distro_pkg_installed` | Whether a package is installed |
| `distro_pkg_available`, `distro_pkg_names` | Packages that can be installed, and those that are. The name is the first word of each line |
| `distro_pkg_versions`, `distro_pkg_count` | Installed packages with versions, and how many there are |
| `distro_updates` | Names of the packages with an update, one per line. Exit 0: known. Exit 2: this machine has nothing to check. Other: failed |
| `distro_advisories` | Security notices as JSON, `[]` without any |
| `distro_upgrade`, `distro_restart_needed` | Update the system, and whether it needs a restart. `distro_upgrade` exits 130 when the user said no |
| `distro_auth_enable`, `distro_auth_disable` | Use a `fingerprint` reader or a `fido2` key for passwords, or stop |

**`install/`** (Fedora and Arch only), sourced once each by the installer, in this order: `guard.sh` (is this system supported),
`repositories.sh`, `packages.sh`, `services.sh`, `login.sh` (keyring and boot splash), `clean-up.sh`.

The package lists are `*.packages` and `*.groups`.

## NixOS

Use the Nix package in `nixos/package.nix` with the Skein source and version.
The system configuration supplies the desktop services. Link the package's
`share/skein` into the user's `~/.local/share/skein` and run
`distro/nixos/init-migrations.sh` as that user during activation. It marks
the packaged migrations on first install and leaves existing history alone.
`nix/agents.nix` lists the coding agents a system can install, and `nix/ai-option.nix` declares the `skein.ai` options.
The shell needs `qt6.qtimageformats` on its `QT_PLUGIN_PATH`, because most
wallpapers are WebP.

Package information covers direct store references of the active system
profile. It excludes user profiles.
The installer, interactive package changes and authentication setup defer to
the NixOS configuration before asking for privileges.

The update check needs a flake with a `flake.lock` in `/etc/nixos`, or in the
folder `SKEIN_NIXOS_FLAKE` names. Updating needs `gum` and `git` installed. The
check needs `curl`: it asks GitHub's API for the newest revision of each direct
GitHub input of the flake and names those that moved. It downloads nothing else.
An input it cannot reach, such as a private repository, is skipped; the check
fails only when every lookup fails.
Without a lock file there is nothing to check, so the bar's button cannot count
system updates. The update itself still works.

`skein-update` skips Skein's migrations and building `skein-core`, which Nix
owns. The system is updated by `libexec/skein-update-nixos`: it makes a new
lock file outside the flake, builds, shows what changes and asks. Only after a
yes does it write `flake.lock` and switch, and it puts the old file back when
the switch fails. Without a `flake.lock` it says that the changes cannot be
shown first, asks, and runs `nixos-rebuild switch --upgrade`, which builds
`/etc/nixos/configuration.nix`. If `SKEIN_NIXOS_FLAKE` is set and its folder
has no `flake.lock`, it fails and changes nothing. It takes no arguments. Exit
0: applied, or nothing newer. Exit 130: the user said no. Other: failed. A
system that updates in its own way replaces this one file.
