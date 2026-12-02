# shellcheck shell=bats
load 'test_helper'

setup() { common_setup; }
# Sourcing defines the functions and cds to the repo: nothing else runs.
source_lib() { source "${TESTS_DIR%/*}/setup-lib.sh"; }

@test "hardlink replaces a missing target or another file with a link to the source" {
  source_lib
  local d="$BATS_TEST_TMPDIR/d"
  mkdir -p -- "$d/repo" "$d/home"
  printf repo >"$d/repo/gateway.toml"
  hardlink "$d/repo/gateway.toml" "$d/home/new"
  printf old >"$d/home/old"
  hardlink "$d/repo/gateway.toml" "$d/home/old"
  assert_equal 1 "$(stat -c %i "$d/repo/gateway.toml" "$d/home/new" "$d/home/old" | uniq | wc -l)"
}

@test "hardlink leaves the source alone when the target is the same file already" {
  source_lib
  local d="$BATS_TEST_TMPDIR/d" src="$BATS_TEST_TMPDIR/d/repo/.config/openshell/gateway.toml"
  mkdir -p -- "${src%/*}" "$d/home/.config"
  printf repo >"$src"
  ln "$src" "$d/home/link"
  hardlink "$src" "$d/home/link"
  # The directory symlink stow makes where ~/.config/openshell is missing.
  ln -s "${src%/*}" "$d/home/.config/openshell"
  hardlink "$src" "$d/home/.config/openshell/gateway.toml"
  assert_equal repo "$(cat "$src")"
}
