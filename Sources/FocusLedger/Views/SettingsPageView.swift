import FocusLedgerCore
import SwiftUI

struct SettingsPageView: View {
    @EnvironmentObject private var model: AppModel
    @State private var editingGroup: ColorGroupCard?
    @State private var groupToDelete: ColorGroupCard?

    var body: some View {
        Form {
            Section {
                Picker("每日统计起算时间", selection: Binding(
                    get: { model.dayStartHour },
                    set: { model.dayStartHour = $0 }
                )) {
                    ForEach(0..<24, id: \.self) { hour in
                        Text(String(format: "%02d:00", hour)).tag(hour)
                    }
                }
                .pickerStyle(.menu)
            } header: {
                Text("统计")
            }

            WebDAVSettingsSection(syncService: model.webDAVSync)

            Section {
                if model.colorGroups.isEmpty {
                    Text("创建一组主色和辅色，供领域和子项目选色。")
                        .foregroundStyle(.secondary)
                }
                ForEach(model.colorGroups) { group in
                    HStack(spacing: 16) {
                        VStack(alignment: .leading, spacing: 5) {
                            Text(group.name).font(.headline)
                            Text("1 个主色 · \(group.supportingHexes.count) 个辅色")
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        }
                        Spacer()
                        HStack(spacing: 8) {
                            Circle().fill(Color(hex: group.primaryHex)).frame(width: 28, height: 28)
                                .help("主色 \(group.primaryHex)")
                            Divider().frame(height: 24)
                            FlowLayout(spacing: 5) {
                                ForEach(Array(group.supportingHexes.enumerated()), id: \.offset) { _, hex in
                                    Circle().fill(Color(hex: hex)).frame(width: 18, height: 18)
                                        .help("辅色 \(hex)")
                                }
                            }
                            .frame(width: 150, alignment: .leading)
                        }
                        Button("编辑") {
                            editingGroup = group
                        }
                        .buttonStyle(.borderless)
                        .accessibilityLabel("编辑色组卡 \(group.name)")
                        Button(role: .destructive) {
                            groupToDelete = group
                        } label: {
                            Image(systemName: "trash")
                        }
                        .buttonStyle(.borderless)
                        .accessibilityLabel("删除色组卡 \(group.name)")
                    }
                    .padding(.vertical, 6)
                }
                Button {
                    editingGroup = ColorGroupCard(name: "", primaryHex: "#EAB308", supportingHexes: ["#F59E0B", "#F97316", "#EF4444"])
                } label: {
                    Label("新建色组卡", systemImage: "plus")
                }
            } header: {
                Label("色组卡", systemImage: "paintpalette")
            }
        }
        .formStyle(.grouped)
        .sheet(item: $editingGroup) { group in
            ColorGroupEditor(group: group, isNew: !model.colorGroups.contains { $0.id == group.id }) {
                model.saveColorGroup($0)
            }
        }
        .alert("删除色组卡？", isPresented: Binding(
            get: { groupToDelete != nil },
            set: { if !$0 { groupToDelete = nil } }
        )) {
            Button("取消", role: .cancel) { groupToDelete = nil }
            Button("删除", role: .destructive) {
                if let groupToDelete { model.deleteColorGroup(groupToDelete) }
                groupToDelete = nil
            }
        } message: {
            Text("已使用的领域和子项目颜色会保留。")
        }
    }
}
