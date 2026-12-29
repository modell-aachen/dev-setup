---
name: machine
description: Guides the migration of this workstation from the old orgavision.dev setup (_init.sh, ~/.orgavision.dev) to chezmoi, a personal dotfiles repo and 1Password, one step at a time.
argument-hint: "[old-folder] [--branch <name>]"
disable-model-invocation: true
allowed-tools: Bash(ls:*), Bash(readlink:*), Bash(stat:*), Bash(git status:*), Bash(git log:*), Bash(git config --get:*), Bash(git remote get-url:*), Bash(chezmoi diff:*), Bash(chezmoi status:*), Bash(chezmoi managed:*), Bash(ssh-keygen -lf:*), Bash(ssh-add -l:*), Bash(op account list:*), Bash(op item list:*), Bash(op document list:*), Bash(devbox search:*)
---

# Migrate this machine to chezmoi

Arguments: `$ARGUMENTS`. A path is the old folder. Without a path, the old folder is `~/.orgavision.dev`. `--branch <name>` sets BRANCH, the company repo branch to use while the new setup is not on its default branch yet.

Read `${CLAUDE_SKILL_DIR}/inventory.md` and `${CLAUDE_SKILL_DIR}/pitfalls.md` now. The inventory file gives every item kind its target. The pitfalls file gives the safe command forms.

## Rules

Print every command that changes something in one code block, then stop. The user runs it. Never run it yourself.

Never read a secret file: private SSH keys, .ovpn files, .env and local.env files, token files. Name it instead.

End with the final report: every inventory item with its target, its status and the reason.

1. Run only read-only commands. The pre-approved ones run without a prompt. `cat`, `grep`, `find`, `sed` without `-i` and `diff` show the user a permission prompt. That is intended.
2. This skill writes no file. Changing commands include `rm`, `mv`, `cp`, `ln`, `mkdir`, `sed -i`, `fisher`, `set -U`, `op item create`, `op document create`, `chezmoi init`, `chezmoi apply`, `git commit`, `git push` and `brew`.
3. For a secret file, show its name and size (`ls -la`). For a key, show the fingerprint of its `.pub` file (`ssh-keygen -lf <key>.pub`, never on the private key). Then ask what it is for. `~/.m2/settings.xml` and `~/.gradle/gradle.properties` hold Nexus credentials and count as secret files. An unknown file counts as a secret file until the user says otherwise.
4. A non-secret file can hold a secret value, such as `export GITLAB_NPM_TOKEN=...`. Show only the variable name, store the value in 1Password and write an `op read` reference into PERSONAL. Every command that prints file content runs through MASK: `cat <file> | MASK`, `grep ... | MASK`, `chezmoi diff | MASK`. Read every file through MASK before it goes into PERSONAL. Never copy a file with a masked line into PERSONAL. Print it as a heredoc with the reference in place of the value.
5. Talk to the user in the user's language. Commands, paths and file content stay as they are.
6. Each step: say what it does and why in two or three sentences. Print the commands in one code block, in the order to run them, with real paths. Then stop and wait.
7. Ask the user to run every block in a separate terminal window, in zsh or bash, never in fish. fish has no heredoc: it would run each heredoc line as a command and then still run the lines after it. A fish user types `zsh` first and `exit` afterwards. `sudo`, Touch ID and the `chezmoi init` prompts need a real terminal. Blocks hold no comment lines, because interactive zsh runs `#` lines as commands.
8. When the user reports back, check the result with read-only commands. Continue when the check passes. Otherwise explain what went wrong and print the fix.
9. Ask about one item at a time. Offer the alternatives from `inventory.md` as options, plus free text.

## Values

Printed commands use the real values, never these names. Inside quotes, write `$HOME`, never `~`. A quoted `~` does not expand, so the command creates a folder named `~` in the current folder. Put REAL in double quotes: it can contain spaces, such as `OneDrive - Modell Aachen GmbH`.

