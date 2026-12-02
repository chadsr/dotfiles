# shellcheck shell=bats
load '../test_helper'
setup() { common_setup; }

# Run oc in the host checkout $1.
oc() { (cd -- "$1" && bash "$OC" "${@:2}"); }
# The sandbox checkout of the host checkout $1.
sb() { echo "$OC_TEST_ROOT/$(basename -- "$1")"; }
# The name oc gives the sandbox of the host checkout $1.
sb_name() {
  local top
  top="$(readlink -f -- "$1")"
  printf 'oc-%s-%s' "$(basename -- "$top")" "$(printf '%s' "$top" | sha1sum | cut -c1-8)"
}
# The tree of the working tree of $1 with every change staged; the index is left alone.
wt_tree() {
  local index
  index="$(mktemp)"
  rm -f -- "$index" # an empty file is no index
  GIT_INDEX_FILE="$index" git -C "$1" add -A
  GIT_INDEX_FILE="$index" git -C "$1" write-tree
  rm -f -- "$index"
}

# A host checkout $1 with a file named and filled with each of $2.., and its sandbox, pushed once.
project() {
  local d="$BATS_TEST_TMPDIR/$1" f
  git init -q -b main "$d"
  git -C "$d" commit -q --allow-empty -m init
  for f in "${@:2}"; do printf '%s\n' "$f" >"$d/$f"; done
  git -C "$d" add -A
  git -C "$d" commit -qm files
  touch "$OC_TEST_SBOX/$(sb_name "$d")"
  oc "$d" push
}

@test "pull fast-forwards the host to the commit the sandbox made" {
  local d="$BATS_TEST_TMPDIR/proj"
  project proj a
  echo agent >>"$(sb "$d")/a"
  git -C "$(sb "$d")" commit -qam "agent: a"
  run oc "$d" pull
  assert_success
  assert_equal "$(git -C "$(sb "$d")" rev-parse HEAD)" "$(git -C "$d" rev-parse HEAD)"
  assert_file_contains "$d/a" agent
}

@test "pull parks the sandbox's commit while a merge is in progress on the host: no reset ends it" {
  local d="$BATS_TEST_TMPDIR/proj" head
  project proj a
  head="$(git -C "$d" rev-parse HEAD)"
  git -C "$d" checkout -q -b side
  echo side >>"$d/side"
  git -C "$d" add side
  git -C "$d" commit -qm side
  git -C "$d" checkout -q main
  git -C "$d" merge -q --no-ff --no-commit side
  echo agent >>"$(sb "$d")/a"
  git -C "$(sb "$d")" commit -qam "agent: a"
  run oc "$d" pull
  assert_success
  assert_output --partial 'a merge is in progress'
  run grep -E '^[0-9a-f]{40}$' <<<"$output"
  assert_failure
  assert_file_exists "$d/.git/MERGE_HEAD"
  assert_equal "$head" "$(git -C "$d" rev-parse HEAD)"
  assert_equal "$(git -C "$(sb "$d")" rev-parse HEAD)" "$(git -C "$d" rev-parse "refs/oc-sync/$(sb_name "$d")")"
}

@test "a pull whose state file cannot be written removes the old one: the changes are applied, not offered again" {
  local d="$BATS_TEST_TMPDIR/proj"
  project proj a
  echo agent >>"$(sb "$d")/a"
  mkdir "$OC_STATE_DIR/$(sb_name "$d").env.tmp"
  run oc "$d" pull
  assert_failure
  assert_output --partial 'cannot write the state file'
  assert_file_contains "$d/a" agent
  assert_file_not_exists "$OC_STATE_DIR/$(sb_name "$d").env"
}

@test "pull brings the sandbox's uncommitted edits back, uncommitted" {
  local d="$BATS_TEST_TMPDIR/proj" head
  project proj a
  echo agent >>"$(sb "$d")/a"
  head="$(git -C "$d" rev-parse HEAD)"
  run oc "$d" pull
  assert_success
  assert_file_contains "$d/a" agent
  assert_equal "$head" "$(git -C "$d" rev-parse HEAD)"
  assert_equal " M a" "$(git -C "$d" status --porcelain)"
}

