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


## 0.9 — roadmap 481-1000 (free, supported items)

- New screens: Insights, Latency lab, Calculators, Router placement survey,
  Advanced automation, Reports center, Tags & groups, Guest mode, Router
  capabilities, Privacy & data, Advanced control, Move to a new router,
  Workday & site, Releases & support.
- Change window applies to router configuration only (Wi-Fi, DHCP, sites,
  restart). Blocking and schedules are never held, so parental rules keep
  working.
- Offline mode (NetGate) stops every outside call of the app; router control
  is local and keeps working.
- Notifications hide their text on the lock screen by default.
- Webhooks go through an outbox: retries after 30 s, 2 min, 10 min; pause all;
  critical-only; rate limit; test event with no real data.
- Skipped: guest networks, vouchers and captive portal (one SSID on this
  model), IPv6/IGMP/IPTV/VoIP/USB/QoS/Dual WAN data (not exposed by firmware),
  per-device Wi-Fi channel/MCS/MLO, APN/roaming, per-device usage, multi-user
  workspaces/approvals/accounts/MFA/sync (the app is single-user and local),
  Windows multi-window/tray/window position and phone home shortcuts (need
  extra libraries), cloud AI, battery-based collection, process/policy-only
  items, and anything paid.
