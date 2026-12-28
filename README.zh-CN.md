# Server Pulse

[English](README.md) · 中文说明

Server Pulse 是一个 Windows 原生桌面浮窗，用来实时查看 SSH 服务器的 GPU、显存、CPU 和内存占用。它不是网页应用，不需要浏览器，也不会在本机启动 HTTP 服务。

仓库种子配置默认提供 `3090` 和 `a6000` 两个 SSH 别名。已有的密钥免密登录和 `ssh-agent` 配置可以继续使用，也可以在服务器管理窗口中使用普通账户密码。

当前版本：**v2.1.6** · [中英双语更新说明](CHANGELOG.md)

可手动运行 GitHub Actions 的 **Server Pulse Tauri Preview** 工作流并设置 `windows_only=true`；`server-pulse-windows-x64` 产物包含便携版 exe 及经过核对的 SHA-256 校验文件。

## Tauri 2.0

`main` 分支现在提供 Tauri 2 跨平台应用。旧版 PowerShell/WPF 实现仅通过 `legacy/v1.1.0` 分支和 `port-baseline-v1.1.0` 回滚标签保留。v2.0.0 目标为 Windows 10/11 x64 与 macOS Intel/Apple Silicon；Linux 桌面端不纳入当前版本。

v2.0.0 已包含 Vue 3 + TypeScript 监控浮窗、Pinia 事件状态、ECharts 历史页、托盘与次级窗口、Tokio 采集任务、canonical POSIX 采样脚本、JSON/JSONL 存储、数据根目录迁移基础能力、系统 OpenSSH、OpenSSH 配置别名发现与诊断、针对 Windows OpenSSH `ssh-keyscan`/sntrup 兼容性问题的主机密钥探测回退、旧版 Windows 服务器配置兼容、主机指纹确认与变更阻断、系统凭据库与仅本次会话密码、持久化分帧 SSH 采集、重试退避、按分钟加权历史聚合和脱敏错误事件。构建产物未签名，仅用于内部测试。macOS 窗口行为尚未在真实 Mac 上验证，但代码保持可编译兼容。

在仓库根目录执行：

```powershell
npm ci --prefix frontend
npm --prefix frontend run typecheck
npm --prefix frontend run test:unit
npm --prefix frontend run build
cargo test --workspace --manifest-path src-tauri/Cargo.toml
npm --prefix frontend exec -- tauri build --config src-tauri/tauri.conf.json --ci
```

本地工具链与临时构建文件可以放在 `.tmp/` 下（请加入本地忽略规则）；例如放在其中的 Rust 工具链可通过把 `.tmp/cargo/bin` 加入 `PATH` 并设置 `CARGO_HOME`、`RUSTUP_HOME` 来使用。

对于可信的本地 Windows 构建，请先退出 Server Pulse，然后在仓库根目录的 PowerShell 中执行以下命令。临时目录仅对当前 shell 生效，以便构建工具能在带有 Low 完整性标签的检出目录中工作。

```powershell
$env:TEMP = $env:TMP = (New-Item -ItemType Directory -Force .tmp/tmp).FullName
npm run build --prefix frontend
if ($LASTEXITCODE) { throw 'Frontend build failed' }
cargo build --release --locked --manifest-path src-tauri/Cargo.toml
if ($LASTEXITCODE) { throw 'Desktop build failed' }
.\scripts\Stage-Portable.ps1
```

如果启动时窗口消失，请检查 `icacls .\ServerPulse-Portable.exe`。继承的 Low 完整性标签会阻止写入 `%LOCALAPPDATA%` 下的 WebView2 配置和历史记录。打包脚本仅对便携版副本设置 Medium 完整性并校验其 SHA-256，不改变目录权限和已有数据。

完整范围、里程碑、CI 矩阵、迁移规则和验收门槛见 [`docs/TAURI-PORT-PLAN.md`](docs/TAURI-PORT-PLAN.md)。旧版 WPF 仅作为回滚/对照基线，不是第二套当前应用。

