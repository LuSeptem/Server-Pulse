# Server Pulse

English user manual · [中文说明](README.zh-CN.md)

Server Pulse is a native Windows desktop widget for watching GPU, VRAM, CPU, and memory usage on SSH servers in real time. It is not a web application: it does not need a browser and does not start a local HTTP service.

The repository seed configuration contains two SSH aliases, `3090` and `a6000`. Existing key-based SSH and `ssh-agent` setups continue to work, and the server manager can also use an ordinary account password.

Current release: **v2.1.7** · [Bilingual release notes](CHANGELOG.md)

## Tauri 2.0

The `main` branch now ships the Tauri 2 cross-platform application. The previous PowerShell/WPF implementation remains available only through the `legacy/v1.1.0` branch and `port-baseline-v1.1.0` rollback tag. The v2.0.0 targets Windows 10/11 x64 and macOS Intel/Apple Silicon; Linux desktop is out of scope.

The v2.0.0 release includes the Vue 3 + TypeScript monitor window, Pinia event state, ECharts history view, tray and secondary windows, Tokio collectors, the canonical POSIX sampler, JSON/JSONL storage, data-root migration primitives, system OpenSSH, OpenSSH config discovery and diagnostics, SSH-config-aware host-key probing, a Windows fallback for the Win32-OpenSSH `ssh-keyscan`/sntrup incompatibility, legacy Windows server-config migration, host-key confirmation and change blocking, OS-keyring and session-only password authentication, persistent framed SSH collection, retry backoff, structured start/recheck results, weighted history aggregation, and redacted error events. Windows SSH helper processes are hidden when the application is launched from Explorer, and a failed automatic or manual start is shown on its server card without aborting other servers. The build is unsigned and intended for internal testing. macOS UI behavior has not been verified on a physical Mac; macOS code is kept compile-compatible.

From the repository root:

```powershell
npm ci --prefix frontend
npm --prefix frontend run typecheck
npm --prefix frontend run test:unit
npm --prefix frontend run build
cargo test --workspace --manifest-path src-tauri/Cargo.toml
npm --prefix frontend exec -- tauri build --config src-tauri/tauri.conf.json --ci
```

Local toolchains and temporary build files can be kept under `.tmp/` (keep it in your local ignore rules); for example, a Rust toolchain installed there can be used by prepending `.tmp/cargo/bin` to `PATH` and setting `CARGO_HOME` and `RUSTUP_HOME`.

For a trusted local Windows build, exit Server Pulse and run the following from the repository root in PowerShell. The temporary directory is scoped to this shell and allows build tools to work in a Low integrity checkout.

```powershell
$env:TEMP = $env:TMP = (New-Item -ItemType Directory -Force .tmp/tmp).FullName
npm run build --prefix frontend
if ($LASTEXITCODE) { throw 'Frontend build failed' }
cargo build --release --locked --manifest-path src-tauri/Cargo.toml
if ($LASTEXITCODE) { throw 'Desktop build failed' }
.\scripts\Stage-Portable.ps1
```

If the window disappears during startup, check `icacls .\ServerPulse-Portable.exe`. An inherited Low integrity label can block writes to both the WebView2 profile and history under `%LOCALAPPDATA%`. The staging script sets Medium integrity on the portable copy only and verifies its SHA-256 against the release binary. It leaves directory permissions and existing data unchanged.

The complete scope, milestones, CI matrix, migration rules, and acceptance gates are documented in [`docs/TAURI-PORT-PLAN.md`](docs/TAURI-PORT-PLAN.md). The previous WPF implementation is a rollback/reference baseline, not a second current application.

The detailed migration notes from v1.1.0 to v2.0.0, including compatibility and rollback behavior, are maintained in [`CHANGELOG.md`](CHANGELOG.md).

## What you can do

