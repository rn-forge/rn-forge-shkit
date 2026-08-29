#!/bin/bash
# @file git.sh
# @brief Git workflow helpers.
# @description
#   Common git operations: branch management, commits, merge, and squash, plus
#   git_info for inspecting one or many repositories.
#   All functions log on error and return 1 on failure — callers decide whether to exit.
#
#   Notes:
#   - git_switch uses git checkout internally for compatibility with git < 2.23.
#   - git_info reports remote and sync state; it is not a wrapper around
#     'git status' and does not list per-file changes.
#   - git_merge and git_squash delete the source branch after merging by default;
#     pass --keep-branch to suppress deletion.
#   - git_squash uses -D (force-delete) because squash merges do not mark the
#     source branch as fully merged in git's view.
#
#   Dependencies: log.sh
#   Safe to source multiple times (guarded by _RNF_GIT_LOADED).

# shellcheck shell=bash

[ "${_RNF_GIT_LOADED:-}" = "1" ] && return 0
_RNF_GIT_LOADED=1

# Column layout shared by the git_info header and its rows. The precision on
# each field truncates over-long values (e.g. a long branch name) so columns stay
# aligned; REMOTE is last and runs free.
_RNF_GIT_INFO_FMT='%-20.20s %-24.24s %-18.18s %-7.7s %s\n'

# @description Print the name of the current branch.
# @exitcode 0 Success.
# @exitcode 1 Not in a git repository or HEAD is detached.
git_current_branch() {
  local branch
  branch="$(git rev-parse --abbrev-ref HEAD)" || return 1
  if [ "$branch" = "HEAD" ]; then
    log_error "git_current_branch: HEAD is detached"
    return 1
  fi
  printf '%s\n' "$branch"
}

# @description List local branches, or remote-tracking branches when called with 'remote'.
# @arg $1 string Optional: pass 'remote' to list remote branches (strips the origin/ prefix).
# @exitcode 0 Always.
git_branch_list() {
  if [ "${1:-}" = "remote" ]; then
    git for-each-ref --format="%(refname:short)" refs/remotes/ |
      grep -vx "origin" | sed 's|origin/||'
    return
  fi
  git for-each-ref --format="%(refname:short)" refs/heads/
}

# @description Create and check out a new branch. Fails if the branch already exists.
# @arg $1 string Branch name.
# @exitcode 0 Branch created and checked out.
# @exitcode 1 Branch name missing or branch already exists.
git_branch_create() {
  local branch="$1"
  if [ -z "$branch" ]; then
    log_error "git_branch_create: branch name is required"
    return 1
  fi
  log_info "Creating branch: ${branch}"
  git checkout -b "$branch"
}

# @description Switch to a branch, creating it if it does not exist.
#   Uses git checkout for compatibility with git < 2.23 (no git switch).
# @arg $1 string Branch name.
# @exitcode 0 Switched to or created the branch.
# @exitcode 1 Branch name missing.
git_switch() {
  local branch="$1"
  if [ -z "$branch" ]; then
    log_error "git_switch: branch name is required"
    return 1
  fi
  log_info "Switching to branch: ${branch}"
  git checkout "$branch" 2>/dev/null || git checkout -b "$branch"
}

# @description Stage all changes and commit with the given message.
#   A no-op (logged at NOTICE) if the working tree is already clean.
# @arg $1 string Commit message.
# @exitcode 0 Committed, or nothing to commit.
# @exitcode 1 Message missing or commit failed.
git_commit() {
  local message="$1"
  if [ -z "$message" ]; then
    log_error "git_commit: commit message is required"
    return 1
  fi
  if [ -z "$(git status --porcelain)" ]; then
    log_notice "Nothing to commit: ${message}"
    return 0
  fi
  log_info "Committing: ${message}"
  git add -A && git commit -m "$message"
}

# @description Merge the current branch into TARGET with a merge commit, then delete the source branch.
#   Pass --keep-branch to skip deletion.
#
# @arg $1 string  Merge commit message.
# @arg $2 string  Target branch. Default: main.
# @option --keep-branch Skip deleting the source branch after merge.
#
# @exitcode 0 Merge completed.
# @exitcode 1 Message missing or merge failed.
git_merge() {
  local message="" target="main" keep_branch=0 arg
  for arg in "$@"; do
    case "$arg" in
    --keep-branch) keep_branch=1 ;;
    *) if [ -z "$message" ]; then message="$arg"; else target="$arg"; fi ;;
    esac
  done
  if [ -z "$message" ]; then
    log_error "git_merge: commit message is required"
    return 1
  fi
  local source
  source="$(git_current_branch)" || return 1
  if [ "$source" = "$target" ]; then
    log_error "git_merge: source and target branch are the same ('${source}')"
    return 1
  fi
  log_warning "Merging ${source} into ${target}: ${message}"
  git checkout "$target" && git merge --commit --no-ff -m "$message" "$source" || return 1
  if [ "$keep_branch" = "0" ]; then
    git branch -d "$source" || return 1
  fi
  return 0
}

