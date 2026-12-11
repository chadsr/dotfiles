#!/usr/bin/env bash

# Shared helpers sourced by setup.sh, setup-macos.sh and store-secrets.sh

gpg_primary_key=0x2B7340DB13C85766
gpg_encryption_subkey=0x79C70BBE4865D828

# The repo is the directory of this file.
cd "$(dirname "${BASH_SOURCE[0]}")" || {
  echo "failed to cd to the repo"
  return 1
}

base_path=$PWD
data_path="$base_path"/data
system_config_path="$base_path"/system
git_submodule_path="$base_path"/.git_submodules

# End of the script: with the status of the failing command, or with the number given.
exit_setup() {
  local rv=${1:-$?}
  printf "\n\nExiting setup (status %s)...\n" "$rv"
  exit "$rv"
}

init_tmp_dir() {
  rm -rf "$tmp_path" # purge any plaintext from a crashed run
  mkdir -p "$tmp_path" || {
    echo "failed to create ${tmp_path}"
    return 1
  }
  chmod 700 "$tmp_path"
}

cleanup_tmp_dir() {
  if [[ -n ${tmp_path+x} && -d $tmp_path ]]; then
    rm -rf "$tmp_path"
  fi
}

# A declined prompt ends the script.
prompt_exit() {
  read -rp "$1 Continue or Abort? (y/N)" answer
  case ${answer:0:1} in
  y | Y)
    return 0
    ;;
  *)
    exit_setup 1
    ;;
  esac
}

rmrf() {
  rm -rf "${1}" || {
    echo "failed to recursively remove ${1}"
    return 1
  }
}

symlink() {
  if [[ -e "${2}" || -L "${2}" ]]; then
    if [[ ! -L "${2}" ]]; then
      echo "${2} already exists and is an irregular type. Check manually whether this is safe to replace with ${1}."
      return 1
    fi

    echo "Removing existing symlink at ${2}"
    rmrf "${2}" || {
      echo "failed to remove old symlink: ${2}"
      return 1
    }
  fi

  if [[ "$OSTYPE" == darwin* ]]; then
    # BSD ln does not support relative symlinks
    ln -s "${1}" "${2}" || {
      echo "failed to symlink: ${1} to ${2}"
      return 1
    }
  else
    # Stow only supports relative symlinks
    ln -rs "${1}" "${2}" || {
      echo "failed to symlink: ${1} to ${2}"
      return 1
    }
  fi
}

# A file or directory of a submodule, linked into the package that uses it.
submodule_link() {
  symlink "${git_submodule_path}/${1}" "${base_path}/${2}"
}

hardlink() {
  if [[ -d "${2}" && ! -L "${2}" ]]; then
    echo "${2} already exists and is a directory. Check manually whether this is safe to replace with ${1}."
    return 1
  fi

  # Same inode: the rm -f below would delete the source through a stowed directory.
  [[ ! "${1}" -ef "${2}" ]] || return 0
  # a hardlink cannot follow a repo file that was rewritten, so the old link is always replaced
  [[ ! -e "${2}" && ! -L "${2}" ]] || rm -f "${2}"
  ln "${1}" "${2}" || {
    echo "failed to hardlink: ${1} to ${2}"
    return 1
  }
}

install_packages() {
  # shellcheck disable=SC2154
  case "$package_manager" in
  */brew)
    "$package_manager" install -- "${@}" || {
      echo "failed to install:"
      echo "${@}"
      return 1
    }
    ;;
  */yay)
    "$package_manager" -S --noconfirm --needed --noredownload -- "${@}" || {
      echo "failed to install:"
      echo "${@}"
      return 1
    }
    ;;
  *)
    echo "unsupported package manager: ${package_manager}"
    return 1
    ;;
  esac
}

remove_package() {
  case "$package_manager" in
  */brew)
    if "$package_manager" list --formula "${1}" >/dev/null; then
      "$package_manager" uninstall "${1}" >/dev/null || {
        :
      }
    fi
    ;;
  */yay)
    if "$package_manager" -Qi "${1}" >/dev/null; then
      "$package_manager" -R --noconfirm -- "${1}" >/dev/null || {
        :
      }
    fi
    ;;
  *)
    echo "unsupported package manager: ${package_manager}"
    return 1
    ;;
  esac
}

