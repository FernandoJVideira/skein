#!/bin/bash

# Exit immediately if a command exits with a non-zero status
set -eEo pipefail

# Define paths
export SKEIN_PATH="$HOME/.local/share/skein"
export SKEIN_INSTALL="$SKEIN_PATH/install"
export PATH="$SKEIN_PATH/bin:$PATH"

# The adapter of this distribution (distro/)
# shellcheck source=lib/distro.sh
source "$SKEIN_PATH/lib/distro.sh"

# Login keyring: gnome (default), or kwallet where the distribution supports it (Nobara)
export SKEIN_KEYRING="${SKEIN_KEYRING:-gnome}"
if [[ $SKEIN_KEYRING != "gnome" ]] && [[ $SKEIN_KEYRING != "kwallet" || -z $DISTRO_KWALLET ]]; then
  echo "WARNING: SKEIN_KEYRING=$SKEIN_KEYRING is not supported here, using gnome." >&2
  export SKEIN_KEYRING=gnome
fi

install_log="$HOME/skein-install.log"
exec > >(tee -a "$install_log") 2>&1
echo "Logging install output to: $install_log"

# Install
source "$SKEIN_INSTALL/preflight/all.sh"
source "$SKEIN_INSTALL/packaging/all.sh"
source "$SKEIN_INSTALL/config/all.sh"
source "$SKEIN_INSTALL/login/all.sh"
source "$SKEIN_INSTALL/post-install/all.sh"
