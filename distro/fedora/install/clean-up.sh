# Nobara keeps its desktop, NetworkManager and multimedia groups
[[ $DISTRO_ID == "nobara" ]] && return 0

# Remove unwanted groups
mapfile -t groups < <(distro_list removed.groups)
sudo dnf group remove -y "${groups[@]}"

# Remove unwanted packages
mapfile -t packages < <(distro_list removed.packages)
sudo dnf remove -y "${packages[@]}"

# Remove NetworkManager configuration
sudo rm -rf /etc/NetworkManager
