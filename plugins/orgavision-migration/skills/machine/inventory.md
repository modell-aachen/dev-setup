# Inventory: item kinds and targets

OLD is the old folder, REAL its resolved path, ONEDRIVE the folder that holds REAL, CHECKOUT the old company checkout and PERSONAL the working copy of the personal repo. Source names in PERSONAL follow `docs/customizing.md` of the company repo: `dot_` for a leading dot, `private_` for mode 0600 or 0700, `executable_` for mode 0755.

## Item kinds

| Kind | How to find it | Default target | Alternatives |
|---|---|---|---|
| SSH private keys `id_*` without `.pub` | `ls -la REAL/.ssh`. Never read the file. | 1Password SSH Key item in vault `Employee` (Step 3) | drop, for a host the user no longer uses |
| SSH `.pub` files | `ls -la REAL/.ssh`, fingerprint with `ssh-keygen -lf` | not needed, the agent knows the key | PERSONAL `home/private_dot_ssh/<name>.pub`, when a host pins the key |
| SSH `config` | `cat REAL/.ssh/config` | PERSONAL `home/private_dot_ssh/private_config.d/private_hosts`, printed in full, rules below | drop |
| `known_hosts` | `ls -la REAL/.ssh/known_hosts` | real `~/.ssh/known_hosts` (Step 5) | none |
| `.gitconfig` additions | `cat REAL/.gitconfig` | PERSONAL `home/dot_config/git/config`, without `[user]`, `init.defaultBranch` and the lfs filter: the company `~/.gitconfig` sets those | drop |
| `.orgavision.dev.config` | `cat REAL/.orgavision.dev.config` | answers for the `chezmoi init` prompts (first name, last name, email). Product and team go to the final report as a team id. | none |
| shell rc files | `REAL/.zshrc`, `REAL/.bashrc`, `REAL/.bash_profile`, symlinks in `$HOME` | PERSONAL `home/dot_zshrc`, `home/dot_bashrc`, `home/dot_bash_profile`, without lines that use OLD or CHECKOUT. `dot_bashrc` also needs the two PATH lines from `docs/customizing.md`. | drop |
| starship | `REAL/starship.toml`, `REAL/starship-full.toml` | PERSONAL `home/dot_config/starship.toml`, a second file next to it | drop |
| fish config and functions | `REAL/user-setup/fish-setup.fish`, `~/.config/fish/` | PERSONAL `home/dot_config/fish/config.fish`, `functions/<name>.fish`, `conf.d/20-<name>.fish` | drop |
| fish plugins | `REAL/fisher-plugins/`, `REAL/user-setup/fisherplugins`, `~/.config/fish/fish_plugins` | PERSONAL: the plugin files under `home/dot_config/fish/`, or `home/dot_config/fish/fish_plugins` plus a `run_onchange_after_fisher.sh.tmpl` that runs `fisher update` | drop |
| `bin/` scripts | `ls -la REAL/bin` | PERSONAL `home/dot_local/bin/executable_<name>` | drop |
| `user-setup/Brewfile` | `cat REAL/user-setup/Brewfile` | `Brewfile.personal` in PERSONAL, without the entries of the company Brewfile and the company Devbox list | CLI tools that Devbox has go to `personal-packages.json` |
| user hook `REAL/.orgavision.dev` (a file) | `cat REAL/.orgavision.dev` | per line: `project.sh '<path>'` becomes `git clone git@gitlab.com:orgavision/<path>.git` in the final report only when no team repos file (`teams/<dir>/repos`) lists the path (Step 8 point 1). Other lines go to PERSONAL `home/run_onchange_after_<name>.sh.tmpl`. | drop |
| `vpn/*.ovpn` | `ls -la REAL/vpn`. Never read the files. | 1Password document in vault `Employee` (Step 3) | drop |
| dev-stack files | `REAL/dev-stack/compose*.yaml` | PERSONAL, for example `home/dot_config/dev-stack/`. Aliases that use the old path change with it. | drop, when the dev-stack repo's `devbox.json` covers them |
| `dev-stack/local.env` | `ls -la` only, it holds tokens | 1Password document in vault `Employee` (Step 3) | drop, the dev-stack repo fills it from 1Password |
| git hooks | `ls -la REAL/git-hooks` | PERSONAL `home/dot_config/git/hooks/executable_<name>`, plus `core.hooksPath = ~/.config/git/hooks` in `home/dot_config/git/config` when the old `.gitconfig` set `core.hooksPath` | drop |
| time tracking data | `REAL/.bartib`, `REAL/.overtime` | a new folder `ONEDRIVE/time-tracking/` (Step 5), plus `BARTIB_FILE` and every other variable for it in the personal shell config | a local folder such as `~/.local/share/bartib/`, drop |
| `init.log`, `.idea/` | `ls -la REAL` | drop | none |
| symlinks into OLD | `find ~ ... -lname '*.orgavision.dev*'` (Step 1) | removed in Step 5. The content moves with its own kind. | none |
| `# BEGIN: .orgavision.dev-path` block | `grep -n '^# BEGIN:' ~/.profile ~/.zprofile` | removed in Step 5 | none |
| other `# BEGIN:` blocks: `homebrew-path`, `jenv-path`, `jenv` | same | stay. When PERSONAL manages `~/.zprofile`, copy their lines into it. | none |
| fish universal variables and paths into OLD, ONEDRIVE or CHECKOUT | `grep` in `~/.config/fish/fish_variables` (Step 1) | erased in Step 5. PERSONAL fish config sets the values again. | none |
| aliases from `addAlias` | `~/.bash_aliases`, `~/.zprofile`, `~/.config/fish/functions/` | PERSONAL shell config | drop, when the repo's `devbox.json` gets a script for it |
| old repo hooks | `post-checkout` and `post-merge` hooks that call `run-repo-script.sh` | removed in Step 7 | none |
| repos with a `.orgavision.dev` script | `find ~/dev -maxdepth 5 -name .orgavision.dev` | `/orgavision-migration:repo` in each repo, listed in the final report | none |
| `~/.m2/settings.xml`, `~/.gradle/gradle.properties` | `ls -la` only, they hold Nexus credentials | `ov-nexus` team writes both from 1Password on apply | none |
| JDK setup: `~/.sdkman`, `~/.jenv` | `ls -la` | stays, not managed yet | none |
| old checkout CHECKOUT `~/dev/dev/orgavision.dev/source` | `ls -la`, `git -C CHECKOUT status --short` | removed in Step 7, never its parent folder | keep it as a working copy of the company repo |
| secret value in a file, such as `export GITLAB_NPM_TOKEN=...` | a `<hidden>` line in MASK output (Step 1). Show only the variable name. | 1Password API Credential item in vault `Employee` (Step 3), plus an `op read` reference in PERSONAL (Step 4) | drop |
| anything else | not matched by a row above. It counts as a secret file until the user says otherwise: `ls -la` only. | ask the user | personal repo, 1Password, OneDrive or drop |

