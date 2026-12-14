#!/usr/bin/env bash

laptop_hostname="thinky"
desktop_hostname="shifty"
declare -a server_hostnames=(herdr)

current_hostname=${HOSTNAME%%.*}

tmp_path=/tmp/setup-"$current_hostname"

package_manager=/usr/bin/yay
pkglist_system_path=/etc/pkglist.txt
declare -a diff_command=(nvim -d)

# bare minimum packages needed by this script in order to bootstrap
declare -a script_pkgs=(
  ccid
  gnupg
  neovim
  pass
  pcsclite
  stow
  systemd-ukify
)

set -euo pipefail
trap 'exit_setup' ERR
trap 'exit_setup 130' INT

source "$(dirname "${BASH_SOURCE[0]}")/setup-lib.sh" || {
  echo "failed to source setup-lib.sh"
  exit 1
}

trap 'cleanup_tmp_dir' EXIT

script_name=$(basename "$0")

help() {
  local hostnames="${laptop_hostname}|${desktop_hostname}"
  local server_hostname
  for server_hostname in "${server_hostnames[@]}"; do
    hostnames+="|${server_hostname}"
  done
  printf "Sets up system packages and configurations.\n\nUsage: %s <%s>\n" "$script_name" "$hostnames"
}

# The usage, before anything is checked or changed.
case "${1:-}" in
-h | --help)
  help
  exit 0
  ;;
esac

command -v "$package_manager" >/dev/null 2>&1 || {
  echo "prerequisite missing: ${package_manager} — install it first"
  exit 1
}

is_server_hostname() {
  local server_hostname
  for server_hostname in "${server_hostnames[@]}"; do
    [[ "${1}" == "$server_hostname" ]] && return 0
  done
  return 1
}

if [[ "$current_hostname" != "$laptop_hostname" ]] && [[ "$current_hostname" != "$desktop_hostname" ]] &&
  ! is_server_hostname "$current_hostname"; then
  if [[ "${1:-}" != "$laptop_hostname" ]] && [[ "${1:-}" != "$desktop_hostname" ]] &&
    ! is_server_hostname "${1:-}"; then
    echo "Unrecognised hostname! Please provide a valid one."
    help
    exit 1
  else
    echo "Unrecognised hostname. Falling back to provided parameter: \"${1}\"."
    current_hostname="$1"
  fi
else
  echo "Using current hostname \"${current_hostname}\" for configuration."
fi

if is_server_hostname "$current_hostname"; then
  is_graphical=false
else
  is_graphical=true
fi

prompt_exit "This script will remove/change existing system settings."

# Remove superseded config files from previous deployments
remove_legacy_files() {
  sudo rm -f /etc/ssh/sshd_config.d/99-hardening.conf
}

systemd_enable_start() {
  local unit_path="${1}"
  local unit_name
  unit_name=$(basename "${1}")

  if ! (systemctl -q is-enabled -- "$unit_name"); then
    echo "Enabling Systemd Unit ${unit_name}"
    sudo systemctl enable -- "$unit_path" || {
      echo "failed to enable systemd unit ${unit_name}"
      return 1
    }
  fi
  if ! (systemctl -q is-active "$unit_name"); then
    echo "Starting Systemd Unit ${unit_name}"
    sudo systemctl start -- "$unit_name" || {
      echo "failed to start systemd unit ${unit_name}"
      return 1
    }
  fi
}

systemd_user_enable_start() {
  local unit_path="${1}"
  local unit_name
  unit_name=$(basename "${1}")

  if ! (systemctl --user -q is-enabled -- "$unit_name"); then
    echo "Enabling Systemd User Unit ${unit_name}"
    systemctl --user enable -- "$unit_path" || {
      echo "failed to enable systemd user unit ${unit_name}"
      return 1
    }
  fi
  if ! (systemctl --user -q is-active -- "$unit_name"); then
    echo "Starting Systemd User Unit ${unit_name}"
    systemctl --user start -- "$unit_name" || {
      echo "failed to start systemd user unit ${unit_name}"
      return 1
    }
  fi
}

gpg_ssh_agent() {
  systemctl --user restart gpg-agent
  unset SSH_AGENT_PID
  if [ "${gnupg_SSH_AUTH_SOCK_by:-0}" -ne $$ ]; then
    SSH_AUTH_SOCK="$(gpgconf --list-dirs agent-ssh-socket)"
    export SSH_AUTH_SOCK
  fi
  GPG_TTY="${TTY:-"$(tty)"}"
  export GPG_TTY
  gpg-connect-agent updatestartuptty /bye >/dev/null
}

