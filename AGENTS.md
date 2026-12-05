# 项目约定

- 每次修改应用代码并完成测试验证后，必须先退出正在运行的 `FocusLedger`（`osascript -e 'tell application id "dev.local.FocusLedger" to quit' 2>/dev/null || true`），再运行 `./scripts/build-app.sh` 重新构建 `.build/FocusLedger.app`；若本机存在 `/Applications/FocusLedger.app`，同步替换（`rm -rf /Applications/FocusLedger.app && cp -R .build/FocusLedger.app /Applications/FocusLedger.app`），确保下次启动使用最新版本。
- 每次修改项目文件并完成验证与本地构建后，将变更提交并推送到 GitHub（`git push origin main`）。

