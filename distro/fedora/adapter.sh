# shellcheck shell=bash
# Fedora, and Nobara, which is built on it but ships its own desktop, drivers, repositories and updater.

DISTRO_PACKAGE_MANAGER="DNF"
DISTRO_CHROMIUM="chromium-browser"
DISTRO_POLKIT_AGENT="/usr/libexec/xfce-polkit"
DISTRO_VIM_PACKAGE="vim-enhanced"
DISTRO_FIDO2_PACKAGES=(fido2-tools pamu2fcfg)
DISTRO_FIDO2_REMOVE=("${DISTRO_FIDO2_PACKAGES[@]}")
DISTRO_FINGERPRINT_PACKAGES=(fprintd fprintd-pam lsusb)
DISTRO_OLD_LOGIN_MANAGER=""

if [[ $DISTRO_ID == "nobara" ]]; then
  DISTRO_WIFI="networkmanager"
  DISTRO_HAS_DESKTOP=true
  DISTRO_KWALLET=true
else
  DISTRO_WIFI="iwd"
  DISTRO_HAS_DESKTOP=""
  DISTRO_KWALLET=""
fi

# --- Packages ---

distro_pkg_install() { sudo dnf install -y "$@"; }
distro_pkg_install_ask() { sudo dnf install "$@"; }
distro_pkg_remove_ask() { sudo dnf remove "$@"; }
distro_pkg_installed() { rpm -q "$1" &>/dev/null; }
distro_pkg_available() { dnf repoquery --available --qf "%{name}\n" 2>/dev/null; }
distro_pkg_names() { dnf repoquery --installed --qf "%{name}\n" 2>/dev/null; }
distro_pkg_versions() { rpm -qa --qf '%{NAME} %{VERSION}-%{RELEASE}\n' 2>/dev/null | sort; }

# The commands that describe a package, for fzf, which puts the name in place of {1}
DISTRO_PKG_AVAILABLE_INFO='dnf info {1} 2>/dev/null'
DISTRO_PKG_INSTALLED_INFO="$DISTRO_PKG_AVAILABLE_INFO"

# Counting takes over a second, so the result is cached until the package database changes
distro_pkg_count() {
  local db=/usr/lib/sysimage/rpm/rpmdb.sqlite
  local cache="${XDG_CACHE_HOME:-$HOME/.cache}/skein/package-count"
  local stamp cached_stamp count
  stamp="$(stat -c %Y "$db" 2>/dev/null)"

  if [[ -n $stamp && -f $cache ]]; then
    read -r cached_stamp count <"$cache"
    if [[ $cached_stamp == "$stamp" && -n $count ]]; then
      echo "$count"
      return 0
    fi
  fi

  count="$(rpm -qa 2>/dev/null | wc -l)"
  mkdir -p "$(dirname "$cache")"
  echo "$stamp $count" >"$cache"
  echo "$count"
}

# --- Updates ---

distro_updates() {
  local output rc=0
  dnf5 -q --refresh makecache >/dev/null 2>&1 || return 1

  # check-upgrade honours repo priority; repoquery --upgrades does not and
  # reports packages that `dnf upgrade` will never install. Exit 100 = updates.
  output="$(dnf5 -q check-upgrade 2>/dev/null)" || rc=$?
  ((rc == 0 || rc == 100)) || return 1
  awk 'NF >= 3 && $1 ~ /\.[^.]+$/ { sub(/\.[^.]+$/, "", $1); print $1 }' <<<"$output" | sort -u
}

distro_advisories() { dnf5 -q advisory info --updates --json 2>/dev/null; }

distro_upgrade() {
  # Nobara's own updater applies required package fixups
  if command -v nobara-sync >/dev/null; then
    nobara-sync cli
  else
    sudo dnf5 --refresh makecache && sudo dnf5 upgrade -y
  fi
}

distro_restart_needed() { ! dnf5 needs-restarting >/dev/null 2>&1; }

# --- Fingerprint reader and security key (fingerprint, fido2) ---

distro_auth_feature() {
  case "$1" in
  fingerprint) echo with-fingerprint ;;
  fido2) echo with-pam-u2f ;;
  *) return 1 ;;
  esac
}

distro_auth_enable() {
  local feature
  feature="$(distro_auth_feature "$1")" || return 1
  [[ "$(authselect current)" == *"$feature"* ]] && return 0
  sudo authselect enable-feature "$feature" && sudo authselect apply-changes
}

distro_auth_disable() {
  local feature
  feature="$(distro_auth_feature "$1")" || return 1
  [[ "$(authselect current)" == *"$feature"* ]] || return 0
  sudo authselect disable-feature "$feature" && sudo authselect apply-changes
}