diff_files() {
  if [[ ! -f "$1" ]] && [[ ! -L "$1" ]]; then
    echo "file ${1} does not exist"
    return 1
  fi
  if [[ ! -f "$2" ]] && [[ ! -L "$2" ]]; then
    echo "file ${2} does not exist"
    return 1
  fi

  if (cmp -s "$1" "$2"); then
    # If they are identical, then return
    return 0
  else
    # shellcheck disable=SC2154
    # exit 1 = differences shown; >=2 is an error
    local diff_rv=0
    # shellcheck disable=SC2154
    "${diff_command[@]}" "$1" "$2" || diff_rv=$?
    if ((diff_rv > 1)); then
      echo "${diff_command[0]} on ${1} <-> ${2}' exited with error (${diff_rv})"
      return 1
    fi
  fi
}

# gpg is used directly throughout setup; decrypt diffs prevent unwanted changes going unnoticed
gpg_decrypt_file() {
  if [[ ! -f "$1" ]] && [[ ! -L "$1" ]]; then
    echo "input file ${1} does not exist"
    return 1
  fi

  local input_file_path="${1}"
  local output_file_path="${2}"
  local output_filename
  output_filename=$(basename "$output_file_path")

  # shellcheck disable=SC2154
  local tmp_output_file_path="${tmp_path}/${output_filename}"

  echo "Decrypting ${input_file_path} to ${tmp_output_file_path}"

  gpg --quiet --no-verbose --local-user "$gpg_encryption_subkey" --armor --decrypt --yes \
    --output "$tmp_output_file_path" "$input_file_path" >/dev/null || {
      echo "failed to decrypt file ${input_file_path} to ${tmp_output_file_path}"
      return 1
    }

  # if the file to replace already exists, perform a diff to check for changes
  if [[ -f "$output_file_path" ]]; then
    diff_files "$output_file_path" "$tmp_output_file_path" || return 1
  fi

  cp -f "$tmp_output_file_path" "$output_file_path" || {
    echo "failed to copy '${tmp_output_file_path}' to '${output_file_path}'"
    return 1
  }

  chmod 600 "$output_file_path"
}

gpg_encrypt_file() {
  if [[ ! -f "$1" ]] && [[ ! -L "$1" ]]; then
    echo "input file ${1} does not exist"
    return 1
  fi

  local input_file_path="$1"
  local output_file_path="$2"
  local output_filename
  output_filename=$(basename "$output_file_path")
  local tmp_output_file_path="${tmp_path}/${output_filename}"
  local input_file_existing_equal=false

  # if the file to replace already exists, perform a diff to check for changes
  if [[ -f "$output_file_path" ]]; then
    tmp_output_file_path_current="$tmp_output_file_path".current
    gpg --quiet --no-verbose --local-user "$gpg_encryption_subkey" --armor --decrypt --yes \
      --output "$tmp_output_file_path_current" "$output_file_path" >/dev/null || {
        echo "failed to decrypt file ${output_file_path} to ${tmp_output_file_path_current}"
        return 1
      }

    if (cmp -s "$tmp_output_file_path_current" "$input_file_path"); then
      input_file_existing_equal=true
    else
      diff_files "$tmp_output_file_path_current" "$input_file_path" || return 1
    fi
  fi

  if [[ $input_file_existing_equal == true ]]; then
    printf "%s <-> %s are equal. skipping encryption.\n" "$input_file_path" "$output_file_path"
  else
    gpg --quiet --no-verbose --local-user "$gpg_encryption_subkey" --recipient "$gpg_encryption_subkey" \
      --armor --sign --yes --output "$tmp_output_file_path" --encrypt "$input_file_path" >/dev/null || {
        echo "failed to encrypt file ${input_file_path} to ${tmp_output_file_path}"
        return 1
      }

    cp -f "$tmp_output_file_path" "$output_file_path" || {
      echo "failed to copy '${tmp_output_file_path}' to '${output_file_path}'"
      return 1
    }

    printf "%s -> %s\n" "$input_file_path" "$output_file_path"
  fi
}

