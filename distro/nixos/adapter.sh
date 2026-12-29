# shellcheck shell=bash
# NixOS owns the system generation, including packages, services and PAM.
DISTRO_PACKAGE_MANAGER=Nix
DISTRO_CHROMIUM=chromium
DISTRO_POLKIT_AGENT=hyprpolkitagent
DISTRO_VIM_PACKAGE=vim
DISTRO_WIFI=networkmanager
DISTRO_OLD_LOGIN_MANAGER=""
DISTRO_FIDO2_PACKAGES=()
DISTRO_FIDO2_REMOVE=()
DISTRO_FINGERPRINT_PACKAGES=()
DISTRO_PKG_AVAILABLE_INFO=''
DISTRO_PKG_INSTALLED_INFO=''

distro_require_mutable() {
  echo "On NixOS, change the system configuration and rebuild it with Nix." >&2
  return 1
}

distro_pkg_install() { distro_require_mutable; }
distro_pkg_install_ask() { distro_require_mutable; }
distro_pkg_remove_ask() { distro_require_mutable; }
distro_pkg_available() { distro_require_mutable; }
distro_auth_enable() { distro_require_mutable; }
distro_auth_disable() { distro_require_mutable; }
distro_upgrade() { distro_require_mutable; }

# Direct references of the active system profile, without the full dependency
# closure. Group man pages and other outputs with their parent package.
distro_pkg_versions() (
  set -o pipefail
  nix-store -q --references /run/current-system/sw |
    sed -E 's|^.*/[[:alnum:]]{32}-||; s/-([0-9][^-]*.*)$/ \1/; s/-(man|doc|info|dev|lib|bin)$//' |
    sort -u
)
distro_pkg_names() (
  set -o pipefail
  distro_pkg_versions | cut -d' ' -f1 | sort -u
)
distro_pkg_count() (
  set -o pipefail
  distro_pkg_names | wc -l
)
distro_pkg_installed() { distro_pkg_names | grep -Fx -- "$1" >/dev/null; }

# No update information without evaluating the owner's flake against new inputs.
distro_updates() { return 1; }
distro_advisories() { echo '[]'; }
distro_restart_needed() {
  [[ ! /run/booted-system/kernel -ef /run/current-system/kernel ||
     ! /run/booted-system/initrd -ef /run/current-system/initrd ]]
}