add_group_user() {
  sudo groupadd "${1}" || {
    :
  }

  sudo usermod -a -G "${1}" "$(whoami)" || {
    echo "Failed to add $(whoami) to group ${1}"
    exit 1
  }
}

init_tmp_dir

if command -v yay &>/dev/null; then
  yay -Y --gendb || {
    echo "failed to generate yay development package DB"
    exit 1
  }
fi

echo "Updating package databases & packages"
"$package_manager" -Syu || {
  echo "failed to update package databases"
}

# Install the bare minimum packages for this script to work
install_packages "${script_pkgs[@]}" || {
  echo "failed to install required packages"
  exit 1
}

echo "Setting up GPG/SSH"
gpg --list-keys >/dev/null
systemd_enable_start /usr/lib/systemd/system/pcscd.socket

mkdir -p "$HOME"/.config "$HOME"/.local/bin "$HOME"/.local/lib
echo "Removing broken symlinks in ${HOME}/.config and ${HOME}/.local/{bin,lib}"
find ~/.config/ -xtype l ! -name "SingletonCookie" ! -name "SingletonLock" ! -name "SingletonSocket" \
  ! -name "lock" -print -delete || {
    echo "Failed to remove broken symlinks"
    exit 1
  }
find "$HOME"/.local/bin "$HOME"/.local/lib -xtype l -print -delete || {
  echo "Failed to remove broken symlinks in ~/.local"
  exit 1
}

echo "Setting up stow"
stow -t ~/ stow || {
  echo "failed to setup stow"
  exit 1
}

echo "Setting up user directory configs"

# Parent dirs that should not be symlinks from stow-ing
declare -a mk_dirs=(
  ~/.agents/skills/
  ~/.cargo/
  ~/.config/bat/themes/
  ~/.config/clipse/
  ~/.config/environment.d/
  ~/.config/figma-linux/
  ~/.config/Google/
  ~/.config/goose/
  ~/.config/gpu-screen-recorder
  ~/.config/herdr-automate/automations/
  ~/.config/herdr-core
  ~/.config/khal/
  ~/.config/Kvantum/
  ~/.config/Logseq/
  ~/.config/Nextcloud/
  ~/.config/nvim/
  ~/.config/openshell/
  ~/.config/pulse/
  ~/.config/pulseaudio-ctl/
  ~/.config/systemd/user/
  ~/.config/Thunar/
  ~/.config/tidal-hifi/
  ~/.config/VSCodium/User/globalStorage/
  ~/.config/xfce4/xfconf/xfce-perchannel-xml/
  ~/.continue/
  ~/.gnupg-forward/
  ~/.icons/
  ~/.local/bin/
  ~/.local/lib/
  ~/.local/share/applications/
  ~/.local/share/fonts/OTF/
  ~/.local/share/fonts/TTF/
  ~/.local/state/herdr/client
  ~/.logseq/config/
  ~/.nvm/alias/
  ~/.radicle/keys/
  ~/.ssh/
  ~/.themes/
  ~/.vscode-oss/
  ~/Pictures/Backgrounds/
  ~/Pictures/Screenshots/
)
for mk_dir in "${mk_dirs[@]}"; do
  mkdir -p "$mk_dir"
done

# gpg requires strict perms when ~/.gnupg-forward is used as GNUPGHOME
chmod 700 ~/.gnupg-forward

declare -a conflict_paths=(
  ~/.bash_env
  ~/.bash_login
  ~/.bash_logout
  ~/.bash_profile
  ~/.bashrc
  ~/.config/gtk-3.0
  ~/.config/gtk-4.0
  ~/.config/mimeapps.list
  ~/.config/Thunar/uca.xml
  ~/.config/xfce4/xfconf/xfce-perchannel-xml/thunar.xml
  ~/.gnupg/common.conf
  ~/.gnupg-forward/gpg.conf
  ~/.gtkrc-2.0
  ~/.vscode-oss/argv.json
  ~/.zlogin
  ~/.zlogout
  ~/.zprofile
  ~/.zshenv
  ~/.zshrc
)
echo "Checking for files/directories that will conflict with stow"
for conflict_path in "${conflict_paths[@]}"; do
  rm_if_not_stowed "$conflict_path" || {
    echo "failed to remove stow conflicts"
  }
