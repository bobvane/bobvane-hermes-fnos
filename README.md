# Hermes for fnOS（Native fpk）

把 [Hermes Agent](https://hermesagent.com) 原生装到飞牛 fnOS 宿主机上（**不是 Docker**），
做成一个 Native `.fpk` 应用：桌面有图标、点开就是 Hermes Webapp，安装/配置/升级/卸载
都走飞牛图形界面。Hermes 本体在安装时从官方下载最新版，之后用 `hermes update`
跟官方更新，不等应用中心。

## ⚠️ 先看风险

- **以 root 运行**。这是为单人 NAS、让 Hermes 管理整台机器而做的设计。Hermes 能执行
  命令、读写所有文件；Webapp 页面谁能打开并登录，谁就等于拿到 NAS 的 root。
- **只能在局域网用**。不要把 Webapp 端口做端口映射、不要通过 FN Connect 或任何
  公网隧道暴露。需要远程访问请走 Tailscale 等 VPN。
- 安装向导强制设置 Webapp 登录密码（用户名默认 `admin`，可在向导里改），请用强密码。
- 本包无开发者签名（自制包），手动安装时 fnOS 会提示“未经验证应用”，
  确认包来自本仓库 Releases 后再继续。

## 要求

- fnOS ≥ 1.2.1200（在 1.2.1202 上设计），x86 设备
- NAS 能访问互联网（安装时下载官方 Hermes；国内网络可能需要代理）
- 存储卷上有足够空间（Hermes 本体 + 工具约数 GB，装浏览器工具更多）

## 安装

1. 从本仓库 [Releases](https://github.com/bobvane/bobvane-hermes-fnos/releases) 的
   **Assets** 下载 `hermes-<版本>.fpk`（同页可下载 `.sha256` 校验文件）
2. fnOS 应用中心 → 手动安装 → 选择 fpk 文件
3. 出现未经验证提示时确认继续
4. 填写安装向导（见下），等待安装完成（首次下载可能需要几分钟）
5. 点桌面 Hermes 图标，用向导里填的用户名（默认 `admin`）+ 你设的密码登录 Webapp
6. 首次使用需配置模型：Webapp 里配置，或 SSH 执行
   `HERMES_HOME=/vol1/hermes hermes setup`（路径按你的数据目录改）

## 向导字段

| 字段 | 默认 | 说明 |
|---|---|---|
| Hermes 数据目录 (HERMES_HOME) | `/vol1/hermes` | 配置、记忆、技能和 Hermes 本体都在这。必须在 `/volN/` 下，且不能与工作目录相同 |
| 工作目录 | `/vol1/hermes/workspace` | Hermes 默认干活目录，默认放在数据目录下方便管理；卸载选“删除数据”时工作目录及其中的文件会保留 |
| Webapp 端口 | `9120` | 1024–65535 |
| 更新通道 | 稳定版 | 稳定版跟正式发布；`main` 跟每个提交 |
| 安装浏览器工具 (Chromium) | 开 | Chromium 交互式浏览；可关掉省下载时间和空间，之后可补装 |
| 代理地址 | 留空（直连） | **只填 IP 或域名**，如 `192.168.2.5`，不要填 `http://` 和端口（填了也会自动去掉）；安装、更新、Hermes 运行时联网都走代理 |
| 代理端口 | `7890` | 代理端口，如 `7893` |
| 界面语言 | 简体中文 | Webapp 界面语言 |
| Webapp 登录用户名 | `admin` | 可改成自己的用户名 |
| Webapp 登录密码 | （安装时必填） | 至少 8 位；只存哈希，不进日志 |

配置向导（应用设置里）与安装向导的字段基本一致，另外：

- **代理地址留空 = 保持当前代理不变**；要改成直连，请打开 **“清除代理（改为直连）”** 开关
- **Webapp 密码留空 = 不修改密码**
- 改数据目录不会迁移旧数据；如果新目录里没有 Hermes，提交后会重新下载安装（较慢）

## 日常使用

- **启停**：应用中心里启动/停止；进程崩溃会自动重启；开机自启跟随 fnOS 应用设置
- **改设置**：应用设置 → 配置向导；提交后自动重启。提交前请核对向导里预填的值
- **更新 Hermes**：
  - 最简单：打开 Hermes Webapp，在界面里的更新入口直接更新。更新完成后应用会自动重启并
    重建前端，期间页面短暂打不开属正常，**不要卸载重装**
  - 或：应用中心升级新 fpk 时勾选“同时更新 Hermes”（更新前自动备份 `config.yaml`/`.env`
    到数据目录 `backups/`，保留 5 份）
  - 或 SSH：`HERMES_HOME=/vol1/hermes hermes update`
  - 注意：**包装器版本号**（应用中心里看到的 `0.4.x`）和 **Hermes 本体版本号**（如 `v1.0.5`）
    是两套独立版本，互不影响
- **卸载**：向导可选保留数据（默认；重装时向导会重新问设置，但数据目录里的配置、记忆、
  技能都在）或删除数据目录（会删掉 Hermes 本体和配置，但保留工作目录及其中的文件）；
  工作目录里的其他文件永不触碰
- **不要通过应用中心“卸载再重装”来升级**，升级用上面的方法

## 排障

- 日志：应用数据目录下 `app.log`（fnOS 中为 `/var/apps/hermes/var/app.log`），
  Hermes 自身日志在数据目录 `logs/`
- SSH 常用命令（路径按你的数据目录改）：

  ```bash
  export HERMES_HOME=/vol1/hermes
  hermes doctor          # 自检
  hermes setup           # 配置模型/平台
  hermes gateway status  # 网关状态
  tail -f /var/apps/hermes/var/app.log
  ```

- 联网/代理问题：先看 `env | grep -i proxy` 是否有代理变量（由本应用启动时自动设置）；
  要改代理请回到应用设置 → 配置向导，不要在 Hermes 内部另外配置
- 图标点开打不开：先确认应用中心里 Hermes 是“运行中”；首次启动要构建 Webapp，
  可能要等一分钟；端口被占用时应用会拒绝启动，换个端口
- 安装失败多为网络问题（下载官方脚本/依赖）：给 NAS 配好代理后重新安装，
  安装是幂等的，已装好的部分不会重复下载

## 自己打包

```bash
./build.sh   # 自动下载官方 fnpack，生成 dist/hermes-<version>.fpk 和 .sha256（无签名）
```

发布时把 `dist/hermes-<version>.fpk`（及 `.sha256`）作为 GitHub Release 的 Assets 上传，
仓库本身不再提交 fpk 二进制文件。

## 说明

- 本项目只是 fnOS 打包外壳，Hermes Agent 本体版权归 Nous Research，
  从其官方渠道下载安装。
- 仓库不含任何密钥；密码/API key 只存在你 NAS 的数据目录里。
- root 模式应用不能上架飞牛应用中心，本包仅供手动安装自用。

## 与飞牛官方开发文档对照

按 [飞牛应用开放平台](https://developer.fnnas.com/docs/core-concepts/framework/) 的框架、Manifest、
用户向导、环境变量、应用入口、图标、fnpack 文档核对过本包：

- 遵循 `install_init → 文件 → install_callback`、`upgrade_init → 文件 → upgrade_callback`、
  `uninstall_init → 移除文件 → uninstall_callback`、`config_init → 更新 → config_callback` 的生命周期约定，
  各脚本可重复执行；卸载删除数据放在 `uninstall_init`（此时 `TRIM_TEMP_LOGFILE`、`settings.env` 都还在）。
- 失败时把用户可读的原因写入 `TRIM_TEMP_LOGFILE` 再非零退出；`cmd/main status` 运行返回 0、未运行返回 3。
- 路径优先取 `TRIM_APPDEST`/`TRIM_PKGVAR`/`TRIM_PKGTMP`/`TRIM_DATA_SHARE_PATHS`，不硬编码 fnOS 目录。
- 入口 `hermes.main` 按官方“仅管理员可见”写法：`allUsers=false` + `control.accessPerm=readonly`；`port` 用 `${wizard_port}`。
- 包图标 `ICON.PNG` 64×64、`ICON_256.PNG` 256×256 均为 PNG 且小于 1024KB，透明底圆角矩形主体+留白+轻微阴影；入口图标 `images/icon_{0}.png` 同步提供。
- `service_port=${wizard_port}` + `checkport=true`，依赖的 `os_min_version=1.2.1200` 已声明。
- **已知偏离**：以 root 运行（官方不建议、且不能上架应用中心）。这是为了 Hermes 能管理整台 NAS，仅限局域网自用，
  Webapp 强制设登录密码；如需上架，需要改成包用户运行并接入统一网关，属于另一套设计。

## License

MIT

## 版本号规则

每段数字最大 9，到 10 就进一位（如 0.1.9 → 0.2.0，0.9.9 → 1.0.0），不出现 0.1.10、0.10.0 这种版本号。