- Watch several SSH servers in one compact, always-on-top floating window.
- Focus on each GPU's utilization, VRAM, temperature, and model name.
- Inspect CPU, system memory, and per-GPU VRAM attribution by user (displaying active process counts such as `(x2)` when >= 2); user details are hidden until you hover or click a metric.
- Watch per-filesystem disk capacity. Per-user disk attribution (daily/on-demand `find`-based scans) is **frozen** in this version for resource use; it is kept behind a code flag for a planned later removal.
- Dock the window to the left, right, or top edge, adjust its size, background opacity, and refresh interval.
- On Windows, the main monitor stays off the taskbar and out of Alt+Tab. Use the system tray to restore, hide, or exit. The tray icon uses the closest available size for the system display scale. SSH Servers and History keep their own taskbar buttons.
- Switch between dark, light, and system themes, and between Chinese, English, and system language.
- Query minute-level CPU, memory, GPU, VRAM, and temperature history.
- Choose a retention period from 1–3650 calendar days or **Never clean up**, and move the complete local data root from the History page.
- Inject a persistent server-side monitoring agent for any saved server, check its status and control it from Manage, and merge its records into local history — monitoring continues while the app is closed.

## Screenshots

The images in `demo/` are sanitized examples; host addresses and usernames are blurred.

| Dark main window | Light main window |
| --- | --- |
| ![Dark main window](demo/dark_main_ui.png) | ![Light main window](demo/light_main_ui.png) |

| SSH server manager | Add SSH server |
| --- | --- |
| ![SSH server manager](demo/manage_servers.png) | ![Add SSH server](demo/add_server.png) |

| Usage history | History details and user curves |
| --- | --- |
| ![Usage history](demo/usage_history.png) | ![History details](demo/usage_history_details.png) |

## Quick start

### Requirements

- Windows 10/11 x64 or macOS (Intel / Apple Silicon).
- An OpenSSH client available as `ssh.exe` (Windows) or `ssh` (macOS).
- A Linux remote host with `/proc`, POSIX `sh`, and `nvidia-smi`. Without NVIDIA GPUs, CPU and memory monitoring still works.

### Start the application

- **Direct Portable Run**: Double-click `ServerPulse-Portable.exe` in the repository root (standalone portable build). GitHub Releases ship only this portable executable; the Windows NSIS installer is no longer published.
  After every feature update or bug fix, rebuild the frontend and Windows desktop executable, refresh this portable file, and verify its hash matches the build output before handing it over for testing. The executable is a local artifact and is not committed to Git.
- **Development Mode**:
  ```powershell
  # Start desktop dev window
  npm run tauri dev --prefix frontend
  # Or start frontend browser preview
  npm run dev --prefix frontend
  ```
- **Build Release Bundle**:
  ```powershell
  npm run build --prefix frontend
  npm --prefix frontend exec -- tauri build --config src-tauri/tauri.conf.json --ci
  ```
  Windows builds produce the app binary used as `ServerPulse-Portable.exe` only (`bundle.targets` excludes `nsis`).
  The **Server Pulse Tauri Preview** GitHub Actions workflow can also be dispatched with `windows_only=true`; its `server-pulse-windows-x64` artifact contains the portable executable and a verified SHA-256 checksum.

Before the first run, check existing passwordless SSH aliases:

```powershell
ssh -o BatchMode=yes 3090 hostname
ssh -o BatchMode=yes a6000 hostname
```

If both commands return a hostname, open **Manage**, select the servers, and choose **Verify and apply**.

## SSH servers and authentication

Open **Manage** beside the online count in the main window, or choose **SSH servers** from the tray menu.

Candidates are merged from:

1. the existing data-root `servers.json` (including the legacy Windows `Servers` / `SshTarget` / `HostName` schema);
2. concrete, non-wildcard `Host` entries in the current user's `~/.ssh/config` and `Include` files, automatically resolved via OpenSSH `ssh -G`;
3. servers added manually in the manager.

The manager provides an **Add server** form, a **Reload** action, interactive discovered alias badges, and a **Discovered from SSH config** candidates section with one-click **+ Add to monitor** and **Import all**. Discovered aliases automatically resolve default hostnames, ports, and usernames. Passwords are never written to `servers.json`. The page shows the exact config path, discovered aliases, candidates, and any read error.

The **Monitor** checkbox controls whether a server produces a live card. A server that is not authenticated remains paused and does not block other servers.

### Authentication order

When password authentication is selected, the fixed order is:

1. a password entered for the current run only;
2. a password saved in Windows Credential Manager or macOS Keychain;
3. a key or `ssh-agent` identity.

The **Passwordless SSH** checkbox selects key/`ssh-agent` authentication with `BatchMode=yes`. Turn it off when the server needs a password. The manager can use the password only for the current run, or save it explicitly in the OS credential store.

