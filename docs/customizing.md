# Your personal repo

Your personal repo is a git repo with your own CLI tools, Mac apps and
dotfiles. `chezmoi apply` applies it on top of the company setup, on every
machine where you register it. Changes that every colleague needs go to the
company repo instead, see [contributing.md](contributing.md).

More on chezmoi itself is in the [chezmoi documentation](https://www.chezmoi.io/),
in particular [source state attributes](https://www.chezmoi.io/reference/source-state-attributes/)
(file name prefixes), [templating](https://www.chezmoi.io/user-guide/templating/)
and [scripts](https://www.chezmoi.io/user-guide/use-scripts-to-perform-actions/).

## Create your personal repo

```bash
chezmoi personal init ~/dev/private/dotfiles-personal
```

1. The directory may be missing or empty. A directory with content stops the
   command with exit 1, and nothing is written.
2. The command writes the skeleton from [Layout](#layout), runs
   `git init -b main` and makes one commit, `Personal dotfiles skeleton`.
3. It does not change `~/.config/chezmoi/chezmoi.toml`. It does not run
   `chezmoi apply` and does not push.
4. `chezmoi-personal init <dir>` is the same command. For `chezmoi personal`,
   chezmoi runs `~/.local/bin/chezmoi-personal`.

The command prints:

```
Created personal repo skeleton: /Users/<you>/dev/private/dotfiles-personal

Next steps:
1. Set personal_repo_url = "/Users/<you>/dev/private/dotfiles-personal" in ~/.config/chezmoi/chezmoi.toml (under [data]).
2. Run: chezmoi apply
See docs/customizing.md in the company repo.
```

[Apply your changes](#apply-your-changes) covers both steps.

## Layout

The skeleton has 4 entries:

| Path | Content | Purpose |
|---|---|---|
| `.chezmoiroot` | `home` | chezmoi reads your dotfiles from `home/`. Without this file, `chezmoi apply` skips your dotfiles and installs only the tool lists. |
| `home/` | `.keep` (empty) | Your dotfiles, in chezmoi source names. `.keep` keeps the empty directory in git. chezmoi ignores it. |
| `personal-packages.json` | `{"packages": []}` | Devbox CLI tools, macOS and Linux. |
| `Brewfile.personal` | a comment header | Homebrew formulae and casks. Created on macOS only. |

File names in `home/` follow chezmoi's source naming. Prefixes combine in this
order: `modify_`, `private_`, `executable_`, `dot_`.

| Source name in `home/` | Target | Effect |
|---|---|---|
| `dot_zshrc` | `~/.zshrc` | `dot_` becomes a leading `.` |
| `private_dot_ssh/private_config.d/` | `~/.ssh/config.d/` | `private_` sets mode 0600 on files, 0700 on directories |
| `dot_local/bin/executable_ports` | `~/.local/bin/ports` | `executable_` sets mode 0755. It goes on the file name. |
| `dot_zprofile.tmpl` | `~/.zprofile` | `.tmpl` renders the file as a Go template |
| `dot_docker/modify_private_config.json` | `~/.docker/config.json` | `modify_` builds the new content from the current file |
| `run_once_after_<name>.sh.tmpl` | none | runs after the files are written, once for each content it ever had |
| `run_onchange_after_<name>.sh.tmpl` | none | runs after the files are written, again whenever its content changes |

`chezmoi apply` reads your repo from a clone at
`~/.local/share/orgavision-dev/personal`. You edit and commit in your working
copy, for example `~/dev/private/dotfiles-personal`. The clone receives only
commits on `main`.

One `chezmoi apply` handles both repos in this order:

```mermaid
sequenceDiagram
    actor U as You
    participant C as chezmoi apply
    participant K as Clone in ~/.local/share/orgavision-dev/personal
    participant S as run_after_00-ssh-access
    participant A as run_after_apply-personal
    participant T as run_after_install-personal-tools
    participant H as Home directory
    U->>C: chezmoi apply
    C->>H: company targets
    C->>S: run_after_00-ssh-access (chezmoi setup ssh --if-needed)
    C->>A: next run_after script
    A->>K: git clone personal_repo_url (first apply only, a failure prints a NOTE)
    A->>K: git pull --ff-only (a failure prints a NOTE)
    A->>A: overlap check, company targets vs personal targets
    alt a target is in both repos
        A-->>U: ERROR, the apply stops
    else no overlap
        A->>H: personal targets (state in chezmoistate-personal.boltdb)
    end
    C->>T: next run_after script
    T->>T: hash personal-packages.json and Brewfile.personal
    opt hash differs from personal-tools.sha256
        T->>H: devbox global add, brew bundle install, save hash
    end
```

## Use cases

### A CLI tool

Source: `personal-packages.json`

```json
{
  "packages": ["neovim@latest", "fzf@latest"]
}
```

`chezmoi apply` runs `devbox global add` for each package, on macOS and Linux.
Find package names with `devbox search <name>` or on
[nixhub.io](https://www.nixhub.io).

### A Mac app

Source: `Brewfile.personal`

```ruby
cask "raycast"
cask "iterm2"
```

`chezmoi apply` runs `brew bundle install` with this file on macOS. Linux
ignores the file.

### Shell config

Sources:

1. zsh: `home/dot_zshrc`. The company `~/.zshenv` runs before it and puts
   Homebrew, `~/.local/bin` and the Devbox tools on `PATH`.
2. bash: `home/dot_bashrc`. It replaces the company block in `~/.bashrc`, so
   add `export PATH="$HOME/.local/bin:$PATH"` and
   `eval "$(devbox global shellenv --init-hook)"` to it.
3. fish: `home/dot_config/fish/config.fish`.
4. fish functions: `home/dot_config/fish/functions/<name>.fish`, one function
   per file.
5. fish startup snippets: `home/dot_config/fish/conf.d/<name>.fish`. fish runs
   them in name order. The company file `00-orgavision-path.fish` sets `PATH`,
   and `10-orgavision-git.fish` defines a `git` function. Pick a name that
   sorts after `10-`, for example `20-starship.fish`, so both run before yours.
6. Never name the directory `exact_conf.d`. chezmoi would delete the 2 company
   files in it on every apply.

```fish
# home/dot_config/fish/functions/glog.fish
function glog
    git log --graph --oneline --decorate $argv
end
```

```fish
# home/dot_config/fish/conf.d/20-starship.fish
starship init fish | source
```

Every new fish shell has `glog` and the starship prompt.

### Git settings

Source: `home/dot_config/git/config` (target `~/.config/git/config`)

```ini
[pull]
    rebase = true
[alias]
    st = status -sb
```

git reads this file before `~/.gitconfig`. The company owns `~/.gitconfig`
(`user.name`, `user.email`, `init.defaultBranch`, `filter.lfs`). When both
files set the same key, the value in `~/.gitconfig` wins. A global ignore list
goes in `home/dot_config/git/ignore`, which git reads as `~/.config/git/ignore`.

### SSH hosts

Source: `home/private_dot_ssh/private_config.d/private_hosts` (target
`~/.ssh/config.d/hosts`, mode 0600)

```
Host github.com
    IdentityFile ~/.ssh/github.pub
    IdentitiesOnly yes

Host build
    HostName build.example.com
    User deploy
```

The company `~/.ssh/config` starts with `Include ~/.ssh/config.d/*`, above its
`Host *` block. ssh keeps the first value it reads for each option, so your
values win over the company defaults. `IdentityFile` with a public key plus
`IdentitiesOnly yes` makes the 1Password agent offer only that key. Store the
public key as `home/private_dot_ssh/github.pub`.

### Own script

Source: `home/dot_local/bin/executable_<name>` (target `~/.local/bin/<name>`,
mode 0755)

```sh
#!/bin/sh
# home/dot_local/bin/executable_ports: list listening TCP ports
exec lsof -nP -iTCP -sTCP:LISTEN
```

The company puts `~/.local/bin` on `PATH` for bash, zsh and fish, so `ports`
runs in every shell. A name the company already uses in `~/.local/bin` fails
the overlap check.

### Template

Source: any file in `home/` with the suffix `.tmpl`, for example
`home/dot_zprofile.tmpl` (target `~/.zprofile`)

```
export EDITOR=nvim
{{ if eq .chezmoi.os "darwin" -}}
eval "$(/opt/homebrew/bin/brew shellenv)"
{{ end -}}
```

On macOS, `~/.zprofile` also puts Homebrew on `PATH`. On Linux it holds only
the `EDITOR` line. `{{ .firstname }}`, `{{ .lastname }}` and `{{ .email }}`
render the values under `[data]` in `~/.config/chezmoi/chezmoi.toml`. A
template that renders empty deletes its target file.

### Setup script

Source: `home/run_onchange_after_<name>.sh.tmpl`

```
{{ if eq .chezmoi.os "darwin" -}}
#!/bin/bash
set -eo pipefail
defaults write -g KeyRepeat -int 2
defaults write -g InitialKeyRepeat -int 15
{{ end -}}
```

1. `after_` runs the script after your files are written.
2. `run_onchange_` runs it again when its rendered content changes.
   `run_once_` runs each content only once, so a revert to an old version
   does not run it again.
3. On Linux this script renders empty, and chezmoi skips empty scripts.
4. To rerun the script when another file changes, put that file's hash in a
   comment: `# {{ include "dot_config/fish/fish_plugins" | sha256sum }}`. The
   path is relative to `home/`.
5. chezmoi records the runs in `~/.config/chezmoi/chezmoistate-personal.boltdb`.

### Merge into a file another tool owns

Source: `home/dot_docker/modify_private_config.json` (target
`~/.docker/config.json`)

```
{{- /* chezmoi:modify-template */ -}}
{{- $d := dict -}}
{{- if .chezmoi.stdin | trim -}}{{- $d = .chezmoi.stdin | fromJson -}}{{- end -}}
{{- $dir := "/opt/homebrew/lib/docker/cli-plugins" -}}
{{- $dirs := get $d "cliPluginsExtraDirs" | default list -}}
{{- if not (has $dir $dirs) -}}{{- $dirs = append $dirs $dir -}}{{- end -}}
{{- $_ := set $d "cliPluginsExtraDirs" $dirs -}}
{{- $d | toPrettyJson -}}
```

chezmoi passes the current file as `.chezmoi.stdin` and writes the template
output back. This template adds one entry to `cliPluginsExtraDirs`. Keys that
Docker writes, such as `auths` and `credsStore`, stay. Invalid JSON makes
`chezmoi apply` fail at this file and leaves it unchanged.

### Take over an existing file

```bash
chezmoi add --source ~/dev/private/dotfiles-personal \
  --persistent-state ~/.config/chezmoi/chezmoistate-personal.boltdb \
  ~/.config/starship.toml
```

The command copies the file to `home/dot_config/starship.toml` in your working
copy. Commit it, then run `chezmoi apply`. Without `--source`, `chezmoi add`
writes into the company repo's clone.

## Apply your changes

### First time

Set `personal_repo_url` under `[data]` in `~/.config/chezmoi/chezmoi.toml`:

```toml
[data]
    personal_repo_url = "/Users/<you>/dev/private/dotfiles-personal"
```

1. Use the absolute path. git does not expand `~`.
2. After a push, the GitLab SSH URL works too, for example
   `git@gitlab.com:<you>/dotfiles-personal.git`.
3. Run `chezmoi apply`. It clones the repo to
   `~/.local/share/orgavision-dev/personal` and applies it.
4. With a `git@` URL, the clone runs after the SSH setup. A failed clone
   prints a NOTE. The next `chezmoi apply` tries again.

### Everyday

1. Edit and commit on `main` in your working copy.
2. Run `chezmoi apply`. It runs `git pull --ff-only` in the clone, then
   applies. A repo with `.chezmoiroot` is pulled by `run_after_apply-personal`.
   A tools-only repo (no `.chezmoiroot`) is pulled by
   `run_after_install-personal-tools`.

Uncommitted changes and other branches do not reach the clone. Never edit or
commit in the clone. A diverged clone fails the pull, and `chezmoi apply`
prints `NOTE: personal repo pull failed (offline?)` and uses the last pulled
state. The same note appears when you are offline.

Preview the changes before you commit:

```bash
chezmoi diff --source ~/dev/private/dotfiles-personal \
  --persistent-state ~/.config/chezmoi/chezmoistate-personal.boltdb \
  --exclude scripts
```

The diff compares your working copy, uncommitted changes included, with your
home directory. `--exclude scripts` leaves out the run scripts.

### Tool lists

Changes to `personal-packages.json` and `Brewfile.personal` install in the
same `chezmoi apply`:

1. `run_after_install-personal-tools` hashes both files (`Brewfile.personal`
   on macOS only).
2. It compares the hash with
   `~/.local/state/orgavision-dev/personal-tools.sha256`
   (`$XDG_STATE_HOME/orgavision-dev/personal-tools.sha256` when set). With the
   same hash it calls neither `devbox` nor `brew`.
3. With a new hash it runs `devbox global add` per package, then
   `brew bundle install` on macOS. It saves the hash only when both succeed, so
   a failure retries on the next apply.
4. Delete `personal-tools.sha256` to force a reinstall.
5. Removing an entry uninstalls nothing. Run `devbox global rm <package>` or
   `brew uninstall <name>` yourself.

### Rules

1. A target in both repos stops the apply with this error and the list of
   targets: `ERROR: the personal repo manages targets owned by the company repo or a selected team:`.
   `chezmoi managed --include files,symlinks` lists the company targets, for
   example `.gitconfig`, `.ssh/config` and `.zshenv`.
2. Deleting a file from `home/` leaves the applied file in your home
   directory. Delete it by hand, or list it in `home/.chezmoiremove`.
3. `.chezmoiremove` must not list a company target. The overlap check does not
   read it.
4. An `exact_` directory deletes every file in the target that your repo does
   not manage, company files included. The overlap check compares files only.
   Use `exact_` only on directories the company repo does not write to.
5. Use `private_dot_ssh`, never `dot_ssh`. With `dot_ssh`, every apply switches
   `~/.ssh` between mode 0700 and 0755.

### Move a local repo to GitLab

1. Create an empty private project on gitlab.com, for example
   `dotfiles-personal`.
2. Push your working copy:

   ```bash
   git -C ~/dev/private/dotfiles-personal remote add origin git@gitlab.com:<you>/dotfiles-personal.git
   git -C ~/dev/private/dotfiles-personal push -u origin main
   ```

3. Set `personal_repo_url = "git@gitlab.com:<you>/dotfiles-personal.git"` in
   `~/.config/chezmoi/chezmoi.toml`.
4. Point the existing clone at GitLab with `git remote set-url`. chezmoi does
   not change the remote of a clone that exists.

   ```bash
   git -C ~/.local/share/orgavision-dev/personal remote set-url origin git@gitlab.com:<you>/dotfiles-personal.git
   ```

5. Run `chezmoi apply`.

On another machine, enter the same URL at the bootstrap prompt or in
`chezmoi.toml`, then run `chezmoi apply`.