| Name | Value |
|---|---|
| OLD | the old folder from above |
| REAL | the output of `readlink OLD` when OLD is a symlink, else OLD. Usually `<OneDrive>/.orgavision.dev`. |
| ONEDRIVE | the folder that holds REAL, when REAL lies in OneDrive. macOS: `$HOME/Library/CloudStorage/OneDrive-<Org>`. Linux: `$HOME/OneDrive`. |
| CHECKOUT | the old company checkout `$HOME/dev/dev/orgavision.dev/source` |
| COMPANY_URL | the output of `git -C ~/dev/dev/orgavision.dev/source remote get-url origin`. Ask the user when CHECKOUT is gone. |
| PERSONAL | the working copy of the personal repo. Default `$HOME/dev/private/dotfiles-personal`. |
| SOCK | the 1Password SSH agent socket. macOS: `"$HOME/Library/Group Containers/2BUA8C4S2C.com.1password/t/agent.sock"`. Linux: `"$HOME/.1password/agent.sock"`. |
| BACKUP | `$HOME/orgavision.dev-backup`, with its start time in `$HOME/orgavision.dev-backup.time` |
| BRANCH | the `--branch` argument. Empty by default. When it is empty, leave every `--branch BRANCH` out of the printed commands. |
| MASK | the `sed` command below |
| 1Password | account `modac.1password.eu`, vault `Employee` |

MASK replaces the value after a secret-looking name in any letter case, the password in a URL such as `https://user:pass@host`, and GitLab and GitHub tokens with `<hidden>`:

```bash
sed -E -e 's/^(.*(TOKEN|SECRET|PASSWORD|PASSWD|KEY|AUTH)[A-Za-z0-9_"]*[=: ]).*/\1<hidden>/I' -e 's#(://[^/:@ ]+:)[^/@ ]+@#\1<hidden>@#g' -e 's/(glpat-|ghp_|github_pat_)[A-Za-z0-9_-]+/\1<hidden>/g'
```

`op` comes from the old setup: macOS `/opt/homebrew/bin/op` (Intel Macs: `/usr/local/bin/op`), Linux `/usr/bin/op`. Until a new shell has `~/.local/bin` on PATH, call chezmoi as `~/.local/bin/chezmoi`.

## Re-entry

The migration spans days and shell restarts. There is no state file. On every run, build the inventory first (Step 1). Then run these read-only checks in order, tell the user which steps are done, and continue at the first step whose check fails.

1. Inventory: the user confirmed the inventory table in this session. A new session rebuilds it from REAL, or from BACKUP when OLD is gone.
2. Backup: `ls -la ~/orgavision.dev-backup ~/orgavision.dev-backup.time` lists both. `diff -rq -x agent "REAL" ~/orgavision.dev-backup` lists only files that changed after the backup time.
3. 1Password: `op account list` shows `modac.1password.eu`. `SSH_AUTH_SOCK=SOCK ssh-add -l` shows the fingerprint of every key the user kept. `op document list --vault Employee --account modac.1password.eu` lists every file the user stored.
4. Personal repo: `ls -la` finds every "personal repo" item at its source path in PERSONAL. `git -C PERSONAL status --short` prints nothing.
5. Switch: `readlink ~/.ssh` prints nothing and `ls -ld ~/.ssh` shows `drwx------`. No symlink in `$HOME` points into OLD. `grep -c 'BEGIN: .orgavision.dev-path' ~/.profile ~/.zprofile` counts 0. `~/.local/bin/chezmoi managed` lists the company files.
6. Verify: the checks of Step 6 pass. The user reported `ssh -T git@gitlab.com` and `devbox global list` from a new shell in this session.
7. Clean up: `ls -ld` fails for OLD and BACKUP. `ls -ld "REAL"` fails, or the user keeps REAL for another machine that is not migrated yet (ask). CHECKOUT is gone, or the user chose to keep it as a working copy (ask). No repo under `~/dev` has a `post-checkout` or `post-merge` hook that calls `run-repo-script.sh`.

When all 7 checks pass, go to Step 8.