@test "pull of a sandbox without changes pulls nothing" {
  local d="$BATS_TEST_TMPDIR/proj"
  project proj a
  run oc "$d" pull
  assert_success
  assert_output --partial 'nothing to pull'
}

@test "pull keeps the host's commits: the sandbox's wait on a ref, its edits are applied" {
  local d="$BATS_TEST_TMPDIR/proj" agent host
  project proj a
  echo agent >>"$(sb "$d")/a"
  git -C "$(sb "$d")" commit -qam "agent: a"
  agent="$(git -C "$(sb "$d")" rev-parse HEAD)"
  echo host >"$d/c"
  git -C "$d" add c
  git -C "$d" commit -qm "host: c"
  host="$(git -C "$d" rev-parse HEAD)"
  run oc "$d" pull
  assert_success
  assert_equal "$host" "$(git -C "$d" rev-parse HEAD)"
  assert_equal "$agent" "$(git -C "$d" rev-parse "refs/oc-sync/$(sb_name "$d")")"
  assert_file_contains "$d/a" agent
  assert_file_not_exists "$OC_STATE_DIR/$(sb_name "$d").env"
}

@test "pull parks a commit the sandbox made on another branch: the host's branch keeps its commit" {
  local d="$BATS_TEST_TMPDIR/proj" head
  project proj a
  echo agent >>"$(sb "$d")/a"
  git -C "$(sb "$d")" checkout -qb feature
  git -C "$(sb "$d")" commit -qam "agent: a"
  head="$(git -C "$d" rev-parse HEAD)"
  run oc "$d" pull
  assert_success
  assert_equal "$head" "$(git -C "$d" rev-parse HEAD)"
  assert_equal "$(git -C "$(sb "$d")" rev-parse HEAD)" "$(git -C "$d" rev-parse "refs/oc-sync/$(sb_name "$d")")"
  run git -C "$d" rev-parse -q --verify refs/heads/feature
  assert_failure
  assert_file_contains "$d/a" agent
  assert_equal " M a" "$(git -C "$d" status --porcelain)"
}

@test "pull leaves a clashing hunk as .rej, keeps the whole patch and counts as done" {
  local d="$BATS_TEST_TMPDIR/proj"
  project proj a
  seq 7 >"$(sb "$d")/a"
  seq 7 >"$d/a"
  sed -i 's/^4$/agent/' "$(sb "$d")/a"
  sed -i 's/^4$/host/' "$d/a"
  run oc "$d" pull
  assert_success
  assert_equal host "$(sed -n 4p "$d/a")"
  assert_file_exists "$d/a.rej"
  assert_file_exists "$OC_STATE_DIR/$(sb_name "$d").rejected-"*.patch
  assert_file_exists "$OC_STATE_DIR/$(sb_name "$d").env"
}

@test "pull applies nothing when the host deleted a file the sandbox edited" {
  local d="$BATS_TEST_TMPDIR/proj" state
  project proj a
  echo agent >>"$(sb "$d")/a"
  state="$(cat "$OC_STATE_DIR/$(sb_name "$d").env")"
  rm "$d/a"
  run oc "$d" pull
  assert_failure
  assert_file_not_exists "$d/a"
  assert_equal "$state" "$(cat "$OC_STATE_DIR/$(sb_name "$d").env")"
}

@test "pull of a sandbox that is gone removes the state file" {
  local d="$BATS_TEST_TMPDIR/proj"
  project proj a
  rm "$OC_TEST_SBOX/$(sb_name "$d")"
  run oc "$d" pull
  assert_success
  assert_file_not_exists "$OC_STATE_DIR/$(sb_name "$d").env"
}

