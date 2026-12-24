# Distribution adapters

Everything that depends on the distribution lives here, one folder each. The rest of Skein loads the right one through
`lib/distro.sh` and uses the names below, so it never asks which system it is on.

| Folder | For |
|---|---|
| `fedora/` | Fedora, and Nobara, which is built on it |
| `arch/` | Arch Linux, with `yay` for the AUR |

## What a folder has

**`adapter.sh`**, used by the installer and by the running system:

| Name | What it is |
|---|---|
| `DISTRO_PACKAGE_MANAGER` | Its name, as shown to people |
| `DISTRO_CHROMIUM` | Chromium's command, and the name of its desktop file |
| `DISTRO_POLKIT_AGENT` | Path of the program that asks for a password |
| `DISTRO_VIM_PACKAGE` | The package with Vim |
| `DISTRO_WIFI` | `iwd` or `networkmanager` |
| `DISTRO_HAS_DESKTOP` | Set when Skein joins a desktop whose default apps stay |
| `DISTRO_KWALLET` | Set when `SKEIN_KEYRING=kwallet` is supported |
| `DISTRO_OLD_LOGIN_MANAGER` | The login manager `skein-greeter rollback` returns to, if any |
| `DISTRO_FIDO2_PACKAGES`, `DISTRO_FIDO2_REMOVE`, `DISTRO_FINGERPRINT_PACKAGES` | Packages for security keys and fingerprint readers |
| `DISTRO_PKG_AVAILABLE_INFO`, `DISTRO_PKG_INSTALLED_INFO` | Commands that describe the package `{1}` |
| `distro_pkg_install` | Install packages without asking |
| `distro_pkg_install_ask`, `distro_pkg_remove_ask` | Install or remove packages, asking first |
| `distro_pkg_installed` | Whether a package is installed |
| `distro_pkg_available`, `distro_pkg_names` | Packages that can be installed, and those that are. The name is the first word of each line |
| `distro_pkg_versions`, `distro_pkg_count` | Installed packages with versions, and how many there are |
| `distro_updates` | Names of the packages with an update. Fails when it cannot tell |
| `distro_advisories` | Security notices as JSON, `[]` without any |
| `distro_upgrade`, `distro_restart_needed` | Update the system, and whether it needs a restart |
| `distro_auth_enable`, `distro_auth_disable` | Use a `fingerprint` reader or a `fido2` key for passwords, or stop |

**`install/`**, sourced once each by the installer, in this order: `guard.sh` (is this system supported),
`repositories.sh`, `packages.sh`, `services.sh`, `login.sh` (keyring and boot splash), `clean-up.sh`.

The package lists are `*.packages` and `*.groups`. `remove-kde` is optional.