## Step 1: Inventory

Goal: a numbered table of everything the old setup left, each item with a proposed target. This step changes nothing.

Run these read-only checks:

1. `ls -la OLD` and `readlink OLD`. A symlink target is REAL. On a symlink, `ls -la OLD` shows only the link, so list REAL. When OLD does not exist, look for `~/Library/CloudStorage/OneDrive-*/.orgavision.dev` (macOS) or `~/OneDrive/.orgavision.dev` (Linux) and ask the user.
2. `ls -laR "REAL"`. Skip the content of `.idea/`.
3. `find ~ -maxdepth 3 -path ~/Library -prune -o -type l -lname '*.orgavision.dev*' -print`: symlinks into OLD, for example `~/.ssh`, `~/.gitconfig`, `~/.zshrc`, `~/.bash_profile`, `~/.config/starship.toml`.
4. `grep -n '^# BEGIN:' ~/.profile ~/.zprofile`: blocks the old setup added.
5. `grep -nE 'orgavision\.dev|OneDrive' ~/.config/fish/fish_variables ~/.config/fish/fish_plugins | MASK`: fish universal variables, universal paths and fisher plugins that point into OLD, ONEDRIVE or CHECKOUT.
6. `grep -n '^alias ' ~/.bash_aliases ~/.zprofile | MASK` and `grep -l 'alias' ~/.config/fish/functions/*.fish`: aliases written by `addAlias`.
7. `find ~/dev -maxdepth 7 -name node_modules -prune -o -path '*/.git/hooks/post-*' -type f -print`, then `grep -l run-repo-script.sh` on the hits: repos with old hooks. `find ~/dev -maxdepth 5 -name .orgavision.dev -type f`: repos with an old script.
8. `ls -la ~/.m2/settings.xml ~/.gradle/gradle.properties`: the `ov-nexus` team writes both from 1Password. `ls -la ~/.sdkman ~/.jenv`: the setup leaves both unmanaged.
9. `ls -la` on each file in the section "Files the company setup manages" of `inventory.md`. Each one that exists is an item: the first apply replaces it.
10. `git -C ~/dev/dev/orgavision.dev/source remote get-url origin` gives COMPANY_URL.
11. Read the non-secret files the targets depend on through MASK, never with a plain `cat`: `.orgavision.dev.config`, `.gitconfig`, `.ssh/config`, the user hook `.orgavision.dev`, `user-setup/Brewfile`, shell rc files, starship and fish files, `bin/` scripts, `dev-stack/compose*.yaml` and `git-hooks/*`. Each `<hidden>` line is an item of the kind "secret value in a file". A `<hidden>` line can also be a harmless setting, such as `AddKeysToAgent yes`: ask the user. Also read `CHECKOUT/stuff/projects.<product>.<team>.sh` for the product and team in `.orgavision.dev.config`. Step 7 may delete CHECKOUT, so keep what Step 8 needs from it.

Show one table: `#`, item, kind, proposed target from `inventory.md`. Secret files show name and size only. Then ask the user to confirm or change each target. An item of a kind not in `inventory.md` gets its own question with the options personal repo, 1Password, OneDrive or drop.

Done when the user confirmed the table. Every later step and the final report use its numbers.

## Step 2: Backup

Goal: a full copy of REAL before anything moves. Every later step can fall back to it.

Check first: `ls -la ~/orgavision.dev-backup ~/orgavision.dev-backup.time`. When both exist, go to the check below.

Print, with REAL written out. Copy REAL, never OLD: `cp -a` copies a symlink as a symlink.

```bash
date '+%Y-%m-%d %H:%M:%S' > ~/orgavision.dev-backup.time
cp -a "REAL" ~/orgavision.dev-backup
```

Tell the user: `cp` skips the 1Password socket in an `agent` folder and may report it. That is expected.

Check: `diff -rq -x agent "REAL" ~/orgavision.dev-backup` prints nothing.

## Step 3: 1Password

