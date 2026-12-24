# shellcheck shell=bash
# Arch Linux: the official repositories through pacman, and the AUR through yay.

DISTRO_PACKAGE_MANAGER="Pacman"
DISTRO_CHROMIUM="chromium"
DISTRO_POLKIT_AGENT="/usr/lib/xfce-polkit/xfce-polkit"
DISTRO_VIM_PACKAGE="vim"
DISTRO_FIDO2_PACKAGES=(libfido2 pam-u2f)
DISTRO_FIDO2_REMOVE=(pam-u2f) # other packages need libfido2
DISTRO_FINGERPRINT_PACKAGES=(fprintd usbutils)
DISTRO_OLD_LOGIN_MANAGER="sddm" # installed by earlier versions of Skein
DISTRO_WIFI="networkmanager"
DISTRO_HAS_DESKTOP=""
DISTRO_KWALLET=""

# --- Packages ---

distro_pkg_install() { sudo pacman -S --needed --noconfirm "$@"; }
distro_pkg_install_ask() { yay -S "$@"; }
distro_pkg_remove_ask() { sudo pacman -Rns "$@"; }
distro_pkg_installed() { pacman -Qq "$1" &>/dev/null; }
distro_pkg_available() { yay -Sl 2>/dev/null | awk '{ print $2, $1 }'; }
distro_pkg_names() { pacman -Qq 2>/dev/null; }
distro_pkg_versions() { pacman -Q 2>/dev/null; }
distro_pkg_count() { pacman -Qq 2>/dev/null | wc -l; }

# The commands that describe a package, for fzf, which puts the name in place of {1}
DISTRO_PKG_AVAILABLE_INFO='yay -Si {1} 2>/dev/null'
DISTRO_PKG_INSTALLED_INFO='pacman -Qi {1} 2>/dev/null'

# --- Updates ---

distro_updates() {
  local output rc=0
  # checkupdates syncs a private copy of the database, so no root is needed. Exit 2 = nothing to upgrade.
  output="$(checkupdates 2>/dev/null)" || rc=$?
  ((rc == 0 || rc == 2)) || return 1
  if command -v yay >/dev/null; then
    output+=$'\n'"$(yay -Qua 2>/dev/null || true)"
  fi
  awk 'NF >= 4 && $2 ~ /^[0-9a-zA-Z]/ { print $1 }' <<<"$output" | sort -u
}

distro_advisories() { echo '[]'; } # Arch has no advisory feed here

distro_upgrade() {
  if command -v yay >/dev/null; then
    yay -Syu --noconfirm
  else
    sudo pacman -Syu --noconfirm
  fi
}

# An upgraded kernel takes the modules of the running one with it
distro_restart_needed() { [[ ! -d /usr/lib/modules/$(uname -r) ]]; }

# --- Fingerprint reader and security key (fingerprint, fido2) ---

distro_auth_module() {
  case "$1" in
  fingerprint) echo pam_fprintd.so ;;
  fido2) echo pam_u2f.so ;;
  *) return 1 ;;
  esac
}

distro_auth_enable() {
  local module options=""
  module="$(distro_auth_module "$1")" || return 1
  grep -qF "$module" /etc/pam.d/sudo && return 0
  [[ $1 == "fido2" ]] && options=" cue"
  sudo sed -i "0,/^auth/s//auth       sufficient   $module$options\nauth/" /etc/pam.d/sudo
}

distro_auth_disable() {
  local module
  module="$(distro_auth_module "$1")" || return 1
  sudo sed -i "/$module/d" /etc/pam.d/sudo
}
