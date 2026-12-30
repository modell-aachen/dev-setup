---
name: repo
description: Guides the migration of the repo in the current directory from its old .orgavision.dev script to a devbox.json, plus an optional .envrc for direnv, one step at a time.
disable-model-invocation: true
allowed-tools: Bash(ls:*), Bash(readlink:*), Bash(stat:*), Bash(git status:*), Bash(git log:*), Bash(git config --get:*), Bash(git remote get-url:*), Bash(devbox search:*)
---

# Migrate this repo to Devbox

The repo is the git root of the current directory. One run handles one repo.

Read `${CLAUDE_SKILL_DIR}/mapping.md` now. It gives each old construct its default Devbox form and the alternatives.

## Rules

Print every command that changes something in one code block, then stop. The user runs it. Never run it yourself.

Never read a secret file: private SSH keys, .ovpn files, .env and local.env files, token files. Name it instead.

End with the final report: every inventory item with its target, its status and the reason.

Secret values never go into devbox.json.

1. Run only read-only commands. The pre-approved ones run without a prompt. `cat`, `grep`, `find`, `git rev-parse`, `git show`, `git check-ignore`, `git ls-files` and `sed` without `-i` show the user a permission prompt. That is intended.
2. Write only two files: `REPO/devbox.json` and, when the user picks direnv and REPO has no `.envrc`, `REPO/.envrc`. Show their full content first and write them only after the user agrees. An existing `.envrc` can hold secrets: never read or write it. Step 5 prints the direnv line for the user to add. Everything else is printed for the user, including `devbox shell`, `devbox run`, `devbox add`, `devbox init`, `direnv allow`, `git rm`, `git add`, `git commit`, `git push`, `rm`, `brew` and changes to `.gitignore`. `devbox shell` and `devbox run` install packages and run the init hook.
3. SCRIPT and the repo files it sources are non-secret repo files. Read them through MASK, never with a plain `cat`. Never read the files it fills with secrets, such as `local.env`, `.npmrc` or `.env`. Name them. When SCRIPT holds a literal secret value, show only the variable name. Tell the user the value sits in the git history and should be rotated. Its new place is 1Password, account `modac.1password.eu`, vault `Employee`, read by the `secrets` script from `mapping.md`.
4. Talk to the user in the user's language. Commands, paths and file content stay as they are.
5. Each step: say what it does and why in two or three sentences. Print the commands in one code block, in the order to run them, with real paths. Then stop and wait.
6. Ask the user to run every block in a terminal window in REPO, in zsh or bash, never in fish. A fish user types `zsh` first and `exit` afterwards. `sudo` and the 1Password prompts need a real terminal. Blocks hold no comment lines, because interactive zsh runs `#` lines as commands.
7. When the user reports back, check the result with read-only commands. Continue when the check passes. Otherwise explain what went wrong and print the fix.
8. Ask about one row at a time. Offer the alternatives from `mapping.md` as options, plus free text.

## Values

Printed commands use the real values, never these names.

| Name | Value |
|---|---|
| REPO | the output of `git rev-parse --show-toplevel` in the current directory |
| SCRIPT | `REPO/.orgavision.dev` |
| GITDIR | the output of `git -C REPO rev-parse --path-format=absolute --git-common-dir`. Usually `REPO/.git`. |
| HOOKS | `GITDIR/hooks`, where the old runner put its hooks |
| MASK | the `sed` command below |
| PROJECT | the parent of REPO. The old setup, `project.sh` and the team repos files put a repo at `~/dev/<path>/source`, so `data/` and `tools/` sit next to REPO. When REPO is not named `source`, ask where `DATA_DIR` and `TOOLS_DIR` should point. |

MASK replaces the value after a secret-looking name in any letter case, the password in a URL such as `https://user:pass@host`, and GitLab and GitHub tokens with `<hidden>`:

```bash
sed -E -e 's/^(.*(TOKEN|SECRET|PASSWORD|PASSWD|KEY|AUTH)[A-Za-z0-9_"]*[=: ]).*/\1<hidden>/I' -e 's#(://[^/:@ ]+:)[^/@ ]+@#\1<hidden>@#g' -e 's/(glpat-|ghp_|github_pat_)[A-Za-z0-9_-]+/\1<hidden>/g'
```

## Re-entry

The migration can span days and shell restarts. There is no state file. On every run, do Step 1 first. Then run these read-only checks in order, tell the user which steps are done, and continue at the first step whose check fails. Steps that Step 1 skips count as done.

