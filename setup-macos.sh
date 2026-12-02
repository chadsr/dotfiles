#!/usr/bin/env bash

package_manager=/opt/homebrew/bin/brew
declare -a diff_command=(nvim -d)
tmp_path=/tmp/setup-"$HOSTNAME"
current_hostname=$(hostname)

set -Eeuo pipefail
trap 'exit_setup' ERR
trap 'exit_setup 130' INT

source "$(dirname "${BASH_SOURCE[0]}")/setup-lib.sh" || {
  echo "failed to source setup-lib.sh"
  exit 1
}

trap 'cleanup_tmp_dir' EXIT

init_tmp_dir

prompt_exit "This script will remove/change existing system settings."

declare -a brew_pkgs=(
  bat
  direnv
  docker
  dua-cli
  fnm
  font-hack-nerd-font
  ghostty
  gnupg
  go
  helix
  mpv
  neovim
  node
  npm
  pinentry
  pinentry-mac
  python
  rsync
  rust
  starship
  stats
  stow
  theseal/ssh-askpass/ssh-askpass
  wget
  ykman
  yubikey-personalization
  zsh-autocomplete
  zsh-autosuggestions
  zsh-completions
  zsh-syntax-highlighting
)

"$package_manager" update || {
  echo "failed to update homebrew"
  exit 1
}

install_packages "${brew_pkgs[@]}"

update_submodules

echo "Setting up GPG/SSH"
gpg --list-keys >/dev/null

declare -a mk_dirs=(
  ~/.cargo/
  ~/.config/
  ~/.continue/
  ~/.gnupg-forward/
  ~/.local/bin/
  ~/.local/share/
  ~/.local/state/herdr/client/
  ~/.ssh/
  ~/Library/KeyBindings/
  ~/Library/LaunchAgents/
)

for mk_dir in "${mk_dirs[@]}"; do
  mkdir -p "$mk_dir"
done

# gpg requires strict perms when ~/.gnupg-forward is used as GNUPGHOME
chmod 700 ~/.gnupg-forward

declare -a conflict_paths=(
  ~/.bashrc
  ~/.continue/config.json
  ~/.gnupg/common.conf
  ~/.gnupg-forward/gpg.conf
  ~/.zshenv
  ~/.zlogout
  ~/.zshrc
)

echo "Checking for files/directories that will conflict with stow"
for conflict_path in "${conflict_paths[@]}"; do
  rm_if_not_stowed "$conflict_path" || {
    echo "failed to remove stow conflicts"
  }
done

echo "Setting up stow"
stow -t ~/ stow || {
  echo "failed to setup stow"
  exit 1
}

declare -a stow_dirs_setup=(
  bash
  git
  gpg
  macos
  ssh
  zsh
)

echo "Stowing setup configs"
for stow_dir in "${stow_dirs_setup[@]}"; do
  stow_config "$stow_dir"
done

declare -a launch_agents=(
  "$HOME"/Library/LaunchAgents/gnupg.gpg-agent.plist
  "$HOME"/Library/LaunchAgents/gnupg.gpg-agent-symlink.plist
)

for launch_agent_dir in "${launch_agents[@]}"; do
  label=$(plutil -extract Label raw "$launch_agent_dir")
  launchctl bootout "gui/$UID/$label" >/dev/null 2>&1 || true
  launchctl bootstrap "gui/$UID" "$launch_agent_dir" 2>/dev/null ||
    echo "Skipped $label: no GUI session (loads at next login)"
done

# Ensure the ssh-users group exists and contains the current user
ensure_group_member() {
  sudo dseditgroup -o read ssh-users >/dev/null 2>&1 || sudo dseditgroup -o create ssh-users
  sudo dseditgroup -o edit -a "$USER" -t user ssh-users
}

# Install the sshd hardening drop-in and validate the effective config
install_sshd_config() {
  sudo mkdir -p /etc/ssh/sshd_config.d
  if ! sudo grep -q '^Include /etc/ssh/sshd_config.d' /etc/ssh/sshd_config; then
    # sshd is first-obtained-wins, so the Include must precede stock directives
    # the new file is written under $tmp_path first: reading and truncating the same file at once loses it
    sshd_config_new="$tmp_path/sshd_config"
    {
      echo 'Include /etc/ssh/sshd_config.d/*'
      sudo cat /etc/ssh/sshd_config
    } >"$sshd_config_new"
    sudo cp "$sshd_config_new" /etc/ssh/sshd_config
  fi
  rsync_system_config macos/
  sudo /usr/sbin/sshd -t
}

# The group must exist before sshd reads AllowGroups, or the next login locks out
ensure_group_member
install_sshd_config

gpg-connect-agent reloadagent /bye || {
  echo "failed to reload gpg-agent"
  exit 1
}

import_gpg_pubkey

echo "Decrypting data"
load_secret_files
decrypt_secret_files m

fix_catppuccin_bat_theme

submodule_link catppuccin-bat/themes/Catppuccin-Mocha.tmTheme bat/.config/bat/themes/Catppuccin-Mocha.tmTheme
submodule_link catppuccin-helix/themes/default/catppuccin_mocha.toml helix/.config/helix/themes/catppuccin_mocha.toml

declare -a stow_dirs_general=(
  android
  bat
  continue
  freetube
  ghostty
  helix
  herdr
  mise
  nvim
  opencode
  openspec
  rust
  skillshare
  starship
)

echo "Stowing general configs"
for stow_dir in "${stow_dirs_general[@]}"; do
  stow_config "$stow_dir"
done

# Finder settings: "<domain> <key> <type> <value>"
declare -a defaults_writes=(
  "com.apple.finder AppleShowAllFiles -boolean true"
  "com.apple.desktopservices DSDontWriteNetworkStores -bool true"
  "com.apple.desktopservices DSDontWriteUSBStores -bool true"
)
for defaults_write in "${defaults_writes[@]}"; do
  read -ra defaults_args <<<"$defaults_write"
  defaults write "${defaults_args[@]}" || {
    echo "failed to set: ${defaults_write}"
    exit 1
  }
done

pull_ollama_models