done

if ! [ -e "$base_path/hyprland/.config/sunsetr/geo.toml" ]; then
  touch "$base_path/hyprland/.config/sunsetr/geo.toml" || {
    echo "failed to create sunsetr geo.toml"
    exit 1
  }
fi

declare -a stow_dirs_setup=(
  bash
  git
  gpg
  paru
  rust
  ssh
  yay
  zsh
)

echo "Stowing setup configs"
for stow_dir in "${stow_dirs_setup[@]}"; do
  stow_config "$stow_dir"
done

systemd_user_enable_start "$base_path"/gpg/.config/systemd/user/gnupg-forward-socketdir.service
systemd_user_enable_start /usr/lib/systemd/user/gpg-agent.service
systemd_user_enable_start "$base_path"/gpg/.config/systemd/user/ssh-auth-sock.service

gpg_ssh_agent

import_gpg_pubkey

pass init "$gpg_primary_key" || {
  echo "failed to init pass"
  exit 1
}

pkglist_remove_path="$data_path"/pkgs/remove.txt

echo "Decrypting data"
load_secret_files
if [[ "$is_graphical" == true ]]; then
  decrypt_secret_files c g m
else
  decrypt_secret_files c m
fi

# check for packages to be removed
if [[ -f "$pkglist_remove_path" ]]; then
  declare -a old_pkgs=()
  readarray -t old_pkgs <"$pkglist_remove_path"
  echo "Checking for old packages to remove"
  for old_pkg in "${old_pkgs[@]}"; do
    remove_package "$old_pkg"
  done
fi

# check for packages to be installed
pkglist_path="$data_path"/pkgs/"$current_hostname".txt

# If pkglist_system_path exists, it takes precedence over the backup
if [[ -f $pkglist_system_path ]]; then
  # make sure pkglist_system_path is symlinked to pkglist_path_current
  # if pkglist_path exists and is not symlinked to pkglist_system_path, then remove it
  if [[ -f $pkglist_path ]]; then
    pkglist_link_path=$(readlink -f "$pkglist_path")
    if [[ ! "$pkglist_link_path" == "$pkglist_system_path" ]]; then
      echo "removing ${pkglist_path} because it's not a symlink to ${pkglist_system_path}"
      rm -f "$pkglist_path"
    fi
  fi

  ln -fs "$pkglist_system_path" "$pkglist_path"
else
  # restore from backup
  if [[ -f "$data_path/pkgs/$current_hostname.txt.asc.gpg" ]]; then
    gpg_decrypt_file "$data_path/pkgs/$current_hostname.txt.asc.gpg" "$pkglist_path"
  else
    echo "No pkglist backup for ${current_hostname}; skipping package restore."
  fi
fi

if [[ -s "$pkglist_path" ]]; then
  declare -a pkgs=()
  readarray -t pkgs <"$pkglist_path"
  install_packages "${pkgs[@]}" || {
    echo "failed to install packages"
  }
else
  echo "pkglist ${pkglist_path} is missing or empty; skipping package installation."
fi

declare -a user_groups=(
  docker
  kvm
  libvirt
  plugdev
  ssh-users
  uucp
  scard
)

# Add user to groups needed by various packages
if [[ "$is_graphical" == true ]]; then
  user_groups+=(
    audio
    gamemode
    games
  )
fi
for user_group in "${user_groups[@]}"; do
  echo "Adding user to group ${user_group}"
  add_group_user "$user_group"
done

declare -a systemd_units=(
  /usr/lib/systemd/system/clamav-freshclam-once.timer
  /usr/lib/systemd/system/power-profiles-daemon.service
  /usr/lib/systemd/system/smartd.service
)
if [[ "$is_graphical" == true ]]; then
  systemd_units+=(
    /usr/lib/systemd/system/bluetooth.service
    /usr/lib/systemd/system/ly@tty1.service
    /usr/lib/systemd/system/ollama.service
    /usr/lib/systemd/system/swayosd-libinput-backend.service
    # /usr/lib/systemd/system/input-remapper.service
  )
fi
for systemd_unit in "${systemd_units[@]}"; do
  systemd_enable_start "$systemd_unit"
done

rustup default stable || {
  echo "failed to setup rust stable toolchain"
  exit 1
}

rustup update || {
  echo "failed to update Rust toolchain"
  exit 1
}

