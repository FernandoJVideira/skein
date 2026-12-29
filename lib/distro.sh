# shellcheck shell=bash
# Loads the adapter of the running distribution, distro/<name>/adapter.sh. distro/README.md lists what an
# adapter provides. Everything outside distro/ uses those names and never asks which system it is on.

# Declarative systems override this before any installer or update side effects.
distro_require_mutable() { return 0; }

distro_load() {
  local os_release="${SKEIN_OS_RELEASE:-/etc/os-release}" root ids name

  root="$(cd -- "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)" || return 1
  # shellcheck source=/dev/null
  DISTRO_ID="$(source "$os_release" 2>/dev/null && printf '%s' "${ID:-}")" || true
  # shellcheck source=/dev/null
  ids="$(source "$os_release" 2>/dev/null && printf '%s' "${ID:-} ${ID_LIKE:-}")" || true

  case " $ids " in
  *" nobara "*)
    # It calls itself Fedora-like, but brings its own desktop, repositories and updater
    echo "Skein does not support Nobara. Use Fedora, or Arch." >&2
    return 1
    ;;
  *" nixos "*) name=nixos ;;
  *" arch "*) name=arch ;;
  *" fedora "*) name=fedora ;;
  *)
    echo "Skein has no adapter for this system (${DISTRO_ID:-unknown})." >&2
    return 1
    ;;
  esac

  DISTRO_DIR="$root/distro/$name"
  # shellcheck source=distro/fedora/adapter.sh
  source "$DISTRO_DIR/adapter.sh"
}

# The names in one of the adapter's package lists, without comments and empty lines
distro_list() {
  grep -vE '^[[:space:]]*(#|$)' "$DISTRO_DIR/$1"
}

distro_load