1. Find the script: Step 1 ran in this session and found SCRIPT, the commit that removed it, or old hooks.
2. Map each block: the user confirmed the mapping table in this session. A new session rebuilds it from SCRIPT and marks the rows that `REPO/devbox.json` already covers.
3. Find packages: every tool row has a package name from `devbox search` in this session, or `REPO/devbox.json` lists it in `packages`.
4. Write devbox.json: `ls -la REPO/devbox.json` shows the file and it covers every confirmed row. With direnv, `ls -la REPO/.envrc` shows the file.
5. Check: `ls -la REPO/devbox.lock` shows the lock file that the first `devbox shell` writes. With a `secrets` script, `git -C REPO check-ignore -q <file>` exits with 0 for the file it writes and `git -C REPO ls-files <file>` prints nothing. With a `.envrc` that REPO had before Step 4, `grep -c 'devbox generate direnv' REPO/.envrc` counts 1 or more. `grep -c` prints only a number. The user reported in this session that the checks worked, or check 6 passes.
6. Clean up: `ls -la SCRIPT` fails. `git -C REPO log --oneline -1 -- .orgavision.dev` shows the commit that removed it, or prints nothing because REPO never had SCRIPT. `git -C REPO status --short` lists none of `devbox.json`, `devbox.lock`, `.gitignore` and, when this skill wrote it, `.envrc`. `grep -l run-repo-script.sh HOOKS/*` finds nothing.

When all 6 checks pass, go to Step 7.

## Step 1: Find the script

Goal: know whether REPO has an old script, old runner hooks, or both. This step changes nothing.

Run these read-only checks:

1. `git rev-parse --show-toplevel` gives REPO. Outside a git repo, stop and ask the user to start Claude in the repo to migrate.
2. `ls -la REPO/.orgavision.dev REPO/devbox.json REPO/devbox.lock REPO/.envrc`.
3. `git -C REPO rev-parse --path-format=absolute --git-common-dir` gives GITDIR. `ls -la HOOKS GITDIR/.orgavision.dev.sha`. The `.sha` file is the old runner's marker.
4. `grep -l run-repo-script.sh HOOKS/post-checkout HOOKS/post-merge`: the old runner hooks. Only hooks that call `run-repo-script.sh` belong to the old runner. Every other hook stays.
5. `git config --get core.hooksPath`. When it is set, git ignores HOOKS. Tell the user: hooks that SCRIPT wrote into HOOKS do not run.
6. When SCRIPT is missing: `git -C REPO log --diff-filter=D --format=%h -1 -- .orgavision.dev` finds the commit that removed it. `git -C REPO show <commit>^:.orgavision.dev | MASK` shows its last version for the final report.

Then pick the path:

1. SCRIPT exists: continue with Step 2.
2. SCRIPT is missing, old runner hooks exist: tell the user the repo has no script. Skip Steps 2 to 5. Step 6 prints only the hook clean-up. When `REPO/devbox.json` exists, the repo is migrated already: the Step 6 block also holds `devbox run secrets` when `devbox.json` has a `secrets` script, and `direnv allow` when REPO has a `.envrc`.
3. Neither exists: when check 6 found the commit that removed SCRIPT, run the re-entry checks on its last version. Otherwise tell the user there is nothing to migrate and end with Step 7.

## Step 2: Map each block

Goal: a numbered table of every block in SCRIPT with its Devbox form. This step changes nothing.

1. Read SCRIPT through MASK: `cat SCRIPT | MASK`. Read the non-secret repo files it sources the same way, for example `.orgavision/aliases.sh`. A sourced secret file, such as `local.env`, is named only.

   MASK also hides `op://` references, for example in `NPM_AUTH=$(op read op://...)`. List them with the command below. It prints line numbers and references, never a value. Run it on each sourced non-secret file too. The `secrets` script keeps each vault, item and field.

   ```bash
   grep -noE "\"op://[^\"]*\"|'op://[^']*'|op://[^\"' );|&]+" SCRIPT
   ```

2. A block is a command or a group of lines with one purpose: a tool install, a generated file, a hook, an alias, a secret, an OS branch.
3. The old runner sourced SCRIPT after `stuff/_utilities.sh`. It set `REPO_DIR`, `PROJECT_DIR`, `DATA_DIR`, `TOOLS_DIR` and the `DEV_USER_*` variables. Helper functions: `installLatestJdk`, `isMac`, `isLinux`, `openUrl`, `copyToClipboard`, `addAlias`, `addToProfile`, `prependToPath`. `mapping.md` maps each one.
4. The old runner ran SCRIPT on checkout and merge. The `init_hook` runs on every activation. Keep only fast lines that are safe to repeat there. Move slow or one-time setup to a `shell.scripts` entry.

Show one table: `#`, block (line numbers and a short quote), proposed Devbox form, alternatives. A secret shows its variable name only. Then ask about each row with alternatives, one at a time. Ask about direnv as part of the row "Auto-run via `post-checkout` / `post-merge` hooks". A construct not in `mapping.md` gets the options from its row "anything else".

Done when the user confirmed the table. Every later step and the final report use its numbers.

## Step 3: Find packages

Goal: a Devbox package name for each tool row.

Check first: when `REPO/devbox.json` exists, read its `packages`.

1. Run `devbox search <tool>` for each tool. Take the name that search returns. Never guess a package name. For a JDK, run `devbox search temurin` and take the package for the major version SCRIPT installs, for example `temurin-bin-21`.
2. Write each package as `<name>@<version>`. Use the version SCRIPT pins when search lists it, else `latest`.
3. When search finds nothing, ask. Offer the alternatives from the row `brew install <x>` in `mapping.md`.

Show the tool rows with their package names. Done when every tool row has a name or the user chose an alternative.

## Step 4: Write devbox.json