# Secret files, one per line: "<tag> <live path> <file under data/>". Tags: c Linux, g graphical, m also the Mac,
# p the package list.
# A live path under $HOME is relative to the package of its data file; the others are absolute.
load_secret_files() {
  # shellcheck disable=SC2154
  local loader_entries="system/${current_hostname}/boot/loader/entries"
  secret_files=(
    "m .android/keystores/keystore android/keystores/keystore.asc.gpg"
    "g .config/ai-usagebar/config.toml waybar/ai-usagebar/config.toml.asc.gpg"
    "g .config/cura/5.11/cura.cfg cura/cura.cfg.asc.gpg"
    "c .config/gallery-dl/config.json gallery-dl/config.json.asc.gpg"
    "g .config/gtk-3.0/bookmarks gtk/bookmarks.asc.gpg"
    "g .config/khal/config khal/config.asc.gpg"
    "g .config/mimeapps.list xdg/mimeapps.list.asc.gpg"
    "g .config/Nextcloud/nextcloud.cfg nextcloud/nextcloud.cfg.asc.gpg"
    "g .config/PrusaSlicer/PrusaSlicer.ini prusaslicer/PrusaSlicer.ini.asc.gpg"
    "c .config/qBittorrent/categories.json qbittorrent/categories.json.asc"
    "c .config/qBittorrent/qBittorrent.conf qbittorrent/qBittorrent.conf.asc"
    "g .config/tidal-hifi/config.json tidal-hifi/config.json.asc.gpg"
    "g .config/vdirsyncer/config vdirsyncer/config.asc.gpg"
    "g .config/waybar-crypto/config.ini waybar/waybar-crypto/config.ini.asc.gpg"
    "c .docker/mcp/config.yaml docker/mcp/config.yaml.asc.gpg"
    "m .local/state/herdr/client/endpoints.json herdr/${current_hostname}/endpoints.json.asc.gpg"
    "g .radicle/keys/radicle radicle/keys/radicle.asc.gpg"
    "m .ssh/config ssh/config.asc.gpg"
    "p /etc/pkglist.txt pkgs/${current_hostname}.txt.asc.gpg"
    "g $base_path/$loader_entries/arch-cachyos.conf $loader_entries/arch-cachyos.asc.conf"
    "g $base_path/$loader_entries/arch-zen.conf $loader_entries/arch-zen.asc.conf"
    "c $data_path/pkgs/remove.txt pkgs/remove.txt.asc.gpg"
  )
}

