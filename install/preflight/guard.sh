abort() {
  echo -e "\e[31mSkein install requires: $1\e[0m"
  echo

  read -rp "Proceed anyway on your own accord and without assistance? [y/N] " response
  case "$response" in
  [yY][eE][sS] | [yY]) ;;
  *) exit 1 ;;
  esac
}

# Must not be running as root
if [ "$EUID" -eq 0 ]; then
  abort "Running as user (not root)"
fi

source "$DISTRO_DIR/install/guard.sh"

# Cleared all guards
echo "Guards: OK"