Windows Credential Manager is built into Windows; no separate installation is needed. Credentials saved by Server Pulse are used only by Server Pulse. A normal terminal `ssh` command does not read them, and the application does not modify global OpenSSH or `SSH_ASKPASS` settings.

The password field is not saved by default. A credential is written only after you explicitly select **Save password in the OS credential store** and verification succeeds. Session-only passwords are cleared when monitoring stops, verification is cancelled, or the application exits; they are never written to server configuration, command lines, ordinary environment variables, logs, or history.

For a new host, the manager—or the first automatic monitoring start—shows the host-key algorithm and SHA256 fingerprint before writing to the application data-root `known_hosts`. The user's existing `~/.ssh/known_hosts` is read-only compatibility input. A changed fingerprint blocks the connection and is never overwritten automatically; use **Forget application key and reverify** only after checking the new fingerprint.

Each monitored server uses one long-lived SSH collection session. The remote sampler emits framed protocol-v2 snapshots over that connection. After a network failure, reconnects use backoff (5 s, 15 s, 30 s, 1 min, then 5 min) with jitter. Repeated failures enter a circuit-breaker pause and show the next retry time; **Recheck** immediately clears that pause. This avoids opening a new SSH connection on every refresh.

## Main window

### Top bar

- **Theme**: Light, Dark, or Follow system (Dark by default).
- **Language**: Chinese, English, or Follow system (Chinese is the current default).
- **Opacity**: changes only the background opacity; text, status lights, and progress bars remain clear.
- **Always on top**: the upward-arrow button toggles topmost mode.
- **Collapse mode** — use the arrow beside History or right-click the capsule to choose the mini capsule (default), edge hiding or tray only. The choice persists.
- **Refresh**: enter `1`–`300` seconds, then press Enter or leave the field.
- **History**: open the usage-history window.
- **Manage**: open SSH server management.
- **Close (×)**: close the main window. The empty title-bar area is draggable; the buttons themselves are not.

### Move, dock, and tray

With edge hiding enabled, release the panel within 12 logical pixels of the left, right or top edge, or drag past it. The panel snaps back inside the work area even if you pause before releasing the mouse.

- The expanded monitor has 16 px rounded corners with transparent cutouts. Drag an empty area of the title bar to move it.
- The default startup view is a draggable mini capsule. Drag its left grip, click the counts to expand, or hover for details. The panel opens at the capsule on its current display and shifts inward to fit the work area. Clicking another window returns the capsule to its last position.
- Counts show online/monitored servers and idle/detected GPUs on online monitored servers. Idle requires complete process attribution, no compute processes, utilization below 5% and less than 512 MiB of used VRAM. Missing required data never counts as idle. Amber indicates incomplete connectivity, no online servers or shortcut registration failure.
- On Windows, `Alt + Shift + S` toggles the panel. Change the letter or disable the shortcut in the collapse menu. If registration fails, use the capsule or tray.
- In edge mode, drag to the left, right or top edge. Leaving the panel for 800 ms collapses it to a green grip measuring 10 × 80 logical pixels. A transparent, clickable margin of one logical pixel protects the rounded border from clipping at fractional display scales. Click or hover for 350 ms to expand. Dragging across it does not trigger hover. If you lose sight of the grip, click the tray icon or use the shortcut. The panel stays open until the pointer enters and leaves it.
- Use `—` or `Esc` to collapse in the selected mode (nearest supported edge when undocked). Use `×` to exit. Left-click the tray icon to expand or right-click for show, hide and exit.

### Scrolling

- The title bar (window controls) and the online-count/interval row stay pinned at the top of the window. When the server cards no longer fit, only the card list scrolls inside the window, so minimize/close remain reachable at any scroll position (v2.1.3).

## Metrics and user details

- **CPU** is the whole-server CPU percentage.
- **MEM** shows the percentage plus used/total memory (total), for example `73.0% · 92.2 / 125.5 GB`. Used memory is `MemTotal - MemAvailable` from `/proc/meminfo`: reclaimable page cache is excluded, while unreclaimable shared/tmpfs memory is counted as used (so the card can be higher than the `used` column of `free`, which classifies shared memory as cache).
  The sampler prefers per-user systemd slices with readable `memory.stat` counters. It adds `anon` and `shmem` on cgroup v2 or `total_rss` and `total_shmem` on v1, excluding ordinary file cache. Charges follow the slice, which may differ from a process UID or file owner. Services outside user slices and other differences remain under system/unattributed. A single parent `user.slice` is insufficient. When user counters are missing, the sampler uses process PSS and marks estimates when it falls back to `RssAnon` or RSS. Shared pages can then be counted repeatedly. The popup reports excess over host usage without rescaling. Existing remote agents require redeployment to use the updated sampler.