# Decrypt the secrets tagged with one of the given letters; a live path under $HOME lands in its package.
decrypt_secret_files() {
  local entry tag live data
  for entry in "${secret_files[@]}"; do
    read -r tag live data <<<"$entry"
    [[ " $* " == *" $tag "* ]] || continue
    [[ "$live" == /* ]] || live="$base_path/${data%%/*}/$live"
    [[ -f "$data_path/$data" ]] || continue
    gpg_decrypt_file "$data_path/$data" "$live"
  done
}

# Encrypt every secret whose live file exists.
encrypt_secret_files() {
  local entry _ live data
  for entry in "${secret_files[@]}"; do
    read -r _ live data <<<"$entry"
    [[ "$live" == /* ]] || live="$HOME/$live"
    if [[ -f "$live" ]]; then
      gpg_encrypt_file "$live" "$data_path/$data"
    else
      echo "No file found for $live."
    fi
  done
}

rm_if_not_stowed() {
  # never remove what resolves into the repo
  local resolved
  resolved=$(readlink -f "${1}" 2>/dev/null || true)
  if [[ "$resolved" == "$base_path" || "$resolved" == "$base_path"/* ]]; then
    return 0
  fi

  rm -rfv "${1}" || {
    echo "failed to remove conflict path ${1}"
    return 1
  }
}

rsync_system_config() {
  local system_config_full_path="$system_config_path"/"${1}"
  local rsync_bin="rsync"
  local rsync_chown="root:root"
  local system_status=""

  if [[ "$OSTYPE" == "darwin"* ]]; then
    rsync_bin="/opt/homebrew/bin/rsync"
    rsync_chown="root:wheel"
  fi

  if [[ ! -d "$system_config_full_path" ]]; then
    echo "The provided path '${system_config_full_path}' does not exist!"
    return 1
  fi

  # only root-apply committed content; the boot and cmdline files are machine-written
  system_status="$(git -C "$base_path" status --porcelain -- "system/${1%/}")" || {
    echo "failed to read the git status of system/${1%/}"
    return 1
  }
  local -a dirty_system_paths=()
  while IFS= read -r dirty_line; do
    dirty_system_paths+=("$dirty_line")
  done < <(printf '%s' "$system_status" |
    grep -Ev 'system/[^/]+/boot/loader/entries/|system/[^/]+/etc/cmdline\.d/' || true)

  if ((${#dirty_system_paths[@]} > 0)); then
    echo "Uncommitted changes under system/${1%/}: commit or stash before applying system config as root:"
    printf '  %s\n' "${dirty_system_paths[@]}"
    return 1
  fi

  sudo "$rsync_bin" --chown="$rsync_chown" --open-noatime --exclude='.gitkeep' --progress -ruacvLKO \
    -- "$system_config_full_path"/* / || {
      echo "failed to rsync system config from ${system_config_full_path} to root filesystem"
      return 1
    }
}

stow_config() {
  stow -R -v "$@" || {
    echo "Failed to stow config: stow -R -v $*"
    exit 1
  }
}

import_gpg_pubkey() {
  # If our primary GPG key is not yet imported, import it
  if [[ ! $(gpg --list-keys "$gpg_primary_key") ]]; then
    gpg --import "$data_path"/gpg/"${gpg_primary_key#0x}".asc || {
      echo "failed to import GPG pubkey"
      exit 1
    }

    gpg --tofu-policy good "$gpg_primary_key" || {
      echo "failed to set gpg tofu policy"
      exit 1
    }
  fi
}

update_submodules() {
  git submodule update --init --recursive --progress || {
    echo "failed to update git submodules"
    exit 1
  }

  git submodule foreach --recursive git clean -xfd || {
    echo "failed to clean git submodules"
    exit 1
  }

  git submodule foreach --recursive git reset --hard || {
    echo "failed to reset git submodules"
    exit 1
  }
}

sync_oshbx() {
  local dir="$git_submodule_path/oshbx"
  if [[ -d "$dir/.git" ]]; then
    git -C "$dir" pull --ff-only origin main || {
      echo "failed to update oshbx"
      exit 1
    }
  else
    mkdir -p "$git_submodule_path"
    rm -rf "$dir"
    git clone --branch main --single-branch https://github.com/chadsr/oshbx.git "$dir" || {
      echo "failed to clone oshbx"
      exit 1
    }
  fi
}

fix_catppuccin_bat_theme() {
  # Fix for spacing breaking the space delimited tuples
  mv "$git_submodule_path"/catppuccin-bat/themes/Catppuccin\ Mocha.tmTheme \
    "$git_submodule_path"/catppuccin-bat/themes/Catppuccin-Mocha.tmTheme || {
      echo "failed to move catppuccin-bat theme"
      exit 1
    }
}

declare -a ollama_models=(
  qwen2.5-coder:1.5b
  nomic-embed-text:latest
)

pull_ollama_models() {
  for ollama_model in "${ollama_models[@]}"; do
    ollama pull "$ollama_model" || {
      echo "failed to install ${ollama_model}"
      exit 1
    }
  done
}

# The MCP profiles the repo holds: docker/.docker/mcp/profiles/<id>.yaml
load_docker_mcp_profiles() {
  docker_mcp_profiles=()
  local file
  for file in "$base_path"/docker/.docker/mcp/profiles/*.yaml; do
    [[ -f "$file" ]] || continue
    # import stores a profile under the id in its file
    [[ "$(sed -n 's/^id: *//p' "$file")" == "$(basename "$file" .yaml)" ]] || continue
    docker_mcp_profiles+=("$(basename "$file" .yaml)")
  done
}

docker_mcp_profile_file() {
  printf '%s/docker/.docker/mcp/profiles/%s.yaml' "$base_path" "${1}"
}

docker_mcp_ok() {
  docker mcp version >/dev/null 2>&1
}

# Export the live profile under $tmp_path. Exit 0: its file differs; 1: the same; 2: not readable.
# Whitespace and quotes do not count: yamlfmt runs at commit.
docker_mcp_live_differs() {
  local file
  docker mcp profile export "$1" "$tmp_path/$1.yaml" >/dev/null || {
    echo "failed to export mcp profile $1"
    return 2
  }
  file="$(docker_mcp_profile_file "$1")"
  [[ ! -f "$file" ]] || ! cmp -s <(tr -d "[:space:]\"'" <"$file") <(tr -d "[:space:]\"'" <"$tmp_path/$1.yaml")
}

# An import replaces the live profile: ask first when it differs from its file.
docker_mcp_import_profile() {
  local profile="${1}" file rc=0
  file="$(docker_mcp_profile_file "$profile")"

  docker mcp profile show "$profile" --format json >/dev/null 2>&1 || return 0
  docker_mcp_live_differs "$profile" || rc=$?
  if ((rc == 2)); then
    return 1
  fi
  if ((rc == 1)); then
    return 0
  fi

  diff -uwB --label "live profile $profile" --label "$file" "$tmp_path/$profile.yaml" "$file" || true
  prompt_exit "Import $file over the live profile $profile?"
}

# Write the live profile to its file, only when the file differs from it.
# With a second argument the difference is shown and confirmed first.
docker_mcp_export_profile() {
  local profile="${1}" file rc=0
  file="$(docker_mcp_profile_file "$profile")"

  docker_mcp_live_differs "$profile" || rc=$?
  if ((rc == 2)); then
    return 1
  fi
  if ((rc == 1)); then
    echo "mcp profile $profile is up to date"
    return 0
  fi

  if [[ -n "${2:-}" ]]; then
    diff -uwB "$file" "$tmp_path/$profile.yaml" || true
    prompt_exit "Overwrite $file with the live profile $profile?"
  fi

  cp -f "$tmp_path/$profile.yaml" "$file" || {
    echo "failed to write $file"
    return 1
  }
  echo "mcp profile $profile exported"
}
