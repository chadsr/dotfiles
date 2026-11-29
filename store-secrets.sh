#!/usr/bin/env bash

current_hostname=$(hostname)

tmp_path=/tmp/secrets-"$current_hostname"
declare -a diff_command=(vimdiff -d)

set -euo pipefail
trap 'exit_setup' ERR
trap 'exit_setup 130' INT

source "$(dirname "${BASH_SOURCE[0]}")/setup-lib.sh" || {
  echo "failed to source setup-lib.sh"
  exit 1
}

trap 'cleanup_tmp_dir' EXIT

help() {
  printf "Stores configuration secrets to \"%s\".\n" "$data_path"
}

import_gpg_pubkey

init_tmp_dir

load_secret_files
encrypt_secret_files

# Not secrets, but included in this script anyway
load_docker_mcp_profiles

for docker_mcp_profile in "${docker_mcp_profiles[@]}"; do
  docker_mcp_export_profile "$docker_mcp_profile" confirm
done