Goal: `REPO/devbox.json`, and `REPO/.envrc` when the user chose direnv and REPO has no `.envrc`. These are the only files this skill writes.

Check first: `ls -la REPO/devbox.json REPO/.envrc`. When `devbox.json` exists, read it and keep its entries. The new content adds the confirmed rows. When `.envrc` exists, never read or write it: Step 5 prints the direnv line for the user to add.

1. Build `devbox.json` with `$schema` (`https://raw.githubusercontent.com/jetify-com/devbox/main/.schema/devbox.schema.json`), `packages`, `env`, `shell.init_hook` and `shell.scripts`, from the confirmed table.
2. Before you show it, check it: no token, password, base64 value or private URL with credentials. `env` holds paths and names only. `op://` references sit only in the `secrets` script.
3. Show the full content of `devbox.json` in one code block. With direnv and no `.envrc` in REPO, also show the full content of `.envrc`. It is what `devbox generate direnv` writes:

   ```bash
   #!/usr/bin/env bash
   eval "$(devbox generate direnv --print-envrc)"
   ```

4. Ask whether to write the files. Write them only after a clear yes. After a change request, show the full content again and ask again.
5. Write them with the Write tool.

Check: `ls -la REPO/devbox.json REPO/.envrc`.

## Step 5: Check

Goal: the user sees the new environment work before the old script goes.

Check first, for the file the `secrets` script writes: `git -C REPO ls-files <file>` prints nothing. When git tracks the file, `.gitignore` has no effect on it: pick another file name with the user and go back to Step 4. Then `git -C REPO check-ignore -q <file>`. Exit code 0 means ignored. With any other exit code, the block below starts with the `.gitignore` line. The leading `\n` keeps the line apart from a last line without a newline.

direnv needs the tool and a hook line in the shell rc. When the user chose direnv, ask whether both exist. If not, the user adds `direnv` to `personal-packages.json` and the hook line (`eval "$(direnv hook zsh)"`, fish: `direnv hook fish | source`) to the shell rc in the personal repo, then runs `chezmoi apply`.

Print, with only the lines that apply, one `devbox run` line per script from the table, and `devbox shell` last:

```bash
cd "REPO"
printf '\n%s\n' '<secret file>' >> .gitignore
printf '\n%s\n' 'eval "$(devbox generate direnv --print-envrc)"' >> .envrc
direnv allow
devbox run secrets
devbox run <script>
devbox shell
```

The `.envrc` line applies only when the user chose direnv and REPO had a `.envrc` before Step 4.

Inside `devbox shell`, the user runs one version check per package, for example `java -version`, then `exit`.

When the user reports back: `ls -la REPO/devbox.lock` shows the lock file. With a `secrets` script, `git -C REPO check-ignore -q <file>` exits with 0 for the file it writes and `git -C REPO ls-files <file>` prints nothing. Otherwise the file is committable: print the fix before anything else. Ask for errors. A failing line in `devbox.json` goes back to Step 4 with the full content again.

## Step 6: Clean up

Goal: the old mechanism is gone and the new files are committed.

Check first: `git -C REPO status --short`, `ls -la SCRIPT`, `grep -l run-repo-script.sh HOOKS/*`.

Print, with only the lines that apply:

```bash
cd "REPO"
git rm .orgavision.dev
rm -f "HOOKS/post-checkout" "HOOKS/post-merge"
rm -f "GITDIR/.orgavision.dev.sha"
direnv allow
devbox run secrets
git add devbox.json devbox.lock .envrc .gitignore
git commit -m "Replace .orgavision.dev with devbox.json"
```

1. The `rm -f` hook line names only hooks that call `run-repo-script.sh`. When such a hook also does other work, print `sed -i.bak '/run-repo-script\.sh/d' "HOOKS/<hook>"` and `rm -f "HOOKS/<hook>.bak"` in its place.
2. Hooks that SCRIPT wrote, for example `pre-commit`, follow the user's choice from Step 2. With the default, the file in HOOKS stays and the `init_hook` keeps it. With `core.hooksPath`, print each hook file as a heredoc (`cat > "<file>" <<'EOF'`), then `chmod +x` and `git add` for it.
3. `git add` names only files that exist. Add `.envrc` only when this skill wrote it. Never add the file the `secrets` script writes.
4. A push is the user's choice. Never print `git push` unless the user asks.
5. `direnv allow` and `devbox run secrets` belong only to path 2 of Step 1 in a migrated repo. Each machine needs them once.

Check: the re-entry check for Step 6.

## Step 7: Final report

One table with every row from the Step 2 table, in its order: `#`, block, target, status, reason. The status is migrated, skipped by the user, or not migrated. Every row has a reason. Keep "not migrated" empty where possible.

Below the table:

1. One-time manual steps, with the command: `sudo` lines, `openUrl` targets, `devbox run secrets` on each machine.
2. Not portable rows, for example a `brew` script.
3. Old aliases that `addAlias` wrote into `~/.bash_aliases`, `~/.zprofile` or fish. `/orgavision-migration:machine` removes them.
4. Open steps, for example the push or `direnv allow` on other machines.