Goal: every SSH key, `.ovpn` file and other secret the user keeps is in account `modac.1password.eu`, vault `Employee`. After Step 5, `~/.ssh/config` takes keys only from the 1Password agent.

Check first:

1. `op account list` shows `modac.1password.eu`.
2. `ls -la SOCK` shows a socket, so the SSH agent is on.
3. `SSH_AUTH_SOCK=SOCK ssh-add -l` lists fingerprints. Compare each with `ssh-keygen -lf "REAL/.ssh/<key>.pub"`.
4. `op document list --vault Employee --account modac.1password.eu` and `op item list --vault Employee --account modac.1password.eu` show what is stored already.

Ask which keys the user still needs. A key for a host the user no longer uses can be dropped.

The 1Password CLI cannot import an existing key file: `op item create` only generates new SSH keys. Print these app steps as a numbered list:

1. Open the 1Password app and sign in to `modac.1password.eu`.
2. Settings, Developer: turn on "Use the SSH agent" and "Integrate with 1Password CLI".
3. For each kept key: New Item, SSH Key, Add Private Key, Import a Key File. Pick `REAL/.ssh/<key>`, the file without `.pub`. Save to vault `Employee` with the key file name as title. In the macOS file dialog, Cmd+Shift+. shows hidden folders.

4. For each secret value in a file: New Item, API Credential, title the variable name, paste the value from the old file into "credential", save to vault `Employee`. The reference for PERSONAL is `op://Employee/<variable name>/credential`.

Then print one block with one line per `.ovpn` file and per other secret file the user keeps, for example `dev-stack/local.env`:

```bash
op document create "REAL/vpn/<name>.ovpn" --vault Employee --account modac.1password.eu
```

Check: `SSH_AUTH_SOCK=SOCK ssh-add -l` contains the fingerprint of every kept key. `op document list --vault Employee --account modac.1password.eu` lists every stored file. `op item list --vault Employee --account modac.1password.eu` lists every stored variable name.

## Step 4: Personal repo

Goal: every item with target "personal repo" is committed in PERSONAL under its chezmoi source name. Layout and use cases are in `docs/customizing.md` of the company repo.

Check first: ask whether the user has a personal repo and where. `ls -la PERSONAL` and `git -C PERSONAL log --oneline -3`.

`chezmoi personal init PERSONAL` creates the skeleton. It needs `~/.local/bin/chezmoi-personal`, which arrives with the first `chezmoi apply` in Step 5. Before that, run the same script from a temporary clone of the company repo. The clone also holds the company tool lists. Print, with real values:

```bash
git clone --depth 1 --branch BRANCH COMPANY_URL /tmp/orgavision-dev-company
sh /tmp/orgavision-dev-company/home/dot_local/bin/executable_chezmoi-personal init PERSONAL
```

Leave out the second line when PERSONAL exists. When `command -v chezmoi-personal` finds the command, print `chezmoi personal init PERSONAL` in its place. The script ends with two next steps: set `personal_repo_url` and "Run: chezmoi apply". Tell the user to ignore both during the migration. The `chezmoi init` prompt in Step 5 sets the URL, and Step 5 runs the first apply.

Check: `ls -la PERSONAL` shows `.chezmoiroot`, `home/`, `personal-packages.json` and, on macOS, `Brewfile.personal`.

Then read the company tool lists in the clone: `home/dot_config/homebrew/Brewfile` and `devbox/plugin.json`. `Brewfile.personal` leaves out what they install.

Print one block that puts each "personal repo" item in place:

1. Copies: `mkdir -p` for the parent folder, then `cp "REAL/<file>" "PERSONAL/home/<source name>"`. Source names are in `inventory.md`. Each file went through MASK in Step 1. A file with a `<hidden>` line takes item 2 instead.
2. Changed files: the complete new content as a heredoc (`cat > "<file>" <<'EOF'`). Examples: SSH hosts without `IdentityAgent` lines, `.gitconfig` additions without `[user]`, `Brewfile.personal` without company duplicates, shell rc files without lines that use OLD or CHECKOUT. A secret value becomes its reference: `export <NAME>="$(op read 'op://Employee/<NAME>/credential')"` in zsh and bash, `set -gx <NAME> (op read 'op://Employee/<NAME>/credential')` in fish.
3. `git -C PERSONAL add -A` and `git -C PERSONAL commit -m "Migrate from ~/.orgavision.dev"`.
4. `rm -rf /tmp/orgavision-dev-company`.

