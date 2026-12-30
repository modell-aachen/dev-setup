# QwikiContrib reads REPOS_DIRECTORY (the parent of its clone) and sets no default.
# A value from the environment or a personal drop-in wins.
if [ -z "${REPOS_DIRECTORY:-}" ]; then
  REPOS_DIRECTORY="$HOME/qwiki-repos"
  export REPOS_DIRECTORY
fi