- In the live **MEM** popup, select **SHM** to see allocated space for regular files under `/dev/shm` by owner, including unmapped files. Hard links count once. Deleted files and other mounts are excluded. These values can overlap PSS and are displayed separately. Each scan uses GNU `find` with a two-second `timeout`. Incomplete scans show partial or unavailable results. SHM is live only.
- Disk usage is available under **全部磁盘** below the GPU cards; the separate **DISK** summary box is removed.
- **GPU** cards show the model, utilization, used/total VRAM, and temperature.
  If a failed GPU causes `nvidia-smi`'s bulk query to fail, the sampler retries individually by the indices reported by `nvidia-smi -L` and keeps all readable GPUs. Index selection also avoids UUID lookup failures caused by another inaccessible device. The server card reports partial or unavailable GPU data instead of silently hiding a driver failure. An inaccessible GPU still requires server-side driver/hardware diagnosis.
  GPU collection regression checks run with `sh tests/sampler-gpu.test.sh` (POSIX shell or Git Bash).
  Temporary-storage regression checks run with `sh tests/sampler-temp.test.sh`; GPU metrics remain available when temporary files cannot be created, and attribution uses a writable fallback directory when available.
  SSH host-key tests use process IDs and atomic sequence numbers for temporary fixture names, preventing parallel tests from sharing files when clock timestamps coincide.
  The sampler tries the configured `TMPDIR`, `/tmp`, then `/dev/shm`, checking that the selected directory accepts file writes. GPU metric queries use memory rather than temporary files; if every temporary location is unavailable, GPU cards still update while user attribution is marked unavailable. Temporary workspaces are private and removed after each sample. This fallback does not free space on a full server filesystem.
  Per-user VRAM details also retry process queries per readable GPU when a bulk query fails; regression checks cover user totals, process counts, empty devices, and failures isolated to one device.
  Live snapshots and server-side history use independent attribution status per GPU. Unavailable detail popups report a collection failure instead of implying that no user is using the GPU.
  Memory attribution regression checks run with `sh tests/sampler-memory.test.sh`.

Hover a CPU, MEM, or per-card VRAM value/progress bar to preview user attribution. Click to pin the panel; click the same metric again, click empty space, or press `Esc` to close it. Clicking another metric replaces the pinned panel. The first eight users by current usage are shown, with **System / unattributed** always listed separately at the end.

Below the GPU cards the disk section lists every real filesystem (snap/squashfs loop mounts and other virtual filesystems such as tmpfs/overlay are excluded automatically): click **All disks** to expand it (or collapse it again), where each mount row shows its percentage and used/total capacity formatted to two decimal places (e.g. `85.91% · 1.54 / 1.79 TB`), and a progress bar.

**Per-user disk attribution is frozen.** The hover/click per-user disk attribution panel, the on-demand **Scan now** button, the daily `find`-based scanner, and the per-user disk curves in History are all switched off behind a code flag (`DISK_ATTRIBUTION_FROZEN`) because the scanner is heavy on memory and disk on the remote server. The feature is kept in the codebase for a planned later removal rather than deleted. Existing attribution history files are preserved untouched; only new scans and new record pulls are suppressed. To re-enable, flip the flag in both the Rust and frontend layers (see `docs/DEVELOPMENT.md`).

Attribution status can be **ok**, **partial**, or **unavailable**. Permission problems are reported explicitly and are never displayed as zero usage.

## History, curves, and storage

Click the prominent **History** button. The default query is the most recent hour. Start and end fields accept year, month, day, hour, and minute independently; invalid or out-of-range values are marked with a red border and `!`.

History supports:

- Independent visibility switches for GPU, VRAM, and temperature curves;
- A disk view with one usage-percent curve per mount (the per-user stepped GB curves are frozen along with the per-user disk attribution feature);
- Minute-level hover markers with the complete timestamp and all metrics from that minute;
- Total system memory in the per-server RAM chip and in memory hover/pin details, for example `55.1% / 48.2% · 128 GB` (older records without a total omit the detail);
- Click-to-pin detail panels and double-click-to-unpin behavior;
- Up to three selected user curves per chart, with stable colors and removable labels;
- Gaps for missing monitoring data instead of connecting points across the gap;
- Mixed reading of legacy JSON and the append-only JSONL format on the same date.