从 v1.1.0 到 v2.0.0 的详细迁移说明、兼容性和回滚行为见 [`CHANGELOG.md`](CHANGELOG.md)。

## 功能概览

- 在一个紧凑、可置顶的浮窗中同时查看多台 SSH 服务器。
- 重点显示每张 GPU 的型号、利用率、显存占用和温度。
- 查看 CPU、系统内存和逐卡显存的用户归属（多进程占用时显示活跃进程数如 `(x2)`）；用户明细默认隐藏，悬停预览、单击固定。
- 查看各文件系统的磁盘容量。按用户的磁盘归属（每日/手动 `find` 扫描）因占用内存和磁盘较多，在本版本中**冻结**：代码保留在功能开关之后，计划后续下架。
- 窗口可以贴到左侧、右侧或顶部自动隐藏，并可调节尺寸、背景透明度和刷新间隔。
- 在 Windows 上，监控浮窗不出现在任务栏或 Alt+Tab 列表中，可从系统托盘恢复、隐藏或退出。托盘图标按系统缩放比例选用最接近的尺寸。服务器管理和历史窗口保留各自的任务栏按钮。
- 支持暗色、亮色、跟随系统主题，以及中文、English、跟随系统语言。
- 打开记录窗口查询 CPU、MEM、GPU、显存和温度的分钟级历史曲线。
- 在记录页设置 1–3650 个自然日的保留期限，或选择“永不清理”，并迁移完整的数据根目录。
- 为任意已保存服务器注入常驻的服务器端监控代理，在“管理”中检测状态并控制启停，把服务器端记录合并进本地历史——应用关闭时监控仍持续。它和本地实时采集互不依赖，同一分钟双方都有记录时按有效样本数去重合并。

## 界面预览

以下截图来自 `demo/`，主机地址和用户名已做脱敏处理。

| 暗色主界面 | 亮色主界面 |
| --- | --- |
| ![暗色主界面](demo/dark_main_ui.png) | ![亮色主界面](demo/light_main_ui.png) |

| SSH 服务器管理 | 添加 SSH 服务器 |
| --- | --- |
| ![SSH 服务器管理](demo/manage_servers.png) | ![添加 SSH 服务器](demo/add_server.png) |

| 历史记录 | 历史详情与用户曲线 |
| --- | --- |
| ![历史记录](demo/usage_history.png) | ![历史详情](demo/usage_history_details.png) |

## 快速开始

### 环境要求

- Windows 10/11 x64 或 macOS (Intel / Apple Silicon)。
- 本机可以调用 OpenSSH 客户端 `ssh.exe`（Windows）或 `ssh`（macOS）。
- 远端 Linux 提供 `/proc`、POSIX `sh` 和 `nvidia-smi`。没有 NVIDIA GPU 时，CPU 和内存仍可监控。

### 启动与运行

- **便携版直接运行**：双击根目录的 `ServerPulse-Portable.exe`（已编译的独立便携版）。GitHub Release 仅提供该便携版，不再发布 Windows NSIS 安装包。
- **开发模式**：
  ```powershell
  # 启动 Tauri 桌面开发窗口
  npm run tauri dev --prefix frontend
  # 或仅启动前端浏览器预览
  npm run dev --prefix frontend
  ```
- **生产构建**：
  ```powershell
  npm run build --prefix frontend
  npm --prefix frontend exec -- tauri build --config src-tauri/tauri.conf.json --ci
  ```
  Windows 构建只产出用于 `ServerPulse-Portable.exe` 的应用二进制（`bundle.targets` 已排除 `nsis`）。

首次运行前可以验证现有免密配置：

```powershell
ssh -o BatchMode=yes 3090 hostname
ssh -o BatchMode=yes a6000 hostname
```

命令能返回主机名后，打开“管理”，勾选服务器并点击“验证并应用”。

