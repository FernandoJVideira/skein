# Must be Fedora 44
[[ -f /etc/os-release ]] || abort "Fedora 44"
# shellcheck source=/dev/null
source /etc/os-release
[[ "${ID:-}" == "fedora" && "${VERSION_ID:-}" == "44" ]] || abort "Fedora 44"

# Must be x86_64 or aarch64
if [ "$(uname -m)" != "x86_64" ] && [ "$(uname -m)" != "aarch64" ]; then
  abort "x86_64 or aarch64 CPU"
fi

# Should be a core only install
groups=$(dnf group list --installed --hidden -q | awk 'NR>1 {print $1}')
if [[ "$groups" != "core" ]]; then
  abort "Core only Fedora install"
fi