# @description Squash-merge the current branch into TARGET as a single commit, then delete the source branch.
#   Uses -D (force-delete) since squash merges do not mark the source as fully merged.
#   Pass --keep-branch to skip deletion.
#
# @arg $1 string  Commit message.
# @arg $2 string  Target branch. Default: main.
# @option --keep-branch Skip deleting the source branch after merge.
#
# @exitcode 0 Squash completed.
# @exitcode 1 Message missing or merge failed.
git_squash() {
  local message="" target="main" keep_branch=0 arg
  for arg in "$@"; do
    case "$arg" in
    --keep-branch) keep_branch=1 ;;
    *) if [ -z "$message" ]; then message="$arg"; else target="$arg"; fi ;;
    esac
  done
  if [ -z "$message" ]; then
    log_error "git_squash: commit message is required"
    return 1
  fi
  local source
  source="$(git_current_branch)" || return 1
  if [ "$source" = "$target" ]; then
    log_error "git_squash: source and target branch are the same ('${source}')"
    return 1
  fi
  log_warning "Squashing ${source} into ${target}: ${message}"
  git checkout "$target" && git merge --squash "$source" || return 1
  git commit -m "$message" || return 1
  if [ "$keep_branch" = "0" ]; then
    git branch -D "$source" || return 1
  fi
  return 0
}

# @description Prune remote-tracking branches deleted on origin, then delete local
#   branches whose upstream is gone. Uses 'git branch -d' (safe delete) throughout,
#   so branches with unmerged commits are skipped rather than destroyed. Never
#   deletes the current branch.
#   Pass --all to also delete local branches that have no upstream at all
#   (never pushed to origin).
#
# @arg $1 string  Optional '--all' to also clean up local-only branches.
# @exitcode 0 Success (including when there is nothing to prune).
# @exitcode 1 Unknown argument, not in a git repository, or a git command failed.
git_prune() {
  local all=0 arg
  for arg in "$@"; do
    case "$arg" in
    --all) all=1 ;;
    *)
      log_error "git_prune: unknown argument '${arg}'"
      return 1
      ;;
    esac
  done

  local current
  current="$(git_current_branch)" || return 1

  log_info "Pruning stale remote-tracking branches for origin"
  git remote prune origin || return 1

  local branch upstream track deleted=0
  while IFS=$'\t' read -r branch upstream track; do
    [ "$branch" = "$current" ] && continue
    case "$track" in
    *'[gone]'*) ;;
    *)
      if [ "$all" = "1" ] && [ -z "$upstream" ]; then
        :
      else
        continue
      fi
      ;;
    esac
    if git branch -d "$branch" 2>/dev/null; then
      log_info "Deleted local branch: ${branch}"
      deleted=$((deleted + 1))
    else
      log_warning "Skipped local branch (unmerged or in use): ${branch}"
    fi
  done < <(git for-each-ref --format='%(refname:short)%09%(upstream)%09%(upstream:track)' refs/heads/)

  log_success "Pruned ${deleted} local branch(es)"
}