## SSH 服务器与认证

点击主窗口在线统计右侧的“管理”，或右键托盘图标选择“SSH 服务器”。候选服务器来自数据根目录中的 `servers.json`（兼容旧版 Windows 的 `Servers` / `SshTarget` / `HostName` 格式）、当前用户 `~/.ssh/config` 中不含通配符的 `Host` 及 `Include` 包含文件（通过系统 `ssh -G` 解析用户与端口），以及管理窗口手动添加的服务器。

管理窗口现在提供“添加服务器”、“重新加载”、可点击预填的别名标签，以及“SSH 配置发现候选”列表，支持单键“+ 加入监控”与“全部导入”。页面会显示实际配置路径、已发现别名、候选服务器及读取错误；密码只通过主进程的一次性本地通道使用，不会写入 `servers.json`。

“监视”复选框决定服务器是否生成实时卡片。缺少认证的服务器保持暂停，不会阻塞其他服务器。

### 固定认证顺序

1. 仅用于本次运行的会话密码；
2. Windows 凭据管理器或 macOS Keychain 中已保存的密码；
3. 使用密钥或 `ssh-agent` 的免密身份。

“免密 SSH”选项会使用密钥或 `ssh-agent`，并以 `BatchMode=yes` 连接。需要密码时关闭该选项；密码可以只在当前运行中使用，也可以明确保存到系统凭据库。

Windows 凭据管理器是 Windows 自带的安全存储，不需要安装。Server Pulse 保存的凭据只供本程序使用，普通终端中的 `ssh` 不会读取，也不会修改全局 OpenSSH 或 `SSH_ASKPASS` 配置。

密码框默认不保存密码。只有明确勾选“存入系统凭据库”并且验证成功后才会写入凭据。未保存的密码在停止监控、取消验证或退出程序时清除，不写入服务器配置、命令行、普通环境变量、日志或历史文件。

管理页保存服务器或首次自动启动监控遇到未知主机时，程序会显示主机密钥算法和 SHA256 指纹，确认后才写入应用数据根目录的 `known_hosts`。用户现有的 `~/.ssh/known_hosts` 只读兼容，不会被修改。指纹变化会严格阻断，不会自动覆盖；确认新指纹前应先检查并使用“忘记应用密钥并重新验证”。

每台服务器维持一个长期 SSH 采集会话，远端在同一连接中连续输出带边界的协议 v2 采样帧。网络断线后按 5 秒、15 秒、30 秒、1 分钟、5 分钟并加入随机抖动进行退避；连续失败会熔断并显示下次重试时间，点击“重新检测”可立即解除暂停，避免每次刷新都建立新连接。

记录粒度与实时刷新相互独立：服务器卡片按所选采样间隔更新，但本地历史**每台服务器每个 UTC 分钟最多落盘一条记录**，无论采样多快都不会让历史文件膨胀。历史查询按时间戳预过滤流式解析日文件，不再整文件载入内存。（各窗口每 5 分钟的磁盘归属自动刷新已随按用户磁盘归属功能冻结而关闭。）

## 主窗口

### 顶栏按钮

- **主题**：亮、暗或跟随系统，默认暗色。
- **语言**：中文、English 或跟随系统，当前默认中文。
- **透明度**：只改变背景透明度，文字、状态灯和进度条保持清晰。
- **置顶**：向上箭头按钮切换始终置顶。
- **贴边**：抵边箭头按钮启用左、右、顶部贴边隐藏。
- **刷新**：输入 `1`–`300` 秒，按 Enter 或移开焦点生效。
- **记录**：打开历史记录窗口。
- **管理**：打开 SSH 服务器管理窗口。
- **关闭（×）**：关闭主窗口；顶栏空白区域可拖动，按钮区域不会触发拖动。

### 移动、贴边和托盘

