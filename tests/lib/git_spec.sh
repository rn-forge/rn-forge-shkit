#!/bin/bash
# shellcheck shell=bash

Describe 'git.sh'
Include src/lib/console.sh
Include src/lib/log.sh
Include src/lib/git.sh

# Create a fresh isolated git repo before each example.
setup() {
  REPO_DIR="$(mktemp -d)"
  export REPO_DIR
  git -C "$REPO_DIR" init -q
  git -C "$REPO_DIR" config user.email "test@test.com"
  git -C "$REPO_DIR" config user.name "Test User"
  printf 'hello\n' >"$REPO_DIR/file.txt"
  git -C "$REPO_DIR" add .
  git -C "$REPO_DIR" commit -qm "initial commit"
  # Detect the default branch name (master on older git, main on newer).
  REPO_MAIN_BRANCH="$(git -C "$REPO_DIR" rev-parse --abbrev-ref HEAD)"
  export REPO_MAIN_BRANCH
  cd "$REPO_DIR"
}

teardown() {
  cd /tmp
  rm -rf "$REPO_DIR"
}

Before 'setup'
After 'teardown'

Describe 'git_current_branch'
It 'returns the name of the current branch'
When call git_current_branch
The output should not equal ''
The status should equal 0
End

It 'reflects the branch after a checkout'
git checkout -qb feature-x
When call git_current_branch
The output should equal 'feature-x'
End
End

Describe 'git_branch_list'
It 'lists local branches'
When call git_branch_list
The output should not equal ''
End

It 'includes a manually created branch'
git checkout -qb my-branch
git checkout -q "$REPO_MAIN_BRANCH"
When call git_branch_list
The output should include 'my-branch'
End
End

Describe 'git_branch_create'
It 'creates a new branch and checks it out'
When call git_branch_create 'new-feature'
The status should equal 0
The error should include 'new-feature'
End

It 'fails if the branch already exists'
git checkout -qb existing-branch
git checkout -q "$REPO_MAIN_BRANCH"
When run git_branch_create 'existing-branch'
The status should not equal 0
The error should include 'existing-branch'
End

It 'requires a branch name'
When run git_branch_create ''
The status should equal 1
The error should include 'branch name is required'
End
End

Describe 'git_switch'
It 'switches to an existing branch'
git checkout -qb target-branch
git checkout -q "$REPO_MAIN_BRANCH"
When call git_switch 'target-branch'
The status should equal 0
The error should include 'target-branch'
End

It 'creates the branch if it does not exist'
When call git_switch 'brand-new-branch'
The status should equal 0
The error should include 'brand-new-branch'
End

It 'requires a branch name'
When run git_switch ''
The status should equal 1
The error should include 'branch name is required'
End
End

Describe 'git_commit'
It 'commits all changes with the given message'
printf 'change\n' >>"$REPO_DIR/file.txt"
When call git_commit 'my commit message'
The status should equal 0
The error should include 'Committing'
The output should include 'my commit message'
End

It 'is a no-op when the working tree is clean'
When call git_commit 'nothing to commit'
The status should equal 0
The error should include 'Nothing to commit'
End

It 'stages and commits untracked files'
printf 'new\n' >"$REPO_DIR/new_file.txt"
When call git_commit 'add new file'
The status should equal 0
The error should include 'add new file'
The output should include 'add new file'
End

It 'requires a commit message'
When run git_commit ''
The status should equal 1
The error should include 'commit message is required'
End
End

Describe 'git_merge'
# Set up a feature branch with commits, stay on it so git_merge can detect it.
setup_merge() {
  git checkout -qb feature-branch
  printf 'feature work\n' >>"$REPO_DIR/file.txt"
  git add .
  git commit -qm "feature commit"
}

Before 'setup_merge'

It 'merges the feature branch into the target'
When call git_merge 'Merge feature' "$REPO_MAIN_BRANCH"
The status should equal 0
The error should include 'Merging'
The output should include 'file changed'
End

It 'deletes the source branch by default'
git_merge 'Merge feature' "$REPO_MAIN_BRANCH" >/dev/null 2>&1
When call git_branch_list
The output should not include 'feature-branch'
End

