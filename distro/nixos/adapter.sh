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
distro_upgrade() { "$SKEIN_LIBEXEC_DIR/skein-update-nixos"; }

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

# The inputs of the machine's flake that moved. Exit 2: there is no flake to compare.
# shortcut: only GitHub inputs are compared, extend when a flake uses another host
distro_updates() {
  local lock="${SKEIN_NIXOS_FLAKE:-/etc/nixos}/flake.lock" inputs name owner repo ref rev remote latest tried=0 failed=0
  [[ -f $lock && -r $lock ]] || return 2
  jq -e '.nodes[.root] | type == "object"' "$lock" >/dev/null || return 1
  inputs="$(jq -r '. as $lock | .nodes[.root].inputs // {} | to_entries[]
    | select(.value | type == "string") | .key as $name | $lock.nodes[.value]
    | select(.original.type == "github" and .original.host == null and .original.rev == null)
    | [$name, .original.owner, .original.repo,
       (if .original.ref then "refs/heads/" + .original.ref else "HEAD" end), .locked.rev] | @tsv' "$lock")" || return 1
  while IFS=$'\t' read -r name owner repo ref rev; do
    [[ -n $name ]] || continue
    tried=$((tried + 1))
    if ! remote="$(GIT_TERMINAL_PROMPT=0 GIT_ASKPASS="" SSH_ASKPASS="" git ls-remote "https://github.com/$owner/$repo" "$ref")"; then
      failed=$((failed + 1))
      continue
    fi
    latest="$(awk -v ref="$ref" '$2 == ref { print $1 }' <<<"$remote")"
    [[ -z $latest || $latest == "$rev" ]] || printf '%s\n' "$name"
  done <<<"$inputs"
  ((tried == 0 || failed < tried)) || return 1
}
distro_advisories() { echo '[]'; }
distro_restart_needed() {
  [[ ! /run/booted-system/kernel -ef /run/current-system/kernel ||
     ! /run/booted-system/initrd -ef /run/current-system/initrd ]]
}