- 拖动顶栏空白处移动窗口。
- 拖动右下角点阵手柄调整大小，最小尺寸约为 340 × 300。
- 拖到左、右或顶部边缘后，短暂延迟后收起为窄条。
- 先把鼠标移开边缘，再次触碰对应边缘即可恢复；鼠标停留在展开的窗口内部时不会收起，只有离开整个窗口才会重新计时。
- `—` 隐藏到托盘，`×` 退出。托盘左键恢复，右键提供显示、隐藏和退出。

### 滚动

- 标题栏（窗口控制按钮）与在线统计/刷新间隔行固定在窗口顶部不滚动；服务器卡片放不下时只有卡片列表在窗口内部滚动，任意滚动位置下最小化/关闭按钮始终可见可点（v2.1.3）。

## 指标与用户明细

- **CPU**：整台服务器 CPU 百分比。
- **MEM**：百分比以及 已用/总内存（总量），例如 `73.0% · 92.2 / 125.5 GB`。已用内存按 `/proc/meminfo` 的 `MemTotal - MemAvailable` 计算：可回收的页缓存不计入，不可回收的共享/tmpfs 内存计入已用（因此该数值可能高于 `free` 的 `used` 列，后者把共享内存归入缓存）。
  优先读取 systemd 各用户分组的 `memory.stat`，cgroup v2 采用 `anon + shmem`，v1 采用 `total_rss + total_shmem`，不加普通文件缓存。内存按分组归属，可能与进程 UID 或文件属主不同。用户分组以外的服务及其他差额归入“系统 / 未归属”。只有 `user.slice` 总数或用户计数缺失时，回退至进程 PSS。若部分进程只能读取 `RssAnon` 或 RSS，弹窗会标注估算，提示共享页可能重复计算，并显示超出整机已用的数值。已部署的远程 agent 需重新部署才能采用新版采样逻辑。
- 在实时 **MEM** 弹窗中选择 **SHM**，可按文件属主查看 `/dev/shm` 下普通文件实际分配的空间。包含未映射文件，硬链接只计一次，不含已删除文件和其他挂载点。该数值与进程 PSS 可能重叠，单独展示，不计入历史。采集使用 GNU `find` 和 `timeout`，扫描限时 2 秒，无法完整读取时显示部分可用或不可用。
- 磁盘使用情况统一在 GPU 卡片下方的“全部磁盘”中查看，不再显示独立的 **DISK** 概览框。
- **GPU**：每张卡显示型号、利用率、显存已用/总量和温度。
  采样临时目录会依次尝试 `TMPDIR`、`/tmp`、`/dev/shm`，并验证实际文件写入。GPU 基础指标不再依赖临时文件；即使所有临时目录不可用，GPU 卡片仍可更新，用户占用明细则标记为不可用。临时目录仅当前用户可访问，采样结束后自动清理；该回退不会清理服务器磁盘。临时存储回归测试：`sh tests/sampler-temp.test.sh`。
  按用户内存归因回归测试：`sh tests/sampler-memory.test.sh`。
  若某张故障卡导致 `nvidia-smi` 全量查询失败，采样器会按 `nvidia-smi -L` 返回的设备编号逐卡重试，保留正常 GPU 的数据，并在服务器卡片上提示 GPU 数据部分不可用或采集失败。故障卡仍需在服务器端排查驱动或硬件。采集回归测试：`sh tests/sampler-gpu.test.sh`（POSIX shell 或 Git Bash）。
  用户显存明细也支持逐卡重试，并分别记录每张卡的采集状态；正常卡仍显示用户、显存占用及进程数。采集失败时弹窗明确提示明细不可用，不再将其显示为无人使用。实时监控和服务端历史汇总均支持此状态。

把鼠标移到 CPU、MEM 或单卡显存数值/进度条上可预览用户占用。单击固定，再次单击同一指标、点击空白处或按 `Esc` 关闭；点击另一个指标会直接替换。默认显示当前占用最高的前 8 名，系统/未归属始终单列在末尾。

