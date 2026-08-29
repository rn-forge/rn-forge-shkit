# git.sh

Git workflow helpers.

## Overview

Common git operations: branch management, commits, merge, and squash, plus
git_info for inspecting one or many repositories.
All functions log on error and return 1 on failure — callers decide whether to exit.

Notes:
- git_switch uses git checkout internally for compatibility with git < 2.23.
- git_info reports remote and sync state; it is not a wrapper around
'git status' and does not list per-file changes.
- git_merge and git_squash delete the source branch after merging by default;
pass --keep-branch to suppress deletion.
- git_squash uses -D (force-delete) because squash merges do not mark the
source branch as fully merged in git's view.

Dependencies: log.sh
Safe to source multiple times (guarded by _RNF_GIT_LOADED).

## Index

* [git_current_branch](#git_current_branch)
* [git_branch_list](#git_branch_list)
* [git_branch_create](#git_branch_create)
* [git_switch](#git_switch)
* [git_commit](#git_commit)
* [git_merge](#git_merge)
* [git_squash](#git_squash)
* [git_prune](#git_prune)
* [git_info](#git_info)

### git_current_branch

Print the name of the current branch.

#### Exit codes

* **0**: Success.
* **1**: Not in a git repository or HEAD is detached.

### git_branch_list

List local branches, or remote-tracking branches when called with 'remote'.

#### Arguments

* **$1** (string): Optional: pass 'remote' to list remote branches (strips the origin/ prefix).

#### Exit codes

* **0**: Always.

### git_branch_create

Create and check out a new branch. Fails if the branch already exists.

#### Arguments

* **$1** (string): Branch name.

#### Exit codes

* **0**: Branch created and checked out.
* **1**: Branch name missing or branch already exists.

### git_switch

Switch to a branch, creating it if it does not exist.
Uses git checkout for compatibility with git < 2.23 (no git switch).

#### Arguments

* **$1** (string): Branch name.

#### Exit codes

* **0**: Switched to or created the branch.
* **1**: Branch name missing.

### git_commit

Stage all changes and commit with the given message.
A no-op (logged at NOTICE) if the working tree is already clean.

#### Arguments

* **$1** (string): Commit message.

#### Exit codes

* **0**: Committed, or nothing to commit.
* **1**: Message missing or commit failed.

### git_merge

Merge the current branch into TARGET with a merge commit, then delete the source branch.
Pass --keep-branch to skip deletion.

#### Options

* **--keep-branch**

  Skip deleting the source branch after merge.

#### Arguments

* **$1** (string): Merge commit message.
* **$2** (string): Target branch. Default: main.

#### Exit codes

* **0**: Merge completed.
* **1**: Message missing or merge failed.

### git_squash

Squash-merge the current branch into TARGET as a single commit, then delete the source branch.
Uses -D (force-delete) since squash merges do not mark the source as fully merged.
Pass --keep-branch to skip deletion.

#### Options

* **--keep-branch**

  Skip deleting the source branch after merge.

#### Arguments

* **$1** (string): Commit message.
* **$2** (string): Target branch. Default: main.

#### Exit codes

* **0**: Squash completed.
* **1**: Message missing or merge failed.

### git_prune

Prune remote-tracking branches deleted on origin, then delete local
branches whose upstream is gone. Uses 'git branch -d' (safe delete) throughout,
so branches with unmerged commits are skipped rather than destroyed. Never
deletes the current branch.
Pass --all to also delete local branches that have no upstream at all
(never pushed to origin).

#### Arguments

* **$1** (string): Optional '--all' to also clean up local-only branches.

#### Exit codes

* **0**: Success (including when there is nothing to prune).
* **1**: Unknown argument, not in a git repository, or a git command failed.

### git_info

Print a one-line summary of the git repository at DIR: its
directory name, current branch, sync state against its upstream, working-tree
dirty flag, and remote URL. Fetches from the remote first (failures are
ignored, e.g. when offline) so the sync state is current.

This is not a wrapper around 'git status' — it reports where the repository
points and whether it is in sync, not which files changed.

Sync states: up-to-date, 'ahead N', 'behind N', 'diverged +N/-M',
no-upstream, no-commits, detached.

With --list, prints a row for each top-level subdirectory of DIR instead
(recursing into itself once per entry). Subdirectories that are not git
repositories are reported as 'not-a-repo' rather than skipped, so the
listing accounts for everything it looked at.

#### Example

```bash
git_info
# DIRECTORY            BRANCH                   SYNC               DIRTY   REMOTE
# shkit                main                     up-to-date         clean   git@github.com:org/shkit.git
#
git_info --list ~/work
# DIRECTORY            BRANCH                   SYNC               DIRTY   REMOTE
# api                  main                     behind 3           clean   git@github.com:org/api.git
# notes                -                        not-a-repo         -       -
```

#### Options

* **--list**

  Print a row per top-level subdirectory of DIR.

* **--no-header**

  Omit the column header row, for piping to awk/sort.

#### Arguments

* **$1** (string): DIR to inspect, and/or the flags below. DIR default: '.'.

#### Exit codes

* **0**: Success, or --list completed (even if some entries were not repositories).
* **1**: Unknown argument, DIR does not exist, or DIR is not a git repository.

#### Output on stdout

* A header row (unless --no-header) followed by one row per directory.