No secret goes into PERSONAL: no private key, no `.ovpn` file, no `local.env`, no token. A push is optional now. `docs/customizing.md`, section "Move a local repo to GitLab", has the steps.

Check: `ls -la` finds each source path. `git -C PERSONAL status --short` prints nothing. `git -C PERSONAL log --oneline -1` shows the commit.

## Step 5: Switch

Goal: the old wiring is gone and chezmoi writes the new dotfiles. Most pitfalls belong to this step. Follow the order below.

Check first: `readlink ~/.ssh`, `ls -ld ~/.ssh`, `ls -la ~/.local/bin/chezmoi ~/.local/share/chezmoi`. Leave out what is done already.

Print the first block, with only the lines that apply:

1. `fish -c 'fisher remove <plugin>'` for each fisher plugin loaded from OLD.
2. `fish -c 'set -Ue BARTIB_FILE'`, and the same for each other universal variable that points into OLD. `fish -c 'set -U fish_user_paths (string match -v "*orgavision.dev*" -- $fish_user_paths)'` drops the old universal paths.
3. Items with target OneDrive: `mkdir -p "ONEDRIVE/time-tracking"` and `cp -an "REAL/.bartib" "REAL/.overtime" "ONEDRIVE/time-tracking/"`. `-n` keeps a file that is already there, so a second run cannot overwrite newer entries.
4. `rm ~/.ssh ~/.gitconfig <every other symlink into OLD>`. No `-r`, no trailing slash.
5. `mkdir -m 700 ~/.ssh` and `cp -p "REAL/.ssh/known_hosts" ~/.ssh/known_hosts`.
6. `sed -i.bak '/^# BEGIN: \.orgavision\.dev-path$/,/^# END: \.orgavision\.dev-path$/d' <files>`. `<files>` are only those of `~/.profile` and `~/.zprofile` that hold the block. macOS `sed` stops at a missing file and leaves the files after it unchanged.
7. For each alias item from `addAlias`: `sed -i.alias.bak '/^alias <name>=/d' <files>`, with only those of `~/.bash_aliases` and `~/.zprofile` that hold it, and `rm ~/.config/fish/functions/<name>.fish` when that file exists. PERSONAL or the repo's `devbox.json` defines the kept aliases again.
8. `SSH_AUTH_SOCK=SOCK sh -c "$(curl -fsLS get.chezmoi.io)" -- -b ~/.local/bin init --branch BRANCH COMPANY_URL`. No `--apply`.

Give the answers for the init prompts: first name, last name and email from `.orgavision.dev.config`. The personal repo URL is the absolute path of PERSONAL with the home folder written out, because git does not expand `~`.

When the user reports back, run `~/.local/bin/chezmoi diff | MASK`. The diff shows old content, for example of `~/.zshenv`. Explain each file: new, replaced or merged, and where its old content went. Name the scripts the apply will run. Also preview PERSONAL:

```bash
~/.local/bin/chezmoi diff --source PERSONAL --persistent-state ~/.config/chezmoi/chezmoistate-personal.boltdb --exclude scripts | MASK
```

Then print the second block. `sudo` and 1Password prompts come up in that terminal.

```bash
~/.local/bin/chezmoi apply
```

Check: the re-entry check for Step 5.

## Step 6: Verify

Goal: the new setup works in a fresh shell.

Run these read-only checks:

1. `~/.local/bin/chezmoi status`: only ` R` lines for the `run_after` scripts.
2. `git config --get user.email`: the email from the init prompt.
3. `SSH_AUTH_SOCK=SOCK ssh-add -l`: every kept key.
4. `op document list --vault Employee --account modac.1password.eu`: every stored file.
5. `ls -la` on the target of each "personal repo" item.

Print for the user, to run in a new terminal window. Only a new shell has the new PATH and the Devbox tools.

```bash
ssh -T git@gitlab.com
devbox global list
```

Check: `ssh -T` greets the user by GitLab name. `devbox global list` shows git, glab, jq and the other company tools.

## Step 7: Clean up

Goal: nothing of the old setup is left. Start about a week after Step 6. Ask the user whether that week has passed.

Check first:

1. `cat ~/orgavision.dev-backup.time`, then `find "REAL" -newermt "<that time>" -type f -not -path '*/agent/*'`. Each hit must reach its target first, or the user drops it.
2. CHECKOUT may hold local work. `git -C CHECKOUT status --short --ignored`, `git -C CHECKOUT log --branches --not --remotes --oneline` and `git -C CHECKOUT stash list` print nothing. `--ignored` also lists ignored files (`!!`), which `rm -rf` deletes too: ask about each one. `git -C CHECKOUT worktree list` shows CHECKOUT only: other worktrees break when CHECKOUT goes.
3. Ask whether the user wants to keep it as a working copy of the company repo. Always offer that option, and recommend it when check 2 finds local work. A kept CHECKOUT gets no `rm` line.
4. Ask whether another machine still uses REAL. The old setup links every machine of the user to the same OneDrive folder. A machine that is not migrated yet loses its `~/.ssh`, `~/.gitconfig` and `bin/` with REAL. Leave out the `rm -rf "REAL"` line until all machines are migrated.

Print, with only the paths that exist:

```bash
rm -rf ~/dev/dev/orgavision.dev/source
rm ~/.orgavision.dev
rm -rf "REAL"
rm -f <repo>/.git/hooks/post-checkout <repo>/.git/hooks/post-merge
rm -rf ~/orgavision.dev-backup ~/orgavision.dev-backup.time ~/.profile.bak ~/.zprofile.bak ~/.bash_aliases.alias.bak ~/.zprofile.alias.bak
```

1. The first line removes CHECKOUT only. Never remove its parent `~/dev/dev/orgavision.dev`: it can hold worktrees, a working copy cloned with the new `git clone` shim, and the old `data/` and `tools/` folders.
2. `rm ~/.orgavision.dev` removes the symlink: no `-r`, no trailing slash. When OLD is a plain folder, `rm -rf ~/.orgavision.dev` replaces lines 2 and 3.
3. One hook line per repo, and only for hooks that call `run-repo-script.sh`.
4. List each repo with a `.orgavision.dev` script. The user runs `/orgavision-migration:repo` in it.

Check: the re-entry check for Step 7.

## Step 8: Final report

One table with every item from the Step 1 table, in its order: `#`, item, target, status, reason. The status is migrated, skipped by the user, or not migrated. Every row has a reason. Keep "not migrated" empty where possible.

Below the table:

1. Product and team from `.orgavision.dev.config`. Map them to a team id: core and be to `ov-core-backend`, core and fe to `ov-core-frontend`, im and be to `im-backend`, im and fe to `im-frontend`. The user picks it in the Teams prompt, or reruns the prompt with `chezmoi setup teams`. The team clones its repos to `~/dev/<path>/source`. Add one `git clone git@gitlab.com:orgavision/<path>.git` line only for a `project.sh '<path>'` call in the user hook that no team repos file lists (`teams/<dir>/repos`), when `~/dev/<path>/source` does not exist.
2. Repos with a `.orgavision.dev` script, for `/orgavision-migration:repo`.
3. Open manual steps, for example a push of PERSONAL to GitLab, Step 7 after the waiting week, or `rm -rf "REAL"` once every machine is migrated.
4. With BRANCH set: after the new setup reaches the default branch, `chezmoi git -- fetch`, `chezmoi git -- switch main`, then `chezmoi update`.