GPU 卡片下方是磁盘区域：点击“全部磁盘”展开（或收起）所有真实文件系统（自动排除 snap/squashfs 回挂载、tmpfs/overlay 等虚拟文件系统），每个挂载点一行，显示保留两位小数的百分比与已用/总容量（例如 `85.91% · 1.54 / 1.79 TB`）和进度条。

**按用户磁盘归属已冻结。** 悬停/点击弹出的按用户磁盘归属面板、“立即扫描”按钮、每日 `find` 扫描和记录页的按用户磁盘曲线都通过代码开关（`DISK_ATTRIBUTION_FROZEN`）关闭——因为该扫描在远端服务器上非常占用内存和磁盘。功能代码保留在仓库中，计划后续整体下架而非直接删除。已有的归属历史文件原样保留、不做清理；只是不再产生新扫描和新记录。如需重新启用，需同时翻转 Rust 与前端两层的开关（见 `docs/DEVELOPMENT.md`）。

用户归属状态可能是“正常”“部分可用”或“不可用”。权限不足会明确显示，不能伪装成零占用。

## 记录、曲线与保存机制

点击醒目的“记录”按钮，默认打开最近 1 小时。开始和结束时间可以分别输入年、月、日、时、分；无效或越界值会立即以红框和红色 `!` 标记。

记录窗口支持：

- GPU、VRAM、温度曲线分别显示或隐藏；
- 磁盘视图：每个挂载点一条使用率曲线（按用户已用容量 GB 的日级阶梯曲线随按用户磁盘归属功能一同冻结）；
- 按分钟定位，浮窗显示完整时间和同一分钟的全部指标；
- 每台服务器的 RAM 芯片与内存浮窗/固定弹窗显示系统总内存，例如 `55.1% / 48.2% · 128 GB`（旧记录无总量时自动省略）；
- 单击曲线固定浮窗，双击解除固定；
- 每张图最多 3 条用户曲线，颜色稳定且可移除；
- 缺失分钟保持断线，不把缺口前后的点直接相连；
- 同一天混合读取旧版 JSON 和新版追加式 JSONL。

窗口会立即出现，首次查询在窗口显示后以后台优先级执行。查询只解析所选时间段内的分钟记录，而不是全天文件，因此打开记录页和切换时间段都保持流畅，即使保留期很长也是如此。

### 本地历史目录

历史只保存在当前 Windows 用户本机。默认数据根目录为 `%LOCALAPPDATA%\\ServerPulse\\`。第一次打开记录页会要求明确保存策略，默认预选 7 天。查询范围没有单独的最大跨度，早于保留范围时只显示“所选时间段暂无记录”。

```text
%LOCALAPPDATA%\\ServerPulse\\
├─ settings.json           # 界面、刷新和保留策略
├─ servers.json            # 服务器列表，不含密码
├─ error.log               # 本地错误摘要
└─ history\\
   ├─ yyyy-MM-dd.v2.jsonl  # 新格式：一行一个分钟记录，追加写入
   ├─ yyyy-MM-dd.json      # 旧格式：继续兼容读取
   └─ attribution\\
      └─ yyyy-MM-dd.jsonl  # 每次扫描每个挂载点一行磁盘归属记录（UTC 日期文件；已冻结——原样保留，不再新增）
```

规则如下：

