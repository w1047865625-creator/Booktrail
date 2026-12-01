# Booktrail

Booktrail 是一款运行于越狱 Kindle 原生系统的本地阅读统计工具。它采集 Kindle 阅读活动，将阅读数据整理为书籍、阅读会话和统计信息，帮助读者长期记录并回顾自己的阅读过程。

Booktrail 不替换 Kindle 原生阅读器。程序在 Kindle 本地运行，使用 SQLite 保存阅读数据，不要求用户注册账号，也不依赖云端服务。

## 项目目标

Booktrail 希望把 Kindle 分散的阅读活动整理成连续、可查询、可回顾的阅读记录。

主要功能包括：

- **阅读记录**：采集阅读活动，整理阅读会话、阅读时间和阅读进度。
- **书籍统计**：按书籍查看累计阅读时长、阅读进度和阅读详情。
- **时间统计**：查看每日、每周、每月和年度阅读数据。
- **阅读轨迹**：通过统计视图回顾阅读习惯和阅读变化。
- **书籍归一化**：识别同一本书的不同标题或版本，减少重复统计。
- **书籍展示**：显示书籍封面和相关信息。
- **本地管理**：通过 Kindle 图形界面和 KUAL 管理阅读统计与采集服务。

## 工作方式

Booktrail 由 Kindle 端图形界面、阅读数据采集组件和本地数据库组成。

1. Kindle 原生阅读系统产生阅读活动日志。
2. Booktrail 采集组件读取相关事件。
3. 采集组件将事件整理并写入本地数据库。
4. 图形界面读取数据库，展示书籍信息、阅读详情和统计结果。

阅读数据库默认位于：

```text
/mnt/us/extensions/booktrail/booktrail.db
```

阅读采集使用 Kindle 的 `syslog-ng` 日志系统。安装和停用时，应使用 Booktrail 自带的管理脚本维护采集规则，不要手动覆盖 Kindle 原有日志配置。

## 运行环境

使用 Booktrail 前，需要满足以下条件：

- Kindle 已完成越狱。
- Kindle 使用原生系统。
- 设备具备 Booktrail 所需的 Kindle ARMHF 运行环境。
- 已安装并能正常打开 KUAL（Kindle Unified Application Launcher）。
- 设备允许安装和运行第三方 Kindle 扩展。

Booktrail 面向 Kindle 原生系统，不适用于未越狱设备，也不是 Kindle 阅读器的替代品。

## 首次部署

首次部署只需要将程序文件复制到 Kindle 的指定目录，然后通过 KUAL 初始化阅读采集服务。不需要手动输入初始化命令。

### 1. 获取部署文件

从本仓库获取部署文件并解压。部署包中应包含以下主要目录和文件：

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

### 2. 复制到 Kindle

使用 USB 将 Kindle 连接到电脑，打开 Kindle 的用户存储目录，将以下内容复制到对应位置：

| 部署包中的路径 | Kindle 目标路径 |
|---|---|
| `extensions/booktrail/` | `/mnt/us/extensions/booktrail/` |
| `documents/Booktrail.sh` | `/mnt/us/documents/Booktrail.sh` |

复制后应当直接存在以下文件：

```text
/mnt/us/extensions/booktrail/menu.json
/mnt/us/extensions/booktrail/bin/
/mnt/us/documents/Booktrail.sh
```

不要把整个 `extensions` 或 `documents` 目录再额外嵌套一层。

### 3. 初始化阅读采集服务

复制完成后，安全断开 Kindle 与电脑的 USB 连接：

1. 打开 Kindle 上的 KUAL。
2. 找到 Booktrail 菜单。
3. 选择 **初始化阅读采集服务**。
4. 等待初始化脚本执行完成。

初始化操作会检查或创建 Booktrail 数据库，配置 Booktrail 专用日志采集规则，校验日志配置，安装后台服务并启动阅读采集器。

初始化过程中不要关闭 Kindle 或中断操作。如果初始化失败，请保留错误信息，不要反复覆盖系统配置。

### 4. 打开 Booktrail

初始化完成后，返回 Kindle 主页，打开 **Booktrail** 入口即可启动图形界面并查看阅读统计。

这里有两个不同的入口：

- Kindle 主页中的 `documents/Booktrail.sh`：负责启动 Booktrail 图形界面。
- KUAL 中的 Booktrail 菜单：负责初始化、启动和停止后台阅读采集器。

正常情况下，完成首次初始化后即可使用，不需要每次打开图形界面时重新初始化。

### 数据库保护

- 全新安装时，初始化脚本会在需要时创建数据库。
- 如果 Kindle 上已经存在 `booktrail.db`，应保留原文件。
- 不要把部署包中的数据库覆盖到 Kindle。
- 从旧安装迁移时，先备份原数据库，再复制程序文件。
- 程序升级不应重置阅读历史。