It 'keeps the source branch with --keep-branch'
git_merge 'Merge feature' "$REPO_MAIN_BRANCH" --keep-branch >/dev/null 2>&1
When call git_branch_list
The output should include 'feature-branch'
End

It 'requires a commit message'
When run git_merge ''
The status should equal 1
The error should include 'commit message is required'
End

It 'fails when source and target are the same branch'
git checkout -q "$REPO_MAIN_BRANCH"
When call git_merge 'msg' "$REPO_MAIN_BRANCH"
The status should equal 1
The error should include 'same'
End

It 'fails from a detached HEAD'
git checkout -q --detach HEAD
When call git_merge 'msg' "$REPO_MAIN_BRANCH"
The status should equal 1
The error should not equal ''
End
End

Describe 'git_squash'
# Set up a feature branch with commits, stay on it so git_squash can detect it.
setup_squash() {
  git checkout -qb squash-branch
  printf 'squash work\n' >>"$REPO_DIR/file.txt"
  git add .
  git commit -qm "squash commit"
}

Before 'setup_squash'

It 'squash-merges the branch into the target'
When call git_squash 'Squash feature' "$REPO_MAIN_BRANCH"
The status should equal 0
The error should include 'Squashing'
The output should include 'Squash feature'
End

It 'force-deletes the source branch by default'
git_squash 'Squash feature' "$REPO_MAIN_BRANCH" >/dev/null 2>&1
When call git_branch_list
The output should not include 'squash-branch'
End

It 'keeps the source branch with --keep-branch'
git_squash 'Squash feature' "$REPO_MAIN_BRANCH" --keep-branch >/dev/null 2>&1
When call git_branch_list
The output should include 'squash-branch'
End

It 'requires a commit message'
When run git_squash ''
The status should equal 1
The error should include 'commit message is required'
End

It 'fails when source and target are the same branch'
git checkout -q "$REPO_MAIN_BRANCH"
When call git_squash 'msg' "$REPO_MAIN_BRANCH"
The status should equal 1
The error should include 'same'
End

It 'fails from a detached HEAD'
git checkout -q --detach HEAD
When call git_squash 'msg' "$REPO_MAIN_BRANCH"
The status should equal 1
The error should not equal ''
End
End

Describe 'git_prune'
# Set up a bare "remote" and clone it, so branches can have real upstreams
# that later get deleted from the remote.
setup_prune() {
  REMOTE_DIR="$(mktemp -d)"
  git init -q --bare "$REMOTE_DIR"
  git -C "$REPO_DIR" remote add origin "$REMOTE_DIR"
  git -C "$REPO_DIR" push -q origin "$REPO_MAIN_BRANCH"

  git -C "$REPO_DIR" checkout -qb gone-branch
  git -C "$REPO_DIR" push -q -u origin gone-branch
  git -C "$REPO_DIR" checkout -q "$REPO_MAIN_BRANCH"
  git -C "$REPO_DIR" push -q origin --delete gone-branch

  git -C "$REPO_DIR" checkout -qb tracked-branch
  git -C "$REPO_DIR" push -q -u origin tracked-branch
  git -C "$REPO_DIR" checkout -q "$REPO_MAIN_BRANCH"

  git -C "$REPO_DIR" checkout -qb local-only-branch
  git -C "$REPO_DIR" checkout -q "$REPO_MAIN_BRANCH"
}

teardown_prune() {
  rm -rf "$REMOTE_DIR"
}

Before 'setup_prune'
After 'teardown_prune'

It 'deletes local branches whose remote counterpart is gone'
When call git_prune
The status should equal 0
The error should include 'Deleted local branch: gone-branch'
The output should include 'Deleted branch gone-branch'
End

It 'keeps branches that still track an existing remote branch'
git_prune >/dev/null 2>&1
When call git_branch_list
The output should include 'tracked-branch'
End

It 'does not touch local-only branches by default'
git_prune >/dev/null 2>&1
When call git_branch_list
The output should include 'local-only-branch'
End

It 'removes local-only branches with --all'
When call git_prune --all
The error should include 'Deleted local branch: local-only-branch'
The output should include 'Deleted branch local-only-branch'
End