- 新记录追加到 `yyyy-MM-dd.v2.jsonl`；保留时长按自然日计算，允许 1–3650 天；“永不清理”跳过自动删除。
- 损坏或越界的设置会安全回到未配置状态，下次打开记录页时要求重新确认，不会阻止主窗口启动。
- 保存记录设置会同时应用保留天数、永不清理和清理暂停状态；输入错误留在弹窗中，不影响监控。
- 旧 JSON 和新 JSONL 可以混合查询，旧文件不迁移、不删除。
- 同一分钟重复记录按有效样本数加权合并；用户在可用采样中缺席按零计算；不可用采样不进入分母；旧版记录缺少用户字段时曲线断线而不是补零。
- 磁盘归属记录合并时按 `(serverId, mount, scannedAt)` 去重，重复合并不产生重复数据。记录只包含 uid、用户名、已用字节数和挂载点路径——绝不包含 PID、进程名、命令行或密码。（已冻结：功能冻结期间不再写入新的归属记录，已有文件原样保留。）
- 自动清理同时处理 `.json` 和 `.v2.jsonl`；删除 `history` 只清空记录，不影响界面设置和服务器配置。
- 文件保存 UID、用户名和分钟聚合值，不保存 PID、进程名、命令行或密码。

历史可能包含敏感运维信息，请勿把 `%LOCALAPPDATA%\\ServerPulse\\history` 或真实的 `servers.json` 上传到公开仓库。

### 数据目录设置、迁移与回退

“记录设置”中的路径是完整数据根目录，不是只有 `history` 子目录。支持 `%LOCALAPPDATA%` 等环境变量，只接受本机绝对路径，不接受相对路径或 UNC 网络路径；保存前自动创建目录并测试读写权限。

修改路径会先刷新当前分钟记录、暂停历史写入并显示迁移摘要。目标存在同名文件时可选择覆盖、自动合并或取消，默认取消；覆盖会先备份目标，自动合并会去除完全相同的 JSON/JSONL 记录、保留冲突分钟记录并追加 `error.log`。迁移成功后旧目录改名为带时间戳的备份，并原子更新：

```text
%LOCALAPPDATA%\\ServerPulse.location.json
```

指针文件只保存首选/活动数据根目录和待同步状态，不保存密码。Windows 凭据管理器中的密码不会迁移。首选目录被删除或失去权限时，本次运行会明确回退到默认目录并提示重新选择，不会静默切换到未知目录。

## 服务器端监控

对已保存的服务器可以注入一个常驻采集代理：即使应用关闭、笔记本休眠或网络断开，它仍在服务器端持续采样记录。代理以你的登录用户身份运行（无 root、无 systemd、不改 crontab），记录保存在 `~/.serverpulse/`：

```text
~/.serverpulse/
├─ agent.sh               # 自包含 POSIX sh 代理（由应用生成）
├─ scan.sh                # 磁盘归属扫描脚本（已冻结——不再部署或调度）
├─ config                 # 采样间隔、保留天数、扫描开关与时刻（已冻结——恒写为关闭）、服务器身份
├─ state/                 # pid/心跳文件，以及扫描器的 scan.lock / scan.status
├─ attribution/yyyy-MM-dd.jsonl  # 每次扫描每个挂载点一行归属记录（已冻结——原样保留，不再清理或拉取）
├─ records/yyyy-MM-dd.v2.jsonl  # 分钟记录，与本地历史同格式（UTC 时间戳）
└─ agent.log              # 代理输出；扫描器输出追加到 scan.log
```

打开“管理”，使用每台服务器下方的“服务器端监控”行：

- **状态徽标**：运行中、卡顿（进程在但心跳过期）、已停止、未注入、未知。
- **注入**：写入代理并以脱离 SSH 会话的方式启动；应用退出或连接断开后继续运行。已在运行时再次注入为无操作。
- **停止**：发送 TERM（宽限后 KILL 兜底）；**重启**重写并重新启动；**卸载**停止代理并删除 `~/.serverpulse`（含全部服务器端记录——如还需要请先合并）。
- **配置**：设置采样间隔（1–3600 秒）、服务器端保留天数（1–3650），以及应用启动时是否自动恢复已停止的代理。（按用户磁盘归属冻结期间，每日磁盘归属扫描开关与时刻被隐藏；代理配置恒以扫描关闭写入。）
- **合并记录**：拉取服务器端记录，保留 UTC `Z` 时间戳和 UTC 日期文件分片后并入本地历史；按本地日期查询和图表显示时再把匹配的时间点换算成本地时区。同一分钟双方都有记录时，有效样本数多者胜，平局保留本地；增量游标避免重复拉取已合并的分钟；**合并全部**对所有已配置服务器执行。历史批量拉取使用独立的 120 秒操作期限，代理状态和控制命令仍使用较短的交互式 SSH 期限。合并对话框还可选择合并后删除服务器端已合并记录（默认不删；代理自身按配置的保留天数自动清理旧记录）。
- 记录页设置面板提供“启动时自动合并服务器端记录”开关（默认关闭）。

