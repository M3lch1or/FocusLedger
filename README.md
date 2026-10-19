# FocusLedger（专注账本）

一个完全本地、原生的 macOS 专注计时与每日统计应用。

## 当前功能

- 自定义专注领域，不预置分类
- 自定义专注和休息时长
- 原生单色菜单栏状态图标与倒计时
- 暂停、继续和提前中断；提前中断仍记录实际专注时间
- 统计工作时间（实际专注＋实际休息），并分别展示两部分时长；旧记录的休息时间标为未记录
- 专注结束后可休息、再专注 5 分钟或结束本轮
- 休息结束后可调整领域和时长，再开始下一轮
- 系统通知、结束时自动唤起主窗口
- 自然年热力图按每天的工作时间（专注时间＋已记录的休息时间）分级，并统计年度工作时间
- 按日期查看工作时间、专注时间及休息时间；占比图按领域颜色展示专注、以绿色展示休息，时间段图按每小时 0–60 分钟的位置绘制色块
- 统计日分界可调：默认每天 05:00 起算，凌晨跨夜的专注仍计入前一天
- 退出并重新打开后恢复尚未完成的计时状态
- 数据仅保存在本机
- 原创 macOS 应用图标

## 系统要求

- macOS 14 Sonoma 或更高版本
- 构建源码需要 Swift 6，推荐安装完整 Xcode

## 运行

在 Xcode 中打开 `Package.swift`，选择 `FocusLedger` scheme 后运行；或者在终端执行：

```sh
swift run FocusLedger
```

## 构建 `.app`

```sh
chmod +x scripts/build-app.sh
./scripts/build-app.sh
open .build/FocusLedger.app
```

脚本会生成经过本机临时签名的 `.build/FocusLedger.app`。如果以后公开发布，需要添加正式的 Developer ID 签名和公证流程。

## 本地数据

数据文件位于：

```text
~/Library/Application Support/FocusLedger/focus-data.json
```

删除领域不会删除已有的历史专注记录。
