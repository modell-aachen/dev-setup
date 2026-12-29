# Ariadne DevStack

Team id `ariadne-devstack`. Hidden technical team for the QwikiContrib cluster work.

## Repos

1. `modell-aachen/QwikiContrib` from GitHub over SSH to `~/qwiki-repos/QwikiContrib`.
   The GitHub account of the key from `chezmoi setup ssh` needs access to modell-aachen.

## Devbox packages

1. kubectl, helm, kubie, sops and yq.
2. k3d on Linux only. On macOS, `orb start k8s` creates the cluster.

## Drop-ins

1. `.config/shell/conf.d/ariadne-devstack.sh` and
   `.config/fish/conf.d/ariadne-devstack.fish` export
   `REPOS_DIRECTORY=$HOME/qwiki-repos`, the parent of the clone. QwikiContrib
   reads it and sets no default. A value you set yourself is kept.
