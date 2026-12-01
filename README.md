# Booktrail

Booktrail 是一款运行于越狱 Kindle 原生系统的本地阅读统计工具。它记录阅读活动，并将阅读数据整理为书籍、阅读会话和统计信息，帮助读者回顾自己的阅读过程。

Booktrail 不替换 Kindle 原有阅读器。它在 Kindle 本地运行，使用 SQLite 保存阅读数据，不要求用户注册账号，也不依赖云端服务。

## 项目目标

Booktrail 希望把 Kindle 分散的阅读活动整理成长期、连续、可回顾的阅读记录。

项目主要关注：

- **阅读记录**：采集阅读活动，整理阅读会话、阅读时间和阅读进度。
- **书籍统计**：按书籍查看累计阅读时长、阅读进度和阅读详情。
- **时间统计**：查看每日、每周、每月和年度阅读数据。
- **阅读轨迹**：通过统计视图回顾阅读习惯和阅读变化。
- **书籍归一化**：识别同一本书的不同标题或版本，减少重复统计。
- **书籍展示**：显示书籍封面和相关信息。
- **本地管理**：提供阅读采集控制和本地数据管理能力。

## 工作方式

Booktrail 由 Kindle 端的图形界面、阅读数据采集组件和本地数据库组成。

1. Kindle 原生阅读系统产生阅读活动日志。
2. Booktrail 采集组件读取相关阅读事件。
3. 采集组件将事件整理并写入本地数据库。
4. 图形界面读取数据库，展示书籍信息、阅读详情和统计结果。

主要数据保存在：

```text
/mnt/us/extensions/booktrail/booktrail.db
```

阅读采集会使用 Kindle 的 `syslog-ng` 日志系统。安装和停用时，应通过 Booktrail 自带的管理脚本维护采集规则，不要手动覆盖 Kindle 原有的日志配置。

## 运行环境

使用 Booktrail 前，需要满足以下条件：

- Kindle 已完成越狱。
- Kindle 使用原生系统。
- 设备支持 Booktrail 所需的 Kindle ARMHF 运行环境。
- 已安装并能正常打开 KUAL（Kindle Unified Application Launcher）。
- 设备允许安装和运行第三方 Kindle 扩展。

Booktrail 面向 Kindle 原生系统，不适用于未越狱设备，也不是 Kindle 电子书阅读器的替代品。

## 首次部署

以下步骤用于从未安装过 Booktrail 的 Kindle。若设备上已经存在阅读数据库，请先阅读本节中的数据库保护说明。

### 1. 准备文件

从仓库中获取部署文件并解压。进入部署包目录后，应能看到以下结构：

```text
部署包目录/
├── extensions/
│   └── booktrail/
│       ├── bin/
│       ├── etc/
│       ├── config.xml
│       └── menu.json
├── documents/
│   └── Booktrail.sh
└── SHA256SUMS
```

建议先在电脑上校验部署文件：

```sh
sha256sum -c SHA256SUMS
```

校验命令应在 `SHA256SUMS` 所在目录执行。校验失败时，不要继续安装；请重新获取部署文件。

### 2. 连接 Kindle 并复制程序文件

使用 USB 将 Kindle 连接到电脑。打开 Kindle 的用户存储目录，将部署包中的：

- `extensions/booktrail/` 复制到 Kindle 的 `/mnt/us/extensions/booktrail/`。
- `documents/Booktrail.sh` 复制到 Kindle 的 `/mnt/us/documents/Booktrail.sh`。

复制完成后，目录层级应为：

```text
/mnt/us/extensions/booktrail/
/mnt/us/documents/Booktrail.sh
```

不要把整个 `extensions` 或 `documents` 目录额外嵌套一层。

### 3. 保护数据库

首次安装时，如果 Kindle 上还没有 `booktrail.db`，Booktrail 会在初始化采集服务时创建数据库。

**不要把部署包中的 `booktrail.db` 复制到 Kindle，也不要覆盖设备上已有的数据库。** 如果设备上已经存在数据库，应保留原文件；如果这是全新安装，则让初始化脚本自行创建数据库。

如果你是从其他安装迁移过来，请先备份原数据库，再确认目标目录中的数据库文件没有被覆盖。

### 4. 初始化阅读采集服务

首次部署需要初始化采集配置和后台服务。通过 Kindle 上具有 root 权限的命令执行环境运行：

```sh
sh /mnt/us/extensions/booktrail/bin/metrics_setup.sh enable
```

该命令会依次执行以下操作：