## KUAL 菜单

Booktrail 在 KUAL 中提供三个操作：

| 菜单选项 | 用途 | 使用场景 |
|---|---|---|
| **开启阅读记录采集器** | 启动阅读事件采集进程 | 需要重新开启采集时 |
| **停止阅读记录采集器** | 停止当前阅读采集进程 | 暂时不需要记录阅读活动时 |
| **初始化阅读采集服务** | 初始化数据库和采集配置，并启用后台采集服务 | 首次部署，或需要重新初始化采集服务时 |

三个菜单各自承担独立职责。首次部署使用“初始化阅读采集服务”；日常按需使用“开启阅读记录采集器”和“停止阅读记录采集器”。

## 日常使用

- 从 Kindle 主页打开 Booktrail，查看书籍、阅读详情和统计数据。
- 需要采集阅读活动时，在 KUAL 中选择“开启阅读记录采集器”。
- 暂时不需要采集时，在 KUAL 中选择“停止阅读记录采集器”。
- 后台服务按配置随 Kindle 系统启动。正常使用时，不需要手动修改系统日志配置。

## 数据与隐私

- 阅读数据库保存在 Kindle 本地。
- Booktrail 不要求登录账号，也不需要云服务 Token。
- 阅读记录不会因为安装或升级程序而自动上传到远端。
- 数据库包含个人阅读历史，应当作为重要个人数据定期备份。
- 升级程序时，应保留 Kindle 上现有的 `booktrail.db`。
- 不要通过删除数据库来解决采集或界面问题。

数据库位置：

```text
/mnt/us/extensions/booktrail/booktrail.db
```

备份前建议先停止阅读采集器，或使用可靠的 SQLite 备份方式，避免在数据库写入过程中直接复制文件。

## 安装后检查

首次部署后，可以确认以下项目：

1. Kindle 中存在 `/mnt/us/extensions/booktrail/`。
2. `config.xml`、`menu.json` 和 `bin/` 等文件位于正确目录。
3. KUAL 中显示三个 Booktrail 菜单选项。
4. “初始化阅读采集服务”可以正常执行。
5. Kindle 主页中的 Booktrail 入口可以打开图形界面。
6. 阅读一段时间后，重新打开 Booktrail，确认阅读记录和统计数据能够更新。

如果初始化失败，请保留数据库和错误信息，再检查部署文件及设备运行环境。不要直接删除数据库，也不要手动覆盖 Kindle 的系统日志配置。

## 升级与维护

升级前：

1. 备份 `booktrail.db`。
2. 确认新部署文件完整。
3. 根据升级包的维护要求停止采集器。
4. 更新程序文件时保留现有数据库。
5. 按升级包提供的维护流程更新采集服务。
6. 启动 Booktrail，检查图形界面和阅读记录。

**升级程序文件不等于重置阅读数据。** 不要用新部署包中的数据库替换 Kindle 上已有的数据库。

## 停用与卸载

如果只是暂时停止阅读采集，在 KUAL 中选择 **停止阅读记录采集器** 即可。

如果要完整停用采集服务，需要在 Kindle 上具有 root 权限的命令执行环境中运行：

```sh
sh /mnt/us/extensions/booktrail/bin/metrics_setup.sh disable
```

该命令会停止 Booktrail 采集器、移除 Booktrail 自己安装的后台服务，并从系统日志配置中移除 Booktrail 管理的规则，同时保留其他日志配置。

确认停用成功后，可以按需删除：

```text
/mnt/us/documents/Booktrail.sh
/mnt/us/extensions/booktrail/
```

删除程序目录前，先将 `booktrail.db` 备份到其他位置。若希望保留阅读历史，不要删除唯一的数据库副本。

**不要直接删除、清空或覆盖 Kindle 系统中的 `syslog-ng.conf`，也不要手动删除其他系统服务配置。**

## 项目文件

仓库中的 Kindle 部署文件主要包括：

| 路径 | 用途 |
|---|---|
| `extensions/booktrail/bin/` | 图形界面、采集器和维护脚本 |
| `extensions/booktrail/etc/` | 采集规则及后台服务配置 |
| `extensions/booktrail/config.xml` | KUAL 扩展信息 |
| `extensions/booktrail/menu.json` | KUAL 菜单定义 |
| `documents/Booktrail.sh` | Kindle 主页图形界面启动入口 |
| `SHA256SUMS` | 部署文件完整性校验清单 |

## 项目地址

[GitHub - Booktrail](https://github.com/w1047865625-creator/Booktrail)
