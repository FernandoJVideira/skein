# shellcheck shell=bash
# Skein is either a Git checkout, which updates itself, or was installed by a package such as Nix's. A package updates
# Skein itself, and writes the version it installs into the file "version".

skein_is_checkout() { # <Skein's folder>
  [[ -e $1/.git ]]
}

skein_version() { # <Skein's folder>
  if skein_is_checkout "$1"; then
    git -C "$1" describe --tags "$(git -C "$1" rev-list --tags --max-count=1)"
  else
    cat "$1/version"
  fi
}
