#!/bin/bash
# Managed by the orgavision.dev company repo. Clones a repo of the GitLab group
# orgavision to ~/dev/<path>/source, or pulls it when it is on main or master,
# like stuff/project.sh of the old setup. The repo's .orgavision.dev script is
# not run: repos keep their setup in their own devbox.json.
# Usage: project.sh <path>, for example project.sh core/backend-team/backend
set -euo pipefail

usage() { echo "Usage: project.sh <path>, for example project.sh core/backend-team/backend" >&2; exit 1; }

[ "$#" -eq 1 ] || usage
path="${1%/}"
# No absolute path, no segment starting with a dot (.., .git).
case "/$path/" in //* | */.*) usage ;; esac

REPO_DIR="$HOME/dev/$path/source"
URL="git@gitlab.com:orgavision/$path"

if [ -d "$REPO_DIR" ] && [ ! -e "$REPO_DIR/.git" ]; then
  # Not a clone: move it out of the way.
  mv "$REPO_DIR" "$REPO_DIR-$(mktemp -u XXXXX)"
fi
if [ ! -e "$REPO_DIR/.git" ]; then
  echo "Cloning $URL to $REPO_DIR"
  # Only the parent: a failed clone must not leave an empty target that the teams clone step skips.
  mkdir -p "$(dirname "$REPO_DIR")"
  git clone "$URL" "$REPO_DIR"
else
  # A variable first: errexit ignores a failing command substitution inside a case word.
  branch="$(git -C "$REPO_DIR" rev-parse --abbrev-ref HEAD)" || { echo "project.sh: cannot read the branch of $REPO_DIR" >&2; exit 1; }
  case "$branch" in
    main | master) echo "Pulling $REPO_DIR"; git -C "$REPO_DIR" pull ;;
  esac
fi

# IDEs show the last path segment as the project name, not "source". A repo can
# commit .idea or .idea/.name as a symlink: never write through it.
if [ -L "$REPO_DIR/.idea" ] || [ -L "$REPO_DIR/.idea/.name" ]; then
  echo "project.sh: $REPO_DIR/.idea or .idea/.name is a symlink, .idea/.name not written" >&2
else
  mkdir -p "$REPO_DIR/.idea"
  printf '%s\n' "${path##*/}" > "$REPO_DIR/.idea/.name"
fi