### SSH config rules

1. Drop `IdentityAgent` lines. The company `~/.ssh/config` sets the 1Password agent.
2. Drop `IdentityFile ~/.ssh/<key>` lines. The agent offers every key in vault `Employee`.
3. Keep a pin when a host needs one specific key, or when the agent holds more than 5 keys: servers stop after about 6 attempts. The pin is `IdentityFile ~/.ssh/<key>.pub` plus `IdentitiesOnly yes`, and the `.pub` file goes to `home/private_dot_ssh/<key>.pub`.
4. Drop `UserKnownHostsFile` lines. The company config reads `~/.ssh/known_hosts` and `~/.ssh/known_hosts_company`.

### Git hooks rule

A global `core.hooksPath` makes git ignore `.git/hooks/` in every repo. Hooks that repos write there, such as `pre-commit`, then stop running. Set it only when the old `.gitconfig` had it.

## Files the company setup manages

`chezmoi apply` writes these files. PERSONAL must not contain any of them: the apply stops with an overlap error. Move the old content to its new place before Step 5.

1. `~/.gitconfig`: replaced. The old one is a symlink into OLD. Own additions go to `~/.config/git/config`.
2. `~/.ssh/config`: replaced. The old one is `REAL/.ssh/config` behind the `~/.ssh` symlink. Own hosts go to `~/.ssh/config.d/hosts`.
3. `~/.ssh/known_hosts_company`: new. `~/.ssh/known_hosts` stays the user's.
4. `~/.zshenv`: replaced. Own lines go to `~/.zshrc`.
5. `~/.config/fish/conf.d/00-ariadne-path.fish`: new. Replaces the old `fish_add_path -U` entries.
6. `~/.config/fish/conf.d/10-orgavision-git.fish`: new. The `git clone` shim.
7. `~/.config/1Password/ssh/agent.toml`: replaced. Offers keys from vault `Employee`.
8. `~/.config/homebrew/Brewfile`: replaced. The company Mac apps.
9. `~/.local/bin/chezmoi-personal`: new.
10. `~/.local/bin/chezmoi-setup`: new.
11. `~/.local/bin/orgavision-clone-target`: new.
12. `~/.local/bin/project.sh`: new. Replaces the old `stuff/project.sh`.
13. `~/.local/share/devbox/global/default/devbox.json`: merged. The company packages are added, the user's packages stay.

`~/.bashrc` is not a managed file. A run script appends a marked PATH block to it.
