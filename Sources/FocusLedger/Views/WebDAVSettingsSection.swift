import FocusLedgerCore
import SwiftUI

private let syncDateFormatter: DateFormatter = {
    let formatter = DateFormatter()
    formatter.locale = Locale(identifier: "zh_CN")
    formatter.dateFormat = "yyyy-MM-dd HH:mm:ss"
    return formatter
}()

struct WebDAVSettingsSection: View {
    @EnvironmentObject private var model: AppModel
    @ObservedObject var syncService: WebDAVSyncService

    @State private var draft = WebDAVConfiguration()
    @State private var hasLoadedDraft = false
    @State private var isPasswordVisible = false

    private var hasUnsavedChanges: Bool {
        draft.trimmed != syncService.configuration
    }

    var body: some View {
        Section {
            Toggle("启用 WebDAV 自动同步", isOn: $draft.isEnabled)
                .onChange(of: draft.isEnabled) { _, newValue in
                    guard hasLoadedDraft else { return }
                    if !newValue {
                        _ = syncService.saveConfiguration(draft)
                    } else if draft.trimmed.isConfigured {
                        if syncService.saveConfiguration(draft) {
                            Task {
                                _ = await syncService.syncNow(trigger: .automatic)
                            }
                        }
                    }
                }

            TextField(
                "服务器地址",
                text: $draft.serverURL,
                prompt: Text("https://dav.jianguoyun.com/dav 或 http://192.168.1.10:5005")
            )
            .textContentType(.URL)

            TextField(
                "远程目录",
                text: $draft.remoteDirectory,
                prompt: Text("FocusLedger")
            )

            TextField(
                "用户名",
                text: $draft.username,
                prompt: Text("WebDAV 账号或邮箱")
            )
            .textContentType(.username)

            HStack(spacing: 8) {
                if isPasswordVisible {
                    TextField(
                        "密码 / 应用专用密码",
                        text: $draft.password,
                        prompt: Text("输入密码或应用专用密码")
                    )
                } else {
                    SecureField(
                        "密码 / 应用专用密码",
                        text: $draft.password,
                        prompt: Text("输入密码或应用专用密码")
                    )
                }

                Button {
                    isPasswordVisible.toggle()
                } label: {
                    Image(systemName: isPasswordVisible ? "eye.slash" : "eye")
                        .foregroundStyle(.secondary)
                }
                .buttonStyle(.borderless)
                .help(isPasswordVisible ? "隐藏密码" : "显示密码")
                .accessibilityLabel(isPasswordVisible ? "隐藏 WebDAV 密码" : "显示 WebDAV 密码")
            }

            Toggle("启动或回到前台时自动同步", isOn: $draft.syncOnLaunch)
            Toggle("数据或设置变更后自动上传", isOn: $draft.autoSyncOnChange)

            VStack(alignment: .leading, spacing: 10) {
                statusRow

                if let feedback = syncService.connectionFeedback {
                    HStack(spacing: 6) {
                        Image(systemName: feedback.isSuccess ? "checkmark.circle.fill" : "exclamationmark.triangle.fill")
                            .foregroundStyle(feedback.isSuccess ? .green : .orange)
                        Text(feedback.message)
                            .font(.caption)
                            .foregroundStyle(feedback.isSuccess ? Color.secondary : Color.orange)
                            .textSelection(.enabled)
                    }
                }

                HStack(spacing: 10) {
                    Button("保存配置") {
                        saveDraft(showFeedbackToast: true)
                    }
                    .disabled(!hasUnsavedChanges)

                    Button {
                        Task {
                            _ = await testDraftConnection()
                        }
                    } label: {
                        HStack(spacing: 6) {
                            if syncService.isTestingConnection {
                                ProgressView()
                                    .controlSize(.small)
                            }
                            Text("测试连接")
                        }
                    }
                    .disabled(!draft.trimmed.isConfigured || syncService.isTestingConnection)

                    Spacer()

                    Button {
                        Task {
                            await syncNowFromButton()
                        }
                    } label: {
                        Label("立即同步", systemImage: "arrow.triangle.2.circlepath")
                    }
                    .buttonStyle(.borderedProminent)
                    .disabled(!draft.trimmed.isConfigured || syncService.status.isSyncing)
                }
            }
            .padding(.vertical, 4)
        } header: {
            Label("WebDAV 同步", systemImage: "externaldrive.connected.to.line.below")
        } footer: {
            Text("支持 HTTPS 与内网/组网 HTTP WebDAV（如坚果云、Nextcloud、群晖 NAS）。将双向合并同步专注记录、领域与子项目、色组卡、计时预设、统计起算时间、外观主题及图表粒度；不同步正在进行的倒计时状态与 WebDAV 密码。配置文件以仅当前用户可读（0600）保存在本地应用支持目录。")
        }
        .onAppear {
            if !hasLoadedDraft {
                draft = syncService.configuration
                hasLoadedDraft = true
            }
        }
        .onChange(of: syncService.configuration) { _, updated in
            if !hasUnsavedChanges {
                draft = updated
            }
        }
    }

    @ViewBuilder
    private var statusRow: some View {
        HStack(spacing: 6) {
            switch syncService.status {
            case .disabled:
                Image(systemName: "pause.circle")
                    .foregroundStyle(.secondary)
                Text("同步状态：未启用")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            case .idle:
                Image(systemName: "checkmark.icloud")
                    .foregroundStyle(.secondary)
                Text("同步状态：已启用，等待首次同步")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            case .syncing:
                ProgressView()
                    .controlSize(.small)
                Text("同步状态：正在与 WebDAV 合并同步...")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            case .succeeded(let date):
                Image(systemName: "checkmark.circle.fill")
                    .foregroundStyle(.green)
                Text("上次同步：\(syncDateFormatter.string(from: date))")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            case .failed(let message):
                Image(systemName: "xmark.octagon.fill")
                    .foregroundStyle(.red)
                Text("同步失败：\(message)")
                    .font(.caption)
                    .foregroundStyle(.red)
                    .textSelection(.enabled)
            }
        }
    }

    @discardableResult
    private func saveDraft(showFeedbackToast: Bool) -> Bool {
        let saved = syncService.saveConfiguration(draft)
        if saved {
            draft = syncService.configuration
            if showFeedbackToast {
                model.showToast(icon: "checkmark.circle.fill", title: "WebDAV 配置已保存", tint: .green)
            }
        }
        return saved
    }

    private func testDraftConnection() async -> Bool {
        guard saveDraft(showFeedbackToast: false) else { return false }
        return await syncService.testConnection(using: draft)
    }

    private func syncNowFromButton() async {
        guard saveDraft(showFeedbackToast: false) else { return }
        let ok = await syncService.syncNow(trigger: .manual)
        if ok {
            model.showToast(icon: "arrow.triangle.2.circlepath.circle.fill", title: "WebDAV 同步完成", tint: .green)
        }
    }
}