The window appears immediately; the initial query runs at background priority after the window is shown. Queries parse only the requested minute window instead of the whole day files, so opening History and switching time ranges stay responsive even with long retention.

Recording granularity differs from the live refresh: server cards update at the configured sampling interval, but local history appends **at most one record per server per UTC minute**, keeping day files small no matter how fast you sample. History queries stream day files with a timestamp prefilter instead of materializing every record. (The periodic disk-attribution refresh in every window is off while per-user disk attribution is frozen.)

### Local history layout

History stays on the current Windows user's machine. The default data root is `%LOCALAPPDATA%\\ServerPulse\\`. The first visit to History asks you to save a policy, preselecting 7 days. The query range has no separate maximum; an interval earlier than retained data simply reports that no records are available.

```text
%LOCALAPPDATA%\\ServerPulse\\
├─ settings.json           # UI, refresh, and retention settings
├─ servers.json            # server list; no passwords
├─ known_hosts             # application-owned host keys; user known_hosts is never modified
├─ error.log               # local error summary
└─ history\\
   ├─ yyyy-MM-dd.v2.jsonl  # new format: one appended minute record per line
   ├─ yyyy-MM-dd.json      # legacy format; still read
   └─ attribution\\
      └─ yyyy-MM-dd.jsonl  # one disk-attribution line per mount per scan (UTC date files; frozen — preserved, no new writes)
```

Storage rules:

- New records append to `yyyy-MM-dd.v2.jsonl` using UTC `Z` timestamps and UTC file dates. A History query accepts a local calendar date, converts it to a UTC range, and displays matching timestamps in local time. Retention is calendar-day based and accepts 1–3650 days; **Never clean up** disables automatic deletion.
- Corrupt or out-of-range settings return safely to the unconfigured state and ask for confirmation on the next History visit; they do not stop the main monitor.
- Saving History settings applies retention, Never clean up, and cleanup-paused state together. Invalid input stays in the dialog and does not stop monitoring.
- Legacy JSON and new JSONL can be queried together; old files are not migrated or deleted.
- Duplicate records for the same minute are merged using valid-sample counts. A user absent from an available sample contributes zero; unavailable samples are excluded from that resource's denominator. Legacy records without user fields create a curve gap, not a false zero.
- Disk-attribution records are deduplicated by `(serverId, mount, scannedAt)` when merged, so repeated merges are idempotent. Records contain only uid, username, bytes used, and the mount path — never PIDs, process names, command lines, or passwords. (Frozen: no new attribution records are written while the feature is frozen; existing files are preserved.)
- Cleanup handles both `.json` and `.v2.jsonl`. Removing the `history` folder removes records only, not UI settings or server configuration.
- Files contain UID, username, and minute aggregates, never PIDs, process names, command lines, or passwords.

History can contain sensitive operational information. Never commit `%LOCALAPPDATA%\\ServerPulse\\history` or any live `servers.json` to a public repository.

### Data-root settings, migration, and fallback

The **History settings** path is the complete data root, not only the `history` subfolder. Environment variables such as `%LOCALAPPDATA%` are accepted. The path must be a local absolute path; relative paths and UNC network paths are rejected. Missing directories are created and read/write access is tested before saving.

Changing the path first flushes the current minute, pauses new history writes, and shows a migration summary. If the destination contains matching names, choose overwrite, automatic merge, or cancel; cancel is the default. Overwrite creates a backup first. Automatic merge de-duplicates identical JSON/JSONL records, keeps conflicting minute records, and appends `error.log`. A successful migration renames the old root to a timestamped backup and atomically updates:

```text
%LOCALAPPDATA%\\ServerPulse.location.json
```

This pointer stores only the preferred/active root and synchronization state. Windows credentials are not migrated. If a preferred root disappears or loses permission, the current run explicitly falls back to the default root and asks you to choose again; it never silently switches to an unknown directory.

## Server-side monitoring

For a saved server you can inject a small agent that keeps sampling and recording even while the application is closed, the laptop sleeps, or the network drops. The agent runs as your login user on the server (no root, no systemd, no crontab) and stores records under `~/.serverpulse/`:

```text
~/.serverpulse/
├─ agent.sh               # self-contained POSIX sh agent (generated)
├─ scan.sh                # disk-attribution scanner (frozen — no longer deployed or scheduled)
├─ config                 # interval, retention days, scan switch and hour (frozen — always written off), server identity
├─ state/                 # pid/heartbeat files plus scan.lock / scan.status for the scanner
├─ attribution/yyyy-MM-dd.jsonl  # one disk-attribution line per mount per scan (frozen — preserved, not pruned or re-pulled)
├─ records/yyyy-MM-dd.v2.jsonl  # minute records, same format as local history (UTC timestamps)
└─ agent.log              # agent output; the scanner appends to scan.log
```

Open **Manage** and use the server-side monitoring row under each server:

- **Status badge**: Running, Stale (process alive but heartbeat expired), Stopped, Not installed, or Unknown.
- **Inject** writes the agent and starts it detached from the SSH session; it keeps running when the app exits or the connection drops. Injecting again while it is running is a no-op.
- **Stop** sends TERM (KILL after a grace period); **Restart** rewrites and restarts the agent; **Uninstall** stops it and removes `~/.serverpulse` (records included — merge them first if you still need them).
- **Configure** sets the sample interval (1–3600 s), server-side retention in days (1–3650), and whether a stopped agent is re-injected automatically when the app starts. (The daily disk-attribution scan switch and hour are hidden while the per-user disk attribution feature is frozen; the scan is always written disabled into the agent config.)
- **Merge records** pulls the server-side records, keeps their UTC `Z` timestamps and UTC file-date partitions, and merges them into local history. Local-date history queries and chart labels convert matching instants to the local timezone. Per-user CPU, memory, and per-GPU VRAM attribution is preserved whenever the server sample contains it; unavailable or partial collection remains explicit. For a minute that exists on both sides, the record with more online samples wins; a tie keeps the local record. An incremental cursor avoids re-pulling merged minutes, and **Merge all** does this for every configured server. Bulk history pulls have a dedicated 120-second operation deadline; Agent status and control commands retain the shorter interactive SSH deadline. The merge dialog can also delete the merged server-side files afterwards (off by default; the agent itself prunes records older than the configured retention).
- The History settings panel has **Auto-merge server records on startup** (off by default).

Notes and limits:

- The agent writes UTC minute timestamps; local history retains UTC storage and converts instants only for local-date queries and display, so timezone differences between the server and your machine are handled.
- After updating Server Pulse, use **Restart** or **Inject** once for an existing server-side agent so it receives the current aggregation script. While per-user disk attribution is frozen, every agent config write goes out with the scan disabled — an existing agent deployed with an older scan-enabled config keeps its behavior until you run **Restart**, **Inject**, or save the config once in Manage; afterwards the daily `find`-based scan is never scheduled again. Previously generated records cannot be retroactively reconstructed with user details.
- A server reboot stops the agent (it is a plain user process). The badge shows Stopped; re-inject manually or enable auto-restore in Configure.
- Records contain the same data as local history — UIDs, usernames, and minute aggregates — never PIDs, process names, command lines, or passwords. Disk-attribution records additionally contain the mount path (operational information) and per-user bytes used.
- The server needs POSIX `sh`, `awk`, `/proc`, and optionally `nvidia-smi` — the same requirements as live monitoring. (The frozen disk scanner additionally needed `find`, `df`, and `nice`/`ionice`/`timeout` when available; it no longer runs.)

## Local configuration

```text
%LOCALAPPDATA%\\ServerPulse\\
├─ settings.json       # theme, language, position, size, refresh, retention
├─ servers.json        # current server list; no passwords
├─ known_hosts         # application-owned host keys; user known_hosts is read-only
├─ history\\            # minute history
│  └─ attribution\\     # mirrored disk-attribution records (UTC date files; frozen — preserved, no new writes)
└─ error.log           # UI/history error summary
```

Persistent passwords are stored by Windows Credential Manager or macOS Keychain under a normalized `username@host:port` identity, not in these JSON files. The repository `config/servers.json` is only a first-run seed and contains no password.

## Repository layout