@test "pull refuses a link in .oc-sync-out and reads nothing through it" {
  local d="$BATS_TEST_TMPDIR/proj"
  project proj a
  echo agent >>"$(sb "$d")/a"
  printf 'host only\n' >"$BATS_TEST_TMPDIR/host-file"
  MOCK_SYNC_LINK="$BATS_TEST_TMPDIR/host-file" run oc "$d" pull
  assert_failure
  assert_output --partial 'step: not plain files in .oc-sync-out'
  run grep -q 'host only' <<<"$output"
  assert_failure
  run grep -q agent "$d/a"
  assert_failure
  assert_file_exists "$OC_STATE_DIR/$(sb_name "$d").env"
}

@test "push makes the sandbox a copy of the host's working tree, deleted files included" {
  local d="$BATS_TEST_TMPDIR/proj"
  project proj a a2
  echo untracked >"$d/u"
  rm "$d/a"
  echo edit >>"$d/a2"
  run oc "$d" push
  assert_success
  assert_equal "$(wt_tree "$d")" "$(wt_tree "$(sb "$d")")"
}

# A host checkout $1 with the openshell config as oc setup leaves it, and its sandbox.
configured() {
  local d="$BATS_TEST_TMPDIR/$1" cfg="$XDG_CONFIG_HOME/openshell"
  git init -q -b main "$d"
  mkdir -p -- "$cfg/profiles" "$cfg/policies" "$cfg/images/opencode" "$OC_STATE_DIR"
  printf 'id: one\n' >"$cfg/profiles/one.yaml"
  printf 'id: two\n' >"$cfg/profiles/two.yaml"
  sha256sum "$cfg"/profiles/*.yaml >"$OC_STATE_DIR/profiles.sha256"
  touch "$OC_TEST_SBOX/$(sb_name "$d")" "$OC_TEST_SBOX/provider-one" "$OC_TEST_SBOX/provider-two"
  echo policy >"$cfg/policies/opencode.yaml"
  echo FROM scratch >"$cfg/images/opencode/Dockerfile"
}

@test "a profile added since oc setup stops oc before the sandbox is recreated" {
  local d="$BATS_TEST_TMPDIR/proj"
  configured proj
  # Added since the setup, without a provider.
  printf 'id: three\n' >"$XDG_CONFIG_HOME/openshell/profiles/three.yaml"
  run oc "$d" rebuild
  assert_failure
  assert_output --partial "run 'oc setup'"
  assert_not_called 'openshell sandbox delete'
}

@test "oc setup's profiles unchanged, a rebuild goes on to create the sandbox" {
  local d="$BATS_TEST_TMPDIR/proj"
  configured proj
  run oc "$d" rebuild
  assert_success
  run grep '^openshell sandbox create' "$MOCK_LOG"
  assert_success
  run grep -F -- "--annotation oc-repo=$(readlink -f -- "$d")" "$MOCK_LOG"
  assert_success
  run grep -q -- '^docker build --no-cache ' "$MOCK_LOG"
  assert_success
}

@test "a long directory name: sandbox name of 18 characters (limit 19); the checkout inside keeps the whole name" {
  local d="$BATS_TEST_TMPDIR/a-very-long-basename" name
  configured a-very-long-basename
  run oc "$d" rebuild
  assert_success
  name="$(sed -n 's/^openshell sandbox create .* --name \([^ ]*\) .*/\1/p' "$MOCK_LOG")"
  assert_equal 18 "${#name}"
  assert_output --partial -- '-> /sandbox/a-very-long-basename'
}

@test "oc ls names each sandbox with its checkout" {
  export MOCK_SANDBOX_LIST='{"sandboxes":[{"name":"a","annotations":{"oc-repo":"/a"}},{"name":"b","annotations":{}}]}'
  run oc "$BATS_TEST_TMPDIR" ls
  assert_success
  assert_line "$(printf 'a\t/a')"
  refute_line --partial 'b'
}

@test "a stale layout marker recreates the sandbox; a matching one keeps it" {
  local d="$BATS_TEST_TMPDIR/proj"
  configured proj
  echo stale >"$OC_TEST_ROOT/.oc-layout"
  run oc "$d" rebuild
  assert_success
  run grep -c '^openshell sandbox delete' "$MOCK_LOG"
  assert_output 1
  run oc "$d" rebuild
  assert_success
  run grep -c '^openshell sandbox delete' "$MOCK_LOG"
  assert_output 1
}

