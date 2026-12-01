# Booktrail

**Booktrail v5.6.0** 是一款运行于 **Kindle 原生系统**的本地阅读统计工具，用于记录、整理和查看阅读轨迹。

Booktrail 不替换 Kindle 原有阅读器。阅读数据保存在 Kindle 本地 SQLite 数据库中，不依赖云服务。

## 功能

- 📚 记录阅读会话、阅读时间与阅读进度
- 📖 按书籍查看累计阅读时长、阅读进度和阅读详情
- 📅 查看每日、每周、每月及年度阅读数据
- 📊 查看阅读统计与阅读轨迹
- 📚 对同一本书的不同版本标题进行归一化与聚合，避免重复统计
- 🖼️ 支持书籍封面与书籍详情展示
- ⚙️ 提供本地设置与采集控制
- 💾 数据保存在 Kindle 本地 SQLite 数据库
- 🔒 无登录、Token、HTTP、云同步或网络服务依赖
- ⚡ 针对 Kindle ARMHF 硬件和原生阅读系统设计

## 5.6.0 版本说明

### 阅读详情图表

- 阅读详情柱状图的横坐标只显示日期。
- 同一年内的数据使用“月-日”格式。
- 跨年的数据使用“年-月-日”格式。

### 阅读时间与完成时间

`last_read_time` 和 `completed_at` 是两个独立字段，分别记录最近阅读时间和书籍完成时间，不应混用。

已读完的书籍再次阅读时，只有同时满足以下条件，才更新 `completed_at`：

1. 单次逻辑阅读会话的累计有效阅读时间**严格超过 5 分钟**；
2. 存在实际翻页或 Kindle 阅读位置变化的证据。

重读不要求重新读完整本书。仅打开书籍、停留或没有实际阅读活动，不应触发完成时间更新。

### 5.6.0 验收状态

| 验收项目 | 状态 |
|---|---|
| Native 自动化测试 | 已完成 |
| ARMHF Release 构建 | 已完成 |
| 发布包校验 | 已完成 |
| KPW6 实机安装与运行验收 | 已完成 |
| KPW6 实机验收结果 | 未发现问题 |

**5.6.0 的构建、自动化测试、发布包校验和 KPW6 实机验收均已完成。**

## 适用环境

- 已越狱的 Kindle
- Kindle 原生阅读系统
- 已安装并可以正常使用 **KUAL（Kindle Unified Application Launcher）**
- 已验证的 Kindle 固件：**5.17.1.0.4**
- KPW6 已完成 5.6.0 实机安装与运行验收

Booktrail 不适用于未越狱设备。

## 安装

### 1. 准备安装包

使用 **5.6.0** 对应的 Kindle 发布包。不要混用不同版本的部署文件。

### 2. 安装 Booktrail

将发布包中的 `extensions/booktrail/` 目录完整复制到 Kindle：

```text
/mnt/us/extensions/booktrail/
```

安装后应确保 `booktrail` 目录直接位于 `extensions` 下，不要多嵌套一层目录。

### 3. 安装 Kindle 主页入口

如果发布包提供 `documents/Booktrail.sh`，将其复制到：

```text
/mnt/us/documents/Booktrail.sh
```

不要修改入口文件名，也不要把整个 `documents` 文件夹复制进去。

### 4. 从 KUAL 启动

安全断开 Kindle 与电脑的连接后：

1. 打开 **KUAL**；
2. 找到 **Booktrail 阅读统计**；
3. 点击启动 Booktrail。

## 数据库

Booktrail 使用本地 SQLite 数据库：

```text
/mnt/us/extensions/booktrail/booktrail.db
```

数据库记录书籍信息、阅读会话及统计数据。

升级版本时，请保留原有数据库和备份文件。不要直接删除数据库，以免丢失历史阅读数据。标准升级包不包含用户阅读数据库。

## 阅读数据采集

Booktrail 通过 Kindle 系统阅读日志采集阅读事件，并由后台组件整理为阅读会话。

采集配置涉及 Kindle 的 `syslog-ng`。**不要直接覆盖 Kindle 原有的 syslog-ng 配置文件**，应使用 Booktrail 提供的管理流程，以保留配置合并、校验和恢复逻辑。

## 安装验证

安装后可依次确认：

1. Kindle 主页能够看到 Booktrail 入口（如果安装包包含主页入口）；
2. KUAL 中能够看到 **Booktrail 阅读统计**；
3. Booktrail GUI 能够正常打开；
4. `/mnt/us/extensions/booktrail/booktrail.db` 已创建或原有数据库仍可正常使用；
5. 阅读一段时间后重新打开 Booktrail，确认阅读统计发生变化。

5.6.0 已完成 KPW6 实机安装与运行验收，验收未发现问题。

## 卸载

卸载前应先停止 Booktrail 后台采集，并保留数据库备份。

如安装了 Kindle 主页入口，删除：

```text
/mnt/us/documents/Booktrail.sh
```

再删除 Booktrail 程序目录：

```text
/mnt/us/extensions/booktrail/
```

**不要直接删除或清空 Kindle 系统中的 `syslog-ng.conf`。** 采集配置可能已经合并到系统日志配置中，卸载时应使用 Booktrail 提供的停用流程恢复配置。

## 从源码构建

Booktrail GUI 使用：

- C++17
- Meson
- GTK+ 2
- GDK Pixbuf 2
- SQLite3
- Kindle ARMHF / Linux

宿主环境可以运行：

```sh
meson setup build-local --buildtype=debug
meson compile -C build-local
meson test -C build-local --print-errorlogs
```

Kindle ARMHF Release 构建：

```sh
./scripts/build-kindlhf-release.sh
```

交叉编译需要设置：

```sh
export BOOKTRAIL_ARMHF_TOOLCHAIN=/path/to/arm-kindlehf-linux-gnueabihf
export BOOKTRAIL_ARMHF_SYSROOT=/path/to/kindle-sysroot
```

完整编译规则请参阅源码中的 `Booktrail-GUI/BUILD.md`。

## 版本与发布

当前版本：

**v5.6.0**

发布包应使用与 5.6.0 对应的部署文件和源码文件。下载后请根据发布目录中的 `SHA256SUMS` 校验文件完整性，并以 `VERSION` 文件确认版本。

## 项目地址

https://github.com/w1047865625-creator/Booktrail
