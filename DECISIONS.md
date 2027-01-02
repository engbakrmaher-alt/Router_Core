# Router Core – design decisions

Short log of why the app works the way it does (roadmap item 480).

| Decision | Why |
|---|---|
| Flutter, one code base for Android, Windows and iOS | Same look and logic everywhere; built free on GitHub Actions. |
| One adapter per router model (`RouterAdapter`) | Each brand has its own admin API; the UI never talks to a router directly. |
| `SafeRouter` wrapper | Read-only mode, one change at a time, and an automatic snapshot before risky edits, for every router. |
| Router password only in the system's secure storage | Never in logs, backups, reports or the local API. |
| Diagnostics log keeps a whitelist of fields | A shared log can't leak passwords, tokens or session ids (tested). |
| Schedules and family rules run in the app | The ZLT S50 firmware has no parental or speed-limit pages; the Windows copy can stay on as the "brain". |
| Usage from the router's own counter, with resets handled | The router reports WAN totals only, not per device. Estimates are labelled as such. |
| Local API is read-only, token per client, tokens hashed and expiring | Lets Home Assistant read status without any way to change the router. |
| Webhooks signed with HMAC-SHA256 | The receiver can check a message really came from this app. |
| Updates through GitHub Releases, opened in the browser | Free; no auto-install. Code-signing certificates cost money, so installers are unsigned. |
| No cloud server | Everything stays on the user's devices; remote control uses the user's own Telegram bot. |
| Features a model lacks are listed as "not available", not hidden | Users see why something is missing (roadmap 200). |