注意事项与限制：

- 代理写入 UTC 分钟时间戳；本地历史保持 UTC 存储，仅在按本地日期查询和显示时换算，因此服务器与电脑时区不同也能正确对齐。
- 更新 Server Pulse 后，对已有的服务器端代理执行一次**重启**或**注入**，让它获得当前聚合脚本。按用户磁盘归属冻结期间，每次写入的代理配置都强制扫描为关闭——以旧版“扫描开启”配置部署的已有代理，在你执行一次**重启**、**注入**或在“配置”中保存后才会停止每日 `find` 扫描的调度。此前生成的记录无法回溯重建用户明细。
- 服务器重启会使代理停止（普通用户进程），徽标显示“已停止”；可手动重新注入，或在“配置”中开启启动时自动恢复。
- 记录内容与本地历史一致：UID、用户名、分钟聚合，绝不包含 PID、进程名、命令行或密码；磁盘归属记录额外包含挂载点路径（属运维信息）和每用户已用字节数。
- 服务器需要 POSIX `sh`、`awk`、`/proc`，可选 `nvidia-smi`——与实时监控要求相同。（已冻结的磁盘扫描还曾需要 `find`、`df`，以及可用时的 `nice`/`ionice`/`timeout`；现已不再运行。）

## 本地配置目录

```text
%LOCALAPPDATA%\\ServerPulse\\
├─ settings.json       # 主题、语言、位置、尺寸、刷新和保留策略
├─ servers.json        # 当前服务器列表，不含密码
├─ known_hosts          # 应用专用主机密钥；不修改用户 known_hosts
├─ history\\            # 分钟历史
│  └─ attribution\\     # 磁盘归属镜像记录（UTC 日期文件；已冻结——原样保留，不再新增）
└─ error.log           # UI/历史异常摘要
```

持久密码由 Windows 凭据管理器或 macOS Keychain 按规范化的 `用户名@主机:端口` 保存，不写入上述 JSON。新历史记录使用 UTC `Z` 时间戳和 UTC 日期文件名；历史查询接收本地日期并转换为 UTC 范围，图表再按本地时间显示。仓库中的 `config/servers.json` 只是首次运行种子配置，不保存密码。

## 仓库目录

```text
server_monitoring/
├─ ServerPulse-Portable.exe # 可选的本地 Windows 便携版
├─ assets/                  # SVG/ICO 图标
├─ config/                  # 首次运行种子配置
├─ frontend/                # Vue 3 + TypeScript 界面
├─ src-tauri/               # Tauri 宿主与平台无关 Rust crate
├─ assets/serverpulse-sample.sh # canonical、仅 LF 的远端采样脚本
├─ assets/serverpulse-scan.sh   # canonical、仅 LF 的磁盘归属扫描脚本（已冻结——保留待后续下架）
├─ tests/fixtures/           # 协议与历史黄金样例
├─ tests/                   # 自动化测试和模拟 SSH
├─ docs/DEVELOPMENT.md      # 开发者文档
├─ docs/TAURI-PORT-PLAN.md  # Tauri 跨平台移植方案
├─ CHANGELOG.md             # 中英双语版本历史和发布说明
├─ README.md                # 英文说明书
└─ README.zh-CN.md         # 中文说明书
```

## 常见问题

