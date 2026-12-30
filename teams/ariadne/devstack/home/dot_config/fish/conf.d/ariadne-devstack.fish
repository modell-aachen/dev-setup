# QwikiContrib reads REPOS_DIRECTORY (the parent of its clone) and sets no default.
# A value from the environment or a personal drop-in wins.
set -q REPOS_DIRECTORY; or set -gx REPOS_DIRECTORY $HOME/qwiki-repos
