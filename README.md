# KongDo 1.0.0

适用于 macOS 15 及以上的本地任务管理器。通用安装包包含 Apple Silicon 和 Intel 两种架构。

## 安装和更新

下载 [KongDo-1.0.0.dmg](https://github.com/kongxiangruihello/KongDo/releases/download/v1.0.0/KongDo-1.0.0.dmg)，打开磁盘映像，将 KongDo 拖入“应用程序”。推出磁盘映像，从“应用程序”启动。此版本使用临时签名，未经 Apple 公证，首次启动可能被系统拦截。可对照发布页 SHA256SUMS 核验下载文件。

从 KongDo 菜单选择“检查更新…”。发现新版后可在应用内下载，核验 SHA-256 和应用标识，再选择“安装并重新打开”。更新需要当前账户能写入安装位置。更新组件保留上一版程序，启动失败时尝试回滚。

## 快速使用

- 按 ⌘N 输入任务，回车保存。今天、明天、最近七天会自动填入相应日期。最近七天包含今天和随后六天。
- 点左上角加号建立清单或文件夹。右键编辑清单。拖到另一条任务可调整顺序，拖到清单可重新归类。
- 在右栏设置截止时间、优先级、子任务、标签和备注。点击圆圈完成任务，可在已完成中取消完成。截止时间用于日程规划，首版不发送系统通知。
- 按 ⌘F 搜索标题、标签、子任务和备注。回收站单独搜索。
- 任务保存在本机 ~/Library/Application Support/KongDo 下。每天首次修改已有数据前自动备份。设置中支持手动备份及恢复。备份为明文 JSON，请妥善保管。无账号和云同步。

## 构建

在装有 Xcode 的 Mac 上使用 swift build 调试。bash build.sh 在干净目录中生成通用 DMG，并以模拟的 0.9.0 包验证替换、回滚、重新打开与旧版保留。更新组件改编自 [KongSheets](https://github.com/kongxiangruihello/KongSheets/tree/dc7d21ec1a840fd35cdc9bb11f5cb05defa61e3c)。
