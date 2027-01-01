# New installations use Zsh
zsh_path="$(grep -m1 '^/[^#]*/zsh$' "${SKEIN_SHELLS:-/etc/shells}" || true)"
[[ -z $zsh_path ]] || sudo usermod -s "$zsh_path" "$(id -un)"
unset zsh_path