```text
server_monitoring/
├─ ServerPulse-Portable.exe # optional local portable build
├─ assets/                  # SVG/ICO icons
├─ config/                  # first-run seed configuration
├─ frontend/                # Vue 3 + TypeScript UI
├─ src-tauri/               # Tauri shell and platform-independent Rust crates
├─ assets/serverpulse-sample.sh # canonical LF-only remote sampler
├─ assets/serverpulse-scan.sh   # canonical LF-only disk-attribution scanner (frozen — retained for later removal)
├─ tests/fixtures/          # protocol and history golden fixtures
├─ tests/                   # automation and mock SSH
├─ docs/DEVELOPMENT.md      # contributor/developer documentation
├─ docs/TAURI-PORT-PLAN.md  # Tauri cross-platform port plan
├─ CHANGELOG.md             # bilingual version history and release notes
├─ README.md                # English user manual
└─ README.zh-CN.md          # Chinese user manual
```

## Troubleshooting

**A server is offline.** Run `ssh -o BatchMode=yes <alias> hostname` and check the alias, key, VPN, jump host, and host fingerprint. One failed server does not block the others.

**The application connects to the wrong address for an SSH alias.** When the current user's `%USERPROFILE%\.ssh\config` exists, the application passes that file explicitly to `ssh`, `ssh -G`, and the Windows host-key probe. Verify the resolved target with `ssh -F "$env:USERPROFILE\.ssh\config" -G -p 22 <user>@<alias>` and check its `hostname` line, then close older instances before launching the rebuilt portable executable.

**GPU count is zero.** Run `nvidia-smi` on the remote host. CPU and memory collection does not require NVIDIA tools.

**User attribution is partial.** `/proc` or NVIDIA process visibility may be restricted, or a process may have exited between samples. The aggregate metric remains available and the attribution status is shown.

**Will a saved password be used by terminal SSH?** No. It is available only to Server Pulse; terminal `ssh` continues to use its own keys, agent, or interactive password flow.

**The window is hidden.** Click the tray icon or use the configured global shortcut.

**A terminal window appears when launching the application.** Use the generated `ServerPulse-Portable.exe` or `serverpulse-tauri.exe` from Explorer or a shortcut. The release build and its Windows SSH/host-key helper processes use the GUI/no-console configuration; if it was started by typing the command in Windows Terminal, that parent terminal remains open by design.

**A monitored card stays stopped at startup.** The application resolves SSH aliases with `ssh -G` before running `ssh-keyscan`, so the probe uses the configured hostname and port. On affected Windows OpenSSH builds, if `ssh-keyscan` reports `choose_kex: unsupported KEX method sntrup761x25519-sha512@openssh.com`, the application retries the host-key probe through `ssh.exe` with a temporary known-hosts file. If probing or IPC still fails, the card changes to `offline` and shows the error instead of silently aborting startup; check the SSH alias, VPN, jump host, and host fingerprint.

**Recheck stays in progress.** Recheck uses the same structured result as Start. A new or changed host key opens the fingerprint confirmation dialog; a probe or SSH error changes the card to `offline` with the failure detail.

**The main window says no servers are selected while Manage shows checked servers — or a checkbox change in Manage only appears in the main window after a restart.** Main and Manage are separate webviews. The application registers the cross-window `servers-changed` event before loading SSH configuration and ignores an older initial server-list response, so a selection saved during startup is not lost. All Tauri event names must avoid dots (Tauri 2 only allows alphanumerics, `-`, `/`, `:`, `_`) — dotted names are rejected on `listen` and silently dropped on `emit`, which would break cross-window sync. Close an older running instance and start the rebuilt portable executable once.

**SSH aliases are not listed.** Open **Manage** and press **Reload**. Check the displayed config path, detected aliases, and read error. The application reads concrete `Host` entries from `~/.ssh/config` and simple `Include` files; wildcard-only entries are intentionally skipped.

**How should I report a problem?** Include the app version, Windows version, EXE/script mode, reproduction steps, and a sanitized `error.log`. Never upload history, passwords, private keys, real host addresses, or user lists.

## Development

Architecture, collection protocol, history format, building, testing, security boundaries, and the release checklist are in [`docs/DEVELOPMENT.md`](docs/DEVELOPMENT.md). End users only need this manual.

The cross-platform (Tauri) port plan is in [`docs/TAURI-PORT-PLAN.md`](docs/TAURI-PORT-PLAN.md).

Local agent instructions in `AGENTS.md` are kept outside version control and are not included in published source snapshots.

## License

This project is licensed under the MIT License. See [`LICENSE`](LICENSE) for the complete text.
