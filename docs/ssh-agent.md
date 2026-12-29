# SSH keys with 1Password

`~/.ssh/config` sends every SSH login to the 1Password SSH agent. The private
keys stay in 1Password and never become files on disk. `chezmoi setup ssh`
creates two keys in the `Employee` vault: `SSH-Key Gitlab` and `SSH-Key Github`.

For each login, `ssh` asks the agent for a signature. 1Password decides whether
to ask you first. The settings on this page decide how often it asks.

## How a request is approved

```mermaid
sequenceDiagram
  participant P as App (terminal, IDE, Orca)
  participant S as ssh
  participant A as 1Password SSH agent
  participant Y as You
  P->>S: git fetch
  S->>A: sign with "SSH-Key Gitlab"
  opt 1Password is locked
    A->>Y: unlock 1Password
    Y->>A: Touch ID or password
  end
  opt no stored approval for this app and this key
    A->>Y: allow this app to use "SSH-Key Gitlab"?
    Y->>A: approve
  end
  A->>S: signature
  S->>P: connected to gitlab.com
```

1. An approval covers one key for one app. The app is the program that
   started `ssh`, for example your terminal, IntelliJ or Orca.
2. GitLab and GitHub use two different keys. A new app can therefore ask twice.
3. The prompt names the app and the key. It shows no host, no repo and no
   command.
4. A prompt opens only while the requesting app is in front. Otherwise
   1Password puts a dot on its menu bar icon, and its menu shows "SSH request
   waiting".
5. While 1Password is locked, every request asks you to unlock it first.

## Settings

The settings are in 1Password under **Settings → Developer**, in the advanced
settings of the SSH agent.

| Setting | Choices | Default |
| --- | --- | --- |
| Ask approval for each new | application; application and terminal session; request | application |
| Remember key approval | Until 1Password locks; Until 1Password quits; For a set amount of time (4, 12 or 24 hours) | Until 1Password locks |
| Display key names when authorizing connections | on; off | off |

### Ask approval for each new

1. "application" asks once per app and key.
2. "application and terminal session" also asks for every new terminal tab.
   This counts the tabs of terminal apps and the terminals inside an IDE. This
   choice causes the most prompts.
3. "request" asks for every single SSH login. "Remember key approval" is then
   not available.

### Remember key approval

This setting decides how long 1Password keeps an approval.

1. "Until 1Password locks" is the default. Every lock deletes all approvals.
   With auto-lock after a few idle minutes, the same app asks many times a day.
2. "Until 1Password quits" deletes the approvals when 1Password quits. The
   1Password docs name only quitting, so a lock probably keeps them.
3. "For a set amount of time" keeps approvals for 4, 12 or 24 hours. They stay
   while 1Password is locked.

Every choice still asks you to unlock a locked 1Password. Two settings under
**Settings → Security** decide how often it locks:

1. "Lock after the device is idle for"
2. "Lock when device locks or sleeps"

### Display key names when authorizing connections

When this is off, the prompt shows a shortened key fingerprint. When it is on,
the prompt names the key, for example `SSH-Key Gitlab`. 1Password then stores
the titles of your SSH key items unencrypted on disk. The titles hold no secret.

### Approve for all applications

The prompt has a checkbox "Approve for all applications". When you tick it,
every app of your macOS user can use this key. The approval lasts as long as
"Remember key approval" says.

## Recommended settings

The old setup kept the keys as files in `~/.ssh`. Every app of your user could
use them without a prompt, and that access was accepted. These settings come
close to it:

1. Ask approval for each new: application.
2. Remember key approval: For a set amount of time, 24 hours.
3. Display key names when authorizing connections: on.
4. At the first prompt for each key, tick "Approve for all applications".

You then approve each key once a day. A locked 1Password still asks for an
unlock. With "Until 1Password quits" in step 2, approvals last until the next
quit or restart.

Any app could copy the old key files. With the agent, an app gets signatures
only while an approval lasts, and the private key never leaves 1Password.

## Option: key files in ~/.ssh

This option restores the behavior of the old setup for GitLab and GitHub. ssh
reads both keys from files in `~/.ssh` and never asks 1Password. No approval
prompt appears for these two hosts.

It has four costs:

1. The private keys lie unencrypted in `~/.ssh`. Every process of your user can
   read and copy them, and backups such as Time Machine contain them.
2. 1Password and `~/.ssh` hold two copies of each key. After you replace a key
   in 1Password, export it again.
3. Each machine needs its own export.
4. The key files never go into your personal repo or any other repo.

Steps:

1. Export both keys. `op read --out-file` writes each file with mode 0600.

   ```bash
   op read --account modac.1password.eu --out-file ~/.ssh/id_ed25519_gitlab \
     "op://Employee/SSH-Key Gitlab/private key?ssh-format=openssh"
   op read --account modac.1password.eu --out-file ~/.ssh/id_ed25519_github \
     "op://Employee/SSH-Key Github/private key?ssh-format=openssh"
   ```

2. Put these two blocks into a file in `~/.ssh/config.d/`. With a personal repo,
   that is `~/.ssh/config.d/hosts` (see [customizing.md](customizing.md)).
   Without one, create a local file such as `~/.ssh/config.d/key-files`. If a
   `Host gitlab.com` or `Host github.com` block exists already, change it
   instead of adding a second one.

   ```
   Host gitlab.com
       IdentityFile ~/.ssh/id_ed25519_gitlab
       IdentitiesOnly yes
       IdentityAgent none

   Host github.com
       IdentityFile ~/.ssh/id_ed25519_github
       IdentitiesOnly yes
       IdentityAgent none
   ```

   `~/.ssh/config` includes `~/.ssh/config.d/*` above its `Host *` block. ssh
   keeps the first value it reads for each option, so `IdentityAgent none`
   wins over the 1Password agent.

3. Test both hosts. `ssh -T git@gitlab.com` and `ssh -T git@github.com` greet
   you by name, and 1Password shows no prompt.

Keep the 1Password SSH agent on. `chezmoi setup ssh` checks it, and all other
hosts still use it.

To undo the option, delete the two `Host` blocks and both key files.

## Further reading

1. [1Password: SSH agent authorization](https://www.1password.dev/ssh/agent/authorization/)
2. [1Password: SSH agent security](https://www.1password.dev/ssh/agent/security/)
3. [1Password: auto-lock](https://support.1password.com/unlock-auto-lock/)