It 'still keeps tracked branches with --all'
git_prune --all >/dev/null 2>&1
When call git_branch_list
The output should include 'tracked-branch'
End

It 'never deletes the current branch'
git -C "$REPO_DIR" checkout -q local-only-branch
git_prune --all >/dev/null 2>&1
When call git_branch_list
The output should include 'local-only-branch'
End

It 'rejects unknown arguments'
When run git_prune '--bogus'
The status should equal 1
The error should include 'unknown argument'
End
End

Describe 'git_info'
It 'prints the header and a row for the current repository'
When call git_info
The output should include 'DIRECTORY'
The output should include 'BRANCH'
The output should include 'SYNC'
The output should include 'DIRTY'
The output should include 'REMOTE'
The line 2 of output should include "$REPO_MAIN_BRANCH"
The line 2 of output should include 'no-upstream'
The line 2 of output should include 'clean'
The line 2 of output should include '(none)'
The status should equal 0
End

It 'labels the row with the repository directory name'
When call git_info
The line 2 of output should include "$(basename "$REPO_DIR")"
End

It 'defaults to the current directory when no DIR is given'
cd /
When call git_info "$REPO_DIR"
The line 2 of output should include "$REPO_MAIN_BRANCH"
The status should equal 0
End

It 'omits the header with --no-header'
When call git_info --no-header
The output should not include 'DIRECTORY'
The line 1 of output should include "$REPO_MAIN_BRANCH"
End

It 'reports a dirty working tree'
printf 'change\n' >>"$REPO_DIR/file.txt"
When call git_info
The line 2 of output should include 'dirty'
End

It 'reports the remote url when one is configured'
git remote add origin 'https://example.com/repo.git'
When call git_info
The line 2 of output should include 'https://example.com/repo.git'
End

It 'reports a detached HEAD'
git checkout -q --detach HEAD
When call git_info
The line 2 of output should include 'detached'
End

It 'reports a directory that is not a git repository'
mkdir -p "$REPO_DIR/plain"
When call git_info "$REPO_DIR/plain"
The line 2 of output should include 'not-a-repo'
The status should equal 1
End

It 'does not treat a subdirectory of a repository as a repository'
mkdir -p "$REPO_DIR/nested"
When call git_info "$REPO_DIR/nested"
The line 2 of output should include 'not-a-repo'
The status should equal 1
End

It 'fails when DIR does not exist'
When run git_info "$REPO_DIR/missing"
The status should equal 1
The error should include 'not a directory'
End

It 'rejects unknown arguments'
When run git_info '--bogus'
The status should equal 1
The error should include 'unknown argument'
End

Describe '--list'
setup_list() {
  mkdir -p "$REPO_DIR/sub-a" "$REPO_DIR/sub-b" "$REPO_DIR/plain-dir"
  git init -q "$REPO_DIR/sub-a"
  git -C "$REPO_DIR/sub-a" config user.email "test@test.com"
  git -C "$REPO_DIR/sub-a" config user.name "Test User"
  git init -q "$REPO_DIR/sub-b"
  git -C "$REPO_DIR/sub-b" config user.email "test@test.com"
  git -C "$REPO_DIR/sub-b" config user.name "Test User"
}
Before 'setup_list'

It 'prints one row per top-level subdirectory'
When call git_info --list
The output should include 'sub-a'
The output should include 'sub-b'
The status should equal 0
End

It 'reports non-repository subdirectories rather than skipping them'
When call git_info --list
The output should include 'plain-dir'
The output should include 'not-a-repo'
End

It 'prints the header exactly once'
When call git_info --list
The line 1 of output should include 'DIRECTORY'
The line 2 of output should not include 'DIRECTORY'
The line 3 of output should not include 'DIRECTORY'
End

It 'lists subdirectories of an explicit DIR'
cd /
When call git_info --list "$REPO_DIR"
The output should include 'sub-a'
The output should include 'sub-b'
The status should equal 0
End

It 'succeeds with only a header when there are no subdirectories'
rm -rf "$REPO_DIR/sub-a" "$REPO_DIR/sub-b" "$REPO_DIR/plain-dir"
When call git_info --list
The line 1 of output should include 'DIRECTORY'
The status should equal 0
End
End
End
End