**服务器离线怎么办？** 运行 `ssh -o BatchMode=yes <别名> hostname`，检查别名、密钥、VPN、跳板机和主机指纹。一个服务器失败不会阻塞其他服务器。

**应用把 SSH 别名解析到了错误地址？** 当当前用户的 `%USERPROFILE%\.ssh\config` 存在时，应用会把该文件显式传给 `ssh`、`ssh -G` 和 Windows 主机密钥探测。可运行 `ssh -F "$env:USERPROFILE\.ssh\config" -G -p 22 <用户>@<别名>`，检查输出中的 `hostname`；之后关闭旧的应用实例，再启动重新构建的 portable EXE。

**Windows 出现 `choose_kex: unsupported KEX method sntrup761x25519-sha512@openssh.com`？** 这是部分 Win32-OpenSSH `ssh-keyscan.exe` 的已知兼容性问题。应用会自动改用 `ssh.exe` 和临时 `known_hosts` 完成主机密钥探测，不会修改用户的 `~/.ssh/known_hosts`；若仍失败，再检查 `ssh -V`、SSH 别名和网络环境。

**GPU 数量为 0？** 在远端执行 `nvidia-smi`；CPU 和内存不依赖 NVIDIA 工具。

**用户明细部分可用？** 远端 `/proc` 或 NVIDIA 进程查询可能受权限限制，或者进程在两个采样之间退出。整机指标仍会保留，并明确标记归属状态。

**保存的密码会被终端 ssh 使用吗？** 不会。它只供 Server Pulse 使用，终端 `ssh` 仍按自己的密钥、agent 或手动密码流程工作。

**窗口找不到了？** 触碰启用的贴边位置或点击托盘图标；若位置不可用，删除 `%LOCALAPPDATA%\\ServerPulse\\settings.json` 恢复默认位置。

**启动应用时为什么有终端窗口？** 请从资源管理器或快捷方式启动生成的 `ServerPulse-Portable.exe` 或 `serverpulse-tauri.exe`；Release 版本使用 GUI 子系统，不会主动创建控制台。如果从 Windows Terminal 中输入命令启动，父终端按设计会继续保持打开。

**主界面显示“没有选择服务器”，但管理页的复选框已勾选？或管理页勾选/取消勾选后主界面要退出重进才生效？** 主界面和管理页是独立 WebView。应用会在加载 SSH 配置前先注册跨窗口 `servers-changed` 事件，并忽略较旧的初始服务器列表，避免启动期间保存的勾选状态被旧响应覆盖。所有 Tauri 事件名不允许包含点号（Tauri 2 只允许字母、数字与 `-`、`/`、`:`、`_`）——含点号的事件名会在 `listen` 时被拒绝、在 `emit` 时被静默丢弃，导致跨窗口同步失效。请先关闭旧的应用实例，再启动重新构建的 portable EXE。

**SSH aliases 没有显示怎么办？** 打开“管理”并点击“重新加载”，检查页面显示的配置路径、已发现别名和读取错误。应用会读取 `~/.ssh/config` 及简单 `Include` 文件中的具体 `Host`，只含通配符的条目会被跳过。

**如何报告问题？** 请附版本、Windows 版本、EXE/脚本模式、复现步骤和脱敏后的 `error.log`。不要上传历史目录、密码、私钥、真实主机地址或用户列表。

## 开发者文档

架构、采集协议、历史格式、构建、测试、安全边界和发布检查清单位于 [`docs/DEVELOPMENT.md`](docs/DEVELOPMENT.md)。普通用户只需要阅读本文。

跨平台移植（Tauri）的规划见 [`docs/TAURI-PORT-PLAN.md`](docs/TAURI-PORT-PLAN.md)。

本地协作说明文件 `AGENTS.md` 仅保留在本地版本控制之外，不会包含在公开源码快照中。

## 许可证

本项目采用 MIT 许可证，完整文本请参阅 [`LICENSE`](LICENSE)。
