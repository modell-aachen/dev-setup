# ov Core - Backend

Team id `ov-core-backend`. Requires `ov-devstack` and `ov-nexus`.

Core backend team of Orgavision.

1. `repos`: clones backend, auth-proxy, keycloak and operations.
2. `home/run_onchange_gradle-init.sh`: fetches the Gradle init script from the
   internal ci-templates repo at apply time and writes
   `~/.gradle/init.d/ov-core-backend.init.gradle.kts`. The public repo holds no
   copy. A script writes the file, so the overlap check does not see it.
3. `home/run_onchange_claude-plugins.sh`: adds the Claude marketplace
   `orgavision` with auto-update and installs `core-be@orgavision`. Needs
   `claude` and `jq` on PATH. Without either it prints a NOTE with the manual rerun
   command and exits 0.
4. A `run_onchange_` script reruns only when its own content changes. To pick
   up a ci-templates change, run
   `sh ~/.local/share/chezmoi/teams/ov/core-backend/home/run_onchange_gradle-init.sh`.
