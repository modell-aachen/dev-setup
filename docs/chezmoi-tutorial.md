# Working with chezmoi

chezmoi writes your dotfiles from this repo and, if you set one, from your
personal repo. This page covers the commands you need day to day. Everything
else is in the [chezmoi documentation](https://www.chezmoi.io/), in particular
[daily operations](https://www.chezmoi.io/user-guide/daily-operations/).

## Stay up to date

```bash
chezmoi update
```

1. `chezmoi update` pulls this repo and then runs `chezmoi apply`.
2. The same run pulls your personal repo, applies it and installs changed tool
   lists.
3. `chezmoi apply` alone does not pull this repo. It still pulls your
   personal repo.
4. Neither upgrades the installed tools, since the Devbox lock pins their
   versions. `chezmoi setup update` upgrades them: `brew upgrade` on macOS,
   `sudo apt-get upgrade` on Linux, then `devbox global update`. Claude Code
   updates itself.
5. `chezmoi setup teams` changes the team selection. It asks the team
   question again, keeps your name, email and repo URL, then applies.

To review the changes before they land:

```bash
chezmoi git pull -- --ff-only   # fetch this repo, apply nothing
chezmoi diff                    # show what apply would change
chezmoi apply
```

## Files changed by other tools

Some tools write into files that chezmoi manages. `git config --global` and
`git lfs install` write to `~/.gitconfig`. Installers often append lines to
`~/.zshenv`.

### Find them

```bash
chezmoi status
```

The first column shows changes since chezmoi last wrote the file. The second
column shows what `chezmoi apply` will do.

| Line | Meaning |
|---|---|
| `MM .gitconfig` | Another tool changed the file. `chezmoi apply` would overwrite that change. |
| ` M .gitconfig` | Only this repo changed. `chezmoi apply` updates the file. |
| ` R apply-personal.sh` | A script runs on the next apply. Three `run_after` scripts run on every apply. |

`chezmoi diff ~/.gitconfig` shows the change. Lines starting with `-` are what
apply removes, so they are the other tool's lines. `chezmoi verify` exits 1
when any managed file differs.

`chezmoi apply` stops at a changed file and asks
`.gitconfig has changed since chezmoi last wrote it?`. It offers to show the
diff, to overwrite or to skip. Without a terminal, the apply fails at that
file.

`chezmoi status` only covers this repo. For the files of your personal repo:

```bash
chezmoi status --source ~/.local/share/orgavision-dev/personal \
  --persistent-state ~/.config/chezmoi/chezmoistate-personal.boltdb
```

`devbox global add` causes no conflict. chezmoi merges the company packages
into the existing `~/.local/share/devbox/global/default/devbox.json` and keeps
yours.

### Decide what happens to the change

```mermaid
flowchart TD
  A[chezmoi status shows MM] --> B[chezmoi diff the file]
  B --> C{Who needs the change?}
  C -->|nobody| D[chezmoi apply --force the file]
  C -->|only you| E[move it to your personal repo, then apply --force]
  C -->|every developer| F[change this repo, open an MR]
```

1. Nobody needs it: `chezmoi apply --force ~/.gitconfig` restores the managed
   version.
2. Only you need it: move the setting into a file your personal repo manages,
   then restore the managed file with `chezmoi apply --force`. See
   [customizing.md](customizing.md).

   | Managed file | Your file |
   |---|---|
   | `~/.gitconfig` | `~/.config/git/config`, git reads both ([Git settings](customizing.md#git-settings)) |
   | `~/.ssh/config` | `~/.ssh/config.d/<name>`, included first ([SSH hosts](customizing.md#ssh-hosts)) |
   | `~/.zshenv` | `~/.zshrc` ([Shell config](customizing.md#shell-config)) |
   | `~/.config/fish/conf.d/00-orgavision-path.fish` | your own file in `~/.config/fish/conf.d/` |

3. Every developer needs it: change the source in this repo and open an MR.
   `chezmoi cd` opens a shell in the source directory. See
   [contributing.md](contributing.md).

Skip keeps the change on your machine, but every later apply asks again.

## Other commands

1. `chezmoi setup ssh`: repeats the SSH setup for GitLab and GitHub.
2. `chezmoi personal init <dir>`: creates a new personal repo, see
   [customizing.md](customizing.md).
3. `chezmoi managed`: lists the files from this repo.
4. `chezmoi doctor`: checks the chezmoi installation.