@test "a sandbox with unsynced work is not recreated" {
  local d="$BATS_TEST_TMPDIR/proj"
  configured proj
  printf 'a\n' >"$d/a"
  git -C "$d" add a
  git -C "$d" commit -qm a
  oc "$d" push
  echo agent >>"$(sb "$d")/a"
  run oc "$d" rebuild
  assert_failure
  assert_output --partial 'unsynced work'
  assert_not_called 'openshell sandbox delete'
}

@test "a sandbox that does not start is recreated when it holds no unsynced work" {
  local d="$BATS_TEST_TMPDIR/proj"
  configured proj
  run oc "$d" rebuild
  assert_success
  run grep -c '^openshell sandbox delete' "$MOCK_LOG"
  assert_output 1
  MOCK_SANDBOX_START_FAIL=boom run oc "$d" rebuild
  assert_success
  assert_output --partial 'sandbox does not start: recreating'
  run grep -c '^openshell sandbox delete' "$MOCK_LOG"
  assert_output 2
}

@test "push names the reason when the sandbox cannot be read" {
  local d="$BATS_TEST_TMPDIR/proj"
  project proj a
  MOCK_SANDBOX_GET_FAIL=boom run oc "$d" push
  assert_failure
  assert_output --partial 'cannot read sandbox'
  assert_output --partial boom
}

@test "a shallow clone is refused with the way out" {
  local d="$BATS_TEST_TMPDIR/proj"
  project proj a
  git clone -q --depth 1 "file://$d" "$BATS_TEST_TMPDIR/shallow"
  run oc "$BATS_TEST_TMPDIR/shallow" push
  assert_failure
  assert_output --partial 'shallow clone'
  assert_output --partial 'git fetch --unshallow'
}

@test "a store openspec prints nothing for is skipped with a warning; the project is pushed" {
  local d="$BATS_TEST_TMPDIR/proj"
  project proj a
  mkdir "$d/openspec"
  printf 'store: foo\n' >"$d/openspec/config.yaml"
  MOCK_OPENSPEC_RC=2 run oc "$d" push
  assert_success
  assert_output --partial 'printed nothing'
  assert_file_not_exists "$OC_STATE_DIR/$(sb_name "$d").store-foo.env"
}

@test "a store's checkout that is gone is a warning; the other store is still pulled" {
  local d="$BATS_TEST_TMPDIR/proj" n="$BATS_TEST_TMPDIR"
  project proj a
  git init -q -b main "$n/b"
  printf 'dir=%s/a\n' "$n" >"$OC_STATE_DIR/$(sb_name "$d").store-a.env"
  printf 'dir=%s/b\n' "$n" >"$OC_STATE_DIR/$(sb_name "$d").store-b.env"
  run oc "$d" pull
  assert_failure
  assert_output --partial "its host checkout $n/a is gone"
  assert_file_not_exists "$OC_STATE_DIR/$(sb_name "$d").store-b.env"
}

@test "stop pulls first, then stops" {
  local d="$BATS_TEST_TMPDIR/proj"
  project proj a
  run oc "$d" stop
  assert_success
  # The pull's download comes before the stop.
  run awk '/^openshell sandbox download/{d = NR} /^openshell sandbox stop/{s = NR} END{exit !(d && s && d < s)}' \
    "$MOCK_LOG"
  assert_success
}

@test "a failed pull keeps the sandbox running" {
  local d="$BATS_TEST_TMPDIR/proj"
  project proj a
  printf 'dir=%s/gone\n' "$BATS_TEST_TMPDIR" >"$OC_STATE_DIR/$(sb_name "$d").store-a.env"
  run oc "$d" stop
  assert_failure
  assert_output --partial 'not stopping'
  assert_not_called 'openshell sandbox stop'
}

@test "a work directory others can write to is refused" {
  local d="$BATS_TEST_TMPDIR/proj"
  project proj a
  chmod 777 "$TMPDIR/opencode"
  run oc "$d" pull
  assert_failure
  assert_output --partial 'writable by others'
}
