# shellcheck shell=bash

# The folders that hold applications, icons and sounds, in the order to search them: the user's own, the usual ones,
# then those the system announces. NixOS has nothing in /usr, so there only the last ones exist.
skein_data_dirs() {
  local dir announced=()
  IFS=: read -ra announced <<<"${XDG_DATA_DIRS:-}"
  for dir in "$HOME/.local/share" "$HOME/.local/share/flatpak/exports/share" "$HOME/.nix-profile/share" \
    /usr/local/share /usr/share /var/lib/flatpak/exports/share "${announced[@]}"; do
    [[ -z $dir ]] || printf '%s\n' "${dir%/}"
  done
}

# Prints the first <name> that exists in those folders, such as icons/Papirus. Fails when there is none.
skein_data_find() {
  local dir
  while IFS= read -r dir; do
    [[ -e $dir/$1 ]] && { printf '%s\n' "$dir/$1"; return; }
  done < <(skein_data_dirs)
  return 1
}
