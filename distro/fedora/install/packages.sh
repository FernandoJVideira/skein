# Install base groups
mapfile -t groups < <(distro_list base.groups)
sudo dnf group install -y "${groups[@]}"

# Install base packages
mapfile -t packages < <(distro_list base.packages)
sudo dnf install -y "${packages[@]}"

# Install copr packages
mapfile -t packages < <(distro_list copr.packages)
sudo dnf install -y "${packages[@]}"