rustup component add clippy rustfmt || {
  echo "failed to install Rust components"
  exit 1
}

sudo update-smart-drivedb

echo "Copying common system configuration"
rsync_system_config common/

remove_legacy_files

if [[ "$current_hostname" == "$laptop_hostname" ]]; then
  echo "Copying laptop system configuration"
  rsync_system_config "$laptop_hostname"/

  sudo systemd-tmpfiles --create /etc/tmpfiles.d/battery-charge-thresholds.conf || {
    echo "failed to create the battery charge thresholds state directory"
    exit 1
  }

  pam_rule="auth      sufficient      pam_fprintd.so max_tries=5 timeout=10"
  read -p "Add PAM fprintd rules? (${pam_rule}) (y/N)?" -n 1 -r
  echo
  if [[ $REPLY =~ ^[Yy]$ ]]; then
    sudo vi /etc/pam.d/sudo
    sudo vi /etc/pam.d/system-local-login
  fi

  declare -a systemd_units_laptop=(
    /usr/lib/systemd/system/acpid.service
  )
  for systemd_unit in "${systemd_units_laptop[@]}"; do
    systemd_enable_start "$systemd_unit"
  done

  systemctl --user daemon-reload || {
    echo "failed to daemon-reload"
    exit 1
  }

  declare -a systemd_user_units_laptop=(
    "$base_path"/scripts/.config/systemd/user/tablet-rotate.service
    "$base_path"/scripts/.config/systemd/user/battery-charge-thresholds.timer
  )
  for systemd_user_unit_laptop in "${systemd_user_units_laptop[@]}"; do
    systemd_user_enable_start "$systemd_user_unit_laptop"
  done

elif [[ "$current_hostname" == "$desktop_hostname" ]]; then
  # Update amdgpu boot parameter
  # https://wiki.archlinux.org/title/AMDGPU#Boot_parameter
  amdgpu_key="amdgpu.ppfeaturemask"
  cmd_line_file_path=${base_path}/system/${desktop_hostname}/etc/cmdline.d/amdgpu_ppfeaturemask.conf
  amdgpu_boot_parameter=$(
    printf '%s=0x%x\n' "$amdgpu_key" "$(($(cat /sys/module/amdgpu/parameters/ppfeaturemask) | 0x4000))"
  )
  if [[ -f "$cmd_line_file_path" ]]; then
    # 0 = present, 1 = absent, anything else = not read
    amdgpu_exists=0
    grep -Fq "$amdgpu_boot_parameter" "$cmd_line_file_path" || amdgpu_exists=$?
    if ((amdgpu_exists > 1)); then
      echo "failed to read ${cmd_line_file_path}"
      exit 1
    fi
    if ((amdgpu_exists == 0)); then
      echo "${amdgpu_key} already exists in ${cmd_line_file_path}. skipping."
    else
      echo "Writing boot parameter '$amdgpu_boot_parameter' to $cmd_line_file_path"
      echo "$amdgpu_boot_parameter" >"$cmd_line_file_path"
    fi
  else
    echo "${cmd_line_file_path} does not exist!"
    exit 1
  fi

  echo "Copying desktop system configuration"
  rsync_system_config "$desktop_hostname"/

  declare -a stow_dirs_desktop=(
    liquidctl
  )

  echo "Stowing ${desktop_hostname} configs"
  for stow_dir in "${stow_dirs_desktop[@]}"; do
    stow_config "$stow_dir"
  done

  declare -a systemd_units_desktop=(
    /usr/lib/systemd/system/coolercontrold.service
    /usr/lib/systemd/system/lactd.service
  )
  for systemd_unit_desktop in "${systemd_units_desktop[@]}"; do
    systemd_enable_start "$systemd_unit_desktop"
  done

  systemctl --user daemon-reload || {
    echo "failed to daemon-reload"
    exit 1
  }

  declare -a systemd_user_units_desktop=(
    "$base_path"/liquidctl/.config/systemd/user/liquidctl.service
    "$base_path"/coolercontrol/.config/systemd/user/coolercontrol.service
  )
  for systemd_user_unit_desktop in "${systemd_user_units_desktop[@]}"; do
    systemd_user_enable_start "$systemd_user_unit_desktop"
  done
elif is_server_hostname "$current_hostname"; then
  if [[ -d "$system_config_path/$current_hostname" ]]; then
    echo "Copying server system configuration"
    rsync_system_config "$current_hostname"/
  fi