# @description Print a one-line summary of the git repository at DIR: its
#   directory name, current branch, sync state against its upstream, working-tree
#   dirty flag, and remote URL. Fetches from the remote first (failures are
#   ignored, e.g. when offline) so the sync state is current.
#
#   This is not a wrapper around 'git status' — it reports where the repository
#   points and whether it is in sync, not which files changed.
#
#   Sync states: up-to-date, 'ahead N', 'behind N', 'diverged +N/-M',
#   no-upstream, no-commits, detached.
#
#   With --list, prints a row for each top-level subdirectory of DIR instead
#   (recursing into itself once per entry). Subdirectories that are not git
#   repositories are reported as 'not-a-repo' rather than skipped, so the
#   listing accounts for everything it looked at.
#
# @arg $1 string  DIR to inspect, and/or the flags below. DIR default: '.'.
# @option --list      Print a row per top-level subdirectory of DIR.
# @option --no-header Omit the column header row, for piping to awk/sort.
#
# @example
#   git_info
#   # DIRECTORY            BRANCH                   SYNC               DIRTY   REMOTE
#   # shkit                main                     up-to-date         clean   git@github.com:org/shkit.git
#   #
#   git_info --list ~/work
#   # DIRECTORY            BRANCH                   SYNC               DIRTY   REMOTE
#   # api                  main                     behind 3           clean   git@github.com:org/api.git
#   # notes                -                        not-a-repo         -       -
#
# @stdout A header row (unless --no-header) followed by one row per directory.
# @exitcode 0 Success, or --list completed (even if some entries were not repositories).
# @exitcode 1 Unknown argument, DIR does not exist, or DIR is not a git repository.
git_info() {
  local dir="" list=0 header=1 arg
  for arg in "$@"; do
    case "$arg" in
    --list) list=1 ;;
    --no-header) header=0 ;;
    -*)
      log_error "git_info: unknown argument '${arg}'"
      return 1
      ;;
    *) dir="$arg" ;;
    esac
  done
  dir="${dir:-.}"
  [ "$dir" != "/" ] && dir="${dir%/}"

  if [ ! -d "$dir" ]; then
    log_error "git_info: not a directory: '${dir}'"
    return 1
  fi

  # shellcheck disable=SC2059
  [ "$header" = "1" ] &&
    printf "$_RNF_GIT_INFO_FMT" "DIRECTORY" "BRANCH" "SYNC" "DIRTY" "REMOTE"

  if [ "$list" = "1" ]; then
    local sub
    # find rather than a glob: an unmatched glob is a hard error under zsh.
    while IFS= read -r sub; do
      git_info --no-header "$sub"
    done < <(find "$dir" -mindepth 1 -maxdepth 1 -type d ! -name '.*' | sort)
    return 0
  fi

  # Label the row with the directory's own name, so '.' resolves to something
  # meaningful and a long path does not overflow the column.
  local label
  label="$(cd -P "$dir" && pwd)"
  label="${label##*/}"
  label="${label:-$dir}"

  # A repository root has its own .git (a directory, or a file for worktrees and
  # submodules). Plain subdirectories of a repo are deliberately not counted.
  if [ ! -e "$dir/.git" ]; then
    # shellcheck disable=SC2059
    printf "$_RNF_GIT_INFO_FMT" "$label" "-" "not-a-repo" "-" "-"
    return 1
  fi

  local remote_name remote head_line branch upstream bracket ahead behind sync dirty

  remote_name="$(git -C "$dir" remote | head -n1)"
  if [ -n "$remote_name" ]; then
    git -C "$dir" fetch -q "$remote_name" 2>/dev/null
    remote="$(git -C "$dir" remote get-url "$remote_name" 2>/dev/null)"
  else
    remote="(none)"
  fi

  head_line="$(git -C "$dir" status --porcelain=v1 -b | head -n1)"
  head_line="${head_line#\#\# }"

  sync="up-to-date"
  case "$head_line" in
  *'(no branch)'*)
    branch="HEAD"
    sync="detached"
    ;;
  'No commits yet on '*)
    branch="${head_line#No commits yet on }"
    sync="no-commits"
    ;;
  *'...'*)
    branch="${head_line%%...*}"
    upstream="${head_line#*...}"
    case "$upstream" in
    *' ['*)
      bracket="${upstream#*[}"
      bracket="${bracket%]}"
      ahead="$(printf '%s' "$bracket" | sed -n 's/.*ahead \([0-9]*\).*/\1/p')"
      behind="$(printf '%s' "$bracket" | sed -n 's/.*behind \([0-9]*\).*/\1/p')"
      if [ -n "$ahead" ] && [ -n "$behind" ]; then
        sync="diverged +${ahead}/-${behind}"
      elif [ -n "$ahead" ]; then
        sync="ahead ${ahead}"
      elif [ -n "$behind" ]; then
        sync="behind ${behind}"
      fi
      ;;
    esac
    ;;
  *)
    branch="$head_line"
    sync="no-upstream"
    ;;
  esac

  dirty="clean"
  [ -n "$(git -C "$dir" status --porcelain)" ] && dirty="dirty"

  # shellcheck disable=SC2059
  printf "$_RNF_GIT_INFO_FMT" "$label" "$branch" "$sync" "$dirty" "$remote"
}
