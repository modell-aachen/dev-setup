# ov Nexus

Hidden team `ov-nexus`. It has no plugin, Brewfile or repos. It writes the
Nexus credentials for Maven and Gradle from 1Password (account
`modac.1password.eu`, read at apply time with `op`).

1. `~/.m2/settings.xml` (mode 0600): Maven servers, mirror and the `env-dev`
   profile for `nexus.corp.ariadne.io`. Username and password are XML-escaped.
2. `~/.gradle/gradle.properties` (mode 0600): sets `nexusPkgReaderUsername` and
   `nexusPkgReaderPassword`. Other lines stay, each of the 2 keys appears once.

A visible team must list `ov-nexus` in `requires`, because the team is hidden.
Apply fails when `op` is missing or not signed in.