fi

# Graphical-only: themes, cursors, submodules
if [[ "$is_graphical" == true ]]; then
  # Check if certain submodules get updated, so we don't build them unnecessarily
  hackneyed_updated=false
  # a fresh clone has no checkout yet: that counts as an update
  hackneyed_hash_old=$(git -C "$git_submodule_path"/hackneyed-cursor rev-parse --short HEAD 2>/dev/null || echo none)

  update_submodules

  hackneyed_hash_new=$(git -C "$git_submodule_path"/hackneyed-cursor rev-parse --short HEAD)
  if [[ "$hackneyed_hash_old" != "$hackneyed_hash_new" ]]; then
    hackneyed_updated=true
    echo "hackneyed-cursor has been updated"
  fi

  echo "Copying themes from git repo to dotfiles locations"

  # If Hackneyed Dark build does not exist, then build it
  if [[ ! -d "$base_path"/gtk/.icons/hackneyed-dark ]] || [[ $hackneyed_updated == true ]]; then
    echo "Building hackneyed cursor"

    cd "$git_submodule_path"/hackneyed-cursor || {
      echo "failed to cd to hackneyed-cursor"
      exit 1
    }

    make clean distclean || {
      echo "failed to clean hackneyed cursor"
      exit 1
    }

    make -O DARK_THEME=1 dist || {
      echo "failed to make hackneyed cursor"
      exit 1
    }

    rmrf "$base_path"/gtk/.icons/hackneyed-dark
    # cp instead of ln because the build dir will get reset by git
    cp -R "$git_submodule_path"/hackneyed-cursor/Hackneyed-Dark "$base_path"/gtk/.icons/hackneyed-dark

    make clean || {
      echo "failed to clean hackneyed make files"
      exit 1
    }
    rm -f ./*.tar.bz2
    cd "$base_path" || {
      echo "failed to cd to ${base_path}"
      exit 1
    }
  else
    echo "Skipping hackneyed cursor build"
  fi

  fix_catppuccin_bat_theme

  submodule_link alacritty-theme/themes/catppuccin_mocha.toml alacritty/.config/alacritty/themes/catppuccin_mocha.toml
  submodule_link candy-icons gtk/.icons/candy-icons
  submodule_link catppuccin-bat/themes/Catppuccin-Mocha.tmTheme bat/.config/bat/themes/Catppuccin-Mocha.tmTheme
  submodule_link catppuccin-btop/themes/catppuccin_mocha.theme btop/.config/btop/themes/catppuccin_mocha.theme
  submodule_link catppuccin-helix/themes/default/catppuccin_mocha.toml helix/.config/helix/themes/catppuccin_mocha.toml
  submodule_link catppuccin-hyprland/themes/catppuccin-mocha.lua hyprland/.config/hypr/themes/catppuccin-mocha.lua
  submodule_link catppuccin-kvantum/themes/catppuccin-mocha-mauve qt/.config/Kvantum/catppuccin-mocha-mauve
  submodule_link catppuccin-waybar/themes/mocha.css waybar/.config/waybar/theme.css
  submodule_link cryptofont/fonts/cryptofont.ttf fonts/.local/share/fonts/TTF/cryptofont.ttf
  submodule_link sweet-theme/assets gtk/.themes/Sweet/assets
  submodule_link sweet-theme/gtk-2.0 gtk/.themes/Sweet/gtk-2.0
  submodule_link sweet-theme/gtk-3.0 gtk/.themes/Sweet/gtk-3.0
  submodule_link sweet-theme/gtk-4.0 gtk/.themes/Sweet/gtk-4.0
  submodule_link sweet-theme/index.theme gtk/.themes/Sweet/index.theme
  submodule_link sweet-theme/kde/Kvantum/Sweet qt/.config/Kvantum/Sweet
fi

sync_oshbx
mkdir -p "$base_path"/openshell/.local/bin "$base_path"/openshell/.config/oshbx/agents \
  "$base_path"/openshell/.config/oshbx/plugins "$base_path"/openshell/.config/openshell/profiles
submodule_link oshbx/oshbx openshell/.local/bin/oshbx
submodule_link oshbx/agents/opencode openshell/.config/oshbx/agents/opencode
for oshbx_plugin in mise openspec pass skills; do
  submodule_link "oshbx/plugins/${oshbx_plugin}" "openshell/.config/oshbx/plugins/${oshbx_plugin}"
done
if command -v docker >/dev/null 2>&1; then
  submodule_link oshbx/plugins/docker openshell/.config/oshbx/plugins/docker
else
  rm -f "$base_path/openshell/.config/oshbx/plugins/docker"
fi
if docker_mcp_ok; then
  symlink "$base_path/openshell/plugins/docker-mcp" "$base_path/openshell/.config/oshbx/plugins/docker-mcp"
  symlink "$base_path/openshell/plugins/docker-mcp/mcp-gateway.yaml" \
    "$base_path/openshell/.config/openshell/profiles/mcp-gateway.yaml"
else
  rm -f "$base_path/openshell/.config/oshbx/plugins/docker-mcp" \
    "$base_path/openshell/.config/openshell/profiles/mcp-gateway.yaml"
fi

latest_android_config_dir=$(find ~/.config/Google -mindepth 1 -maxdepth 1 -type d -exec stat -c "%Y %n" {} \; |
  sort -nr | head -n 1 | cut -d' ' -f2-)
if [ "$latest_android_config_dir" != "" ]; then
  # copy the contents of the latest android studio config to dotfiles
  find -L "$latest_android_config_dir"/options -maxdepth 3 -type f -iname \*.xml \
    -exec cp -r --parents --update=none {} ./android/ \; || {
      echo "failed to copy latest android studio configuration files from ${latest_android_config_dir}"
      exit 1
    }

  if [ -d "./android/home" ]; then
    # copy the absolute path-ed files to the stow directory, and remove abs dir
    cp -R --update=none "./android/home/${USER}/.config/Google" ./android/.config
    rmrf ./android/home/
  fi
fi

declare -a stow_dirs_general=(
  alacritty
  bat
  bemenu
  btop
  cline
  continue
  crush
  docker
  dunst
  forge
  gallery-dl
  goose
  helix
  herdr
  java
  khal
  mako
  mcp
  mise
  networkmanager
  nvim
  nvm
  opencode
  openshell
  openspec
  pass
  radicle
  ranger
  scripts
  skillshare
  starship
  systemd
  todoman
  yt-dlp
)

if [[ "$is_graphical" == true ]]; then
  declare -a stow_dirs_general+=(
    android
    awww
    cava
    chromium
    clipse
    coolercontrol
    cura
    electron
    espanso
    figma
    fonts
    freetube
    fuzzel
    gamemode
    gammastep
    ghostty
    gpu-screen-recorder
    grayjay
    gtk
    hyprland
    input-remapper
    jellyfin
    kanshi
    kde
    lact
    librewolf
    logseq
    mangohud
    mpv
    nextcloud
    pipewire
    prusaslicer
    qbittorrent
    qt
    satty
    solaar
    steam
    swappy
    sway
    swaync
    swayosd
    thunar
    tidal-hifi
    ulauncher
    vdirsyncer
    vscodium
    waybar
    wlogout
    xdg
    yubikey
    zed
  )
fi

echo "Stowing general configs"
for stow_dir in "${stow_dirs_general[@]}"; do
  echo "Stowing ${stow_dir}"
  # --no-folding: a real ~/.config/openshell, so the ignore list applies to gateway.toml
  case "$stow_dir" in openshell) stow_config --no-folding "$stow_dir" ;; *) stow_config "$stow_dir" ;; esac
done

# Files excluded from stow by a package's .stow-local-ignore; deployed as hardlinks instead
declare -a hardlink_files=(
  openshell/.config/openshell/gateway.toml
)
for hardlink_file in "${hardlink_files[@]}"; do
  echo "Hardlinking ${hardlink_file}"
  hardlink "$base_path/$hardlink_file" "$HOME/${hardlink_file#*/}" || {
    echo "failed to hardlink ${hardlink_file}"
    exit 1
  }