- 检查或初始化 Booktrail 数据库。
- 将 Booktrail 专用采集规则合并到 Kindle 的 `syslog-ng` 配置中。
- 校验合并后的配置，并在必要时恢复失败的配置变更。
- 安装 Booktrail 后台自启动服务。
- 启动阅读数据采集器。
- 写入采集启用标记。

不要手动将 Booktrail 的 `syslog-ng` 配置文件覆盖到 Kindle 系统目录。管理脚本会负责合并和维护 Booktrail 自己的规则。

### 5. 启动 Booktrail

安全断开 Kindle 与电脑的 USB 连接后：

1. 返回 Kindle 主页。
2. 打开 Booktrail 主页入口（由 `documents/Booktrail.sh` 提供）。
3. 图形界面打开后，即可查看本地阅读统计。
4. 如需手动控制采集器，再打开 KUAL 的 Booktrail 菜单，选择开启或停止阅读记录采集器。

KUAL 菜单负责控制后台采集器；Kindle 主页中的 Booktrail 入口负责启动图形界面。

## 日常使用

KUAL 中的 Booktrail 菜单提供阅读记录采集器的启动和停止操作。

- **开启阅读记录采集器**：启动阅读事件采集。
- **停止阅读记录采集器**：停止当前采集进程。

后台服务也会在 Kindle 系统启动、用户存储和系统框架就绪后按配置运行。正常使用时，不需要手动修改系统日志配置。

## 数据与隐私

- 阅读数据库保存在 Kindle 本地。
- Booktrail 不要求登录账号或提供云服务 Token。
- 阅读记录不会因为安装或升级程序而自动上传到远端。
- 数据库包含个人阅读历史，应按重要个人数据进行备份。
- 程序升级时，应保留现有的 `booktrail.db`。
- 不要通过删除数据库来解决采集或界面问题。

建议定期备份：

```text
/mnt/us/extensions/booktrail/booktrail.db
```

备份前应先停止采集，或使用可靠的 SQLite 备份方式，避免在数据库写入过程中直接复制文件。

## 安装验证

首次部署后，建议逐项确认：

1. Kindle 文件系统中存在 `/mnt/us/extensions/booktrail/`。
2. `config.xml`、`menu.json` 和 `bin/` 等程序文件位于正确目录。
3. 初始化命令执行成功，没有报告数据库、日志配置或后台服务错误。
4. KUAL 能显示 Booktrail 菜单。
5. Booktrail 图形界面可以正常打开。
6. 阅读一段时间后，重新打开 Booktrail，确认阅读记录和统计数据能够更新。
7. 重启 Kindle 后，确认后台采集服务能够按配置启动。

如果初始化命令失败，不要反复覆盖系统配置。先保留错误信息和数据库，再检查程序文件是否完整、设备是否满足运行条件。

## 升级与维护

升级前：

1. 备份 `booktrail.db`。
2. 确认新部署文件完整。
3. 停止当前采集器。
4. 更新程序文件时保留原有数据库。
5. 按升级包提供的维护流程更新采集服务。
6. 启动 Booktrail 并验证界面和阅读记录。

**升级程序文件不等于重置阅读数据。** 不要用新部署包中的数据库替换设备上的数据库。

## 停用与卸载

如果只是暂时停止阅读采集，可使用 KUAL 中的停止采集器功能。

如果要完整停用采集服务，通过 Kindle 上具有 root 权限的命令执行环境运行：

```sh
sh /mnt/us/extensions/booktrail/bin/metrics_setup.sh disable
```

该管理命令会停止 Booktrail 采集器、移除 Booktrail 自己安装的后台服务，并从系统日志配置中移除 Booktrail 管理的规则。它会保留其他日志配置。

确认停用成功后，再按需删除：

```text
/mnt/us/documents/Booktrail.sh
/mnt/us/extensions/booktrail/
```

删除程序目录前，请先将 `booktrail.db` 备份到其他位置。若希望保留阅读历史，不要删除唯一的数据库副本。

**不要直接删除、清空或覆盖 Kindle 系统中的 `syslog-ng.conf`，也不要手动删除其他系统服务配置。**

## 项目文件

仓库中的 Kindle 部署文件主要包括：

| 路径 | 用途 |
|---|---|
| `extensions/booktrail/bin/` | 图形界面、采集器和维护脚本 |
| `extensions/booktrail/etc/` | 采集规则及后台服务配置 |
| `extensions/booktrail/config.xml` | KUAL 扩展信息 |
| `extensions/booktrail/menu.json` | KUAL 菜单定义 |
| `documents/Booktrail.sh` | Kindle 主页启动入口 |
| `SHA256SUMS` | 部署文件完整性校验清单 |

## 项目地址

[GitHub - Booktrail](https://github.com/w1047865625-creator/Booktrail)