done

for luau in "$base_path"/herdr/.config/herdr-automate/automations/*.luau; do
  [ -e "$luau" ] || continue
  cp "$luau" "${HOME}/.config/herdr-automate/automations/"
done

bat cache --build || {
  echo "failed to build bat cache"
  exit 1
}

skillshare init || {
  echo "failed to init skillshare. Is it already initialized?"
}

jq -r '.entries | keys[]' ~/.config/skillshare/skills/.metadata.json | xargs -n 1 skillshare update --force || {
  echo "failed to sync skillshare"
  exit 1
}

skillshare sync --all || {
  echo "failed to sync skillshare"
  exit 1
}

if [[ "$is_graphical" == true ]]; then
  vdirsyncer discover || {
    echo "failed to setup vdirsyncer mailbox"
    exit 1
  }
fi

echo "Enabling/Starting Systemd User Units"
systemctl --user daemon-reload || {
  echo "failed to userspace systemd daemon-reload"
  exit 1
}

declare -a systemd_user_targets=()
if [[ "$is_graphical" == true ]]; then
  systemd_user_targets+=(
    "$base_path"/sway/.config/systemd/user/sway-session.target
  )
fi
for systemd_user_target in "${systemd_user_targets[@]}"; do
  systemctl --user link "$systemd_user_target" || {
    echo "failed to enable target ${systemd_user_target}"
    exit 1
  }
done

declare -a systemd_user_units=("$base_path"/openshell/.config/systemd/user/oshbx-halt.service)
if docker_mcp_ok; then
  systemd_user_units+=(
    "$base_path"/docker/.config/systemd/user/docker-mcp-gateway.socket
    "$base_path"/docker/.config/systemd/user/docker-mcp-gateway-token.service
  )
fi
if [[ "$is_graphical" == true ]]; then
  systemd_user_units+=(
    "$base_path"/awww/.config/systemd/user/awww-daemon.service
    "$base_path"/awww/.config/systemd/user/awww-random.service
    "$base_path"/clipse/.config/systemd/user/clipse.service
    "$base_path"/gtk/.config/systemd/user/xsettingsd.service
    "$base_path"/hyprland/.config/systemd/user/hypridle.service
    "$base_path"/kanshi/.config/systemd/user/kanshi.service
    "$base_path"/nextcloud/.config/systemd/user/nextcloud-client.service
    "$base_path"/sway/.config/systemd/user/swayidle.service
    "$base_path"/swayosd/.config/systemd/user/swayosd.service
    "$base_path"/systemd/.config/systemd/user/enable-linger.service
    "$base_path"/systemd/.config/systemd/user/wlr-sunclock.service
    "$base_path"/vdirsyncer/.config/systemd/user/vdirsyncer-sync.timer
    "$base_path"/waybar/.config/systemd/user/setup-temps.service
    /usr/lib/systemd/user/app-com.mitchellh.ghostty.service
    /usr/lib/systemd/user/gnome-keyring-daemon.socket
    /usr/lib/systemd/user/pipewire-pulse.service
    /usr/lib/systemd/user/pipewire.service
    /usr/lib/systemd/user/sunsetr.service
    /usr/lib/systemd/user/swaync.service
    /usr/lib/systemd/user/wireplumber.service
    /usr/lib/systemd/user/yubikey-touch-detector.socket
  )
fi
for systemd_user_unit in "${systemd_user_units[@]}"; do
  systemd_user_enable_start "$systemd_user_unit"
done

echo "Reloading fonts"
fc-cache || {
  echo "Failed to reload fonts"
}

echo "Reloading udev rules"
sudo udevadm control --reload-rules || {
  echo "Failed to reload udev rules"
}

sudo udevadm trigger || {
  echo "Failed to trigger udev rules"
}

if [[ "$is_graphical" == true ]]; then
  pull_ollama_models
fi

# Docker MCP: bring the profiles up to date from the repo files
if docker_mcp_ok; then
  load_docker_mcp_profiles
  systemctl --user cat docker-secrets-engine-shim.service >/dev/null 2>&1 ||
    echo "WARNING: no docker-secrets-engine-shim.service: docker-mcp-gateway.service cannot start without it"
  if docker compose version >/dev/null 2>&1; then
    # The chrome-devtools and penpot servers run what their lockfiles pin: install after a bump.
    for docker_mcp_service in install-chrome-devtools install-penpot; do
      docker compose -f "$base_path/docker/.config/docker-mcp/compose.yaml" run --rm --no-deps "$docker_mcp_service" ||
        echo "WARNING: ${docker_mcp_service} failed: its MCP server cannot start"
    done
  else
    echo "WARNING: no docker compose plugin: docker-mcp-gateway-run needs it"
  fi
  # the servers and what the profile selects on them (tool selection, config)
  docker_mcp_pick() {
    jq -cS '[.servers[] | {key: .snapshot.server.name, value: {tools: .tools, config: .config}}] |
      sort_by(.key) | from_entries' <<<"$1"
  }

  # a profile being updated is restored from its file on any exit, an interrupt included
  docker_mcp_open=""
  exit_mcp_restored() {
    [[ -z "$docker_mcp_open" ]] || docker mcp profile import "$docker_mcp_open" >/dev/null ||
      echo "warning: could not restore the live mcp profile from $docker_mcp_open"
    cleanup_tmp_dir
  }
  trap 'exit_mcp_restored' EXIT

  # the file owns the server list and each server's tools and config; every other field comes from the catalogs
  for docker_mcp_profile in "${docker_mcp_profiles[@]}"; do
    docker_mcp_file="$(docker_mcp_profile_file "$docker_mcp_profile")"

    docker_mcp_import_profile "$docker_mcp_profile" || {
      echo "failed to compare the live mcp profile ${docker_mcp_profile} with its file"
      exit 1
    }

    docker mcp profile import "$docker_mcp_file" || {
      echo "failed to import mcp profile ${docker_mcp_profile}"
      exit 1
    }

    docker_mcp_json="$(docker mcp profile show "$docker_mcp_profile" --format json)" || {
      echo "failed to read mcp profile ${docker_mcp_profile}"
      exit 1
    }

    # keep every catalog the profile uses up to date (a pull never touches profiles)
    while IFS= read -r docker_mcp_catalog; do
      docker mcp catalog pull "$docker_mcp_catalog" || {
        echo "warning: failed to pull mcp catalog ${docker_mcp_catalog}"
      }
    done < <(jq -r '[.servers[] | select(.catalogRef) | .catalogRef] | unique[]' <<<"$docker_mcp_json")

    # Re-add every server: a catalog file wins over the catalog entry.
    declare -a docker_mcp_servers=()
    while IFS=$'\t' read -r docker_mcp_ref docker_mcp_name; do
      if [[ "$docker_mcp_ref" == "-" || -f "${base_path}/docker/.docker/mcp/catalogs/${docker_mcp_name}.yaml" ]]; then
        docker_mcp_servers+=(--server "file://${docker_mcp_name}.yaml")
      else
        docker_mcp_servers+=(--server "catalog://${docker_mcp_ref}/${docker_mcp_name}")
      fi
    done < <(jq -r '.servers[] | "\(.catalogRef // "-")\t\(.snapshot.server.name)"' <<<"$docker_mcp_json")

    docker_mcp_open="$docker_mcp_file"
    docker mcp profile server add "$docker_mcp_profile" "${docker_mcp_servers[@]}" || {
      echo "failed to update mcp profile ${docker_mcp_profile}"
      exit 1
    }

    # re-adding a server replaces its entry, which drops its tool selection and config:
    # put back what the profile had before the update
    docker_mcp_overrides="$(jq -c '[.servers[] | select(.tools != null or .config != null) |
      {key: .snapshot.server.name, value: {tools: .tools, config: .config}}] | from_entries' <<<"$docker_mcp_json")"
    if [[ "$(jq length <<<"$docker_mcp_overrides")" -gt 0 ]]; then
      docker_mcp_tmp="$tmp_path/$docker_mcp_profile.json"
      docker mcp profile show "$docker_mcp_profile" --format json |
        jq --argjson overrides "$docker_mcp_overrides" '.servers[] |= (.snapshot.server.name as $name |
          if $overrides[$name] then . + $overrides[$name] else . end)' >"$docker_mcp_tmp" || {
          echo "failed to read mcp profile ${docker_mcp_profile} for its tool selections"
          exit 1
        }
      docker mcp profile import "$docker_mcp_tmp" || {
        echo "failed to restore mcp tool selections of profile ${docker_mcp_profile}"
        exit 1
      }
    fi

    docker_mcp_after="$(docker mcp profile show "$docker_mcp_profile" --format json)" || {
      echo "failed to read mcp profile ${docker_mcp_profile}"
      exit 1
    }

    # Exporting a changed server list or tool selection would make it look intended.
    if [[ "$(docker_mcp_pick "$docker_mcp_json")" != "$(docker_mcp_pick "$docker_mcp_after")" ]]; then
      echo "mcp profile ${docker_mcp_profile}: the update changed the server list or a tool selection; not exported," \
        "live left as the file has it"
      exit 1
    fi

    docker_mcp_export_profile "$docker_mcp_profile" || exit 1
    docker_mcp_open=""
  done
fi
