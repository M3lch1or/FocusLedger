import ColorSelector
import FocusLedgerCore
import SwiftUI

/// An unrestricted picker plus an editable HEX value. Draft values stay local
/// until the enclosing editor or selection panel is confirmed.
struct ColorValueEditor: View {
    let title: String
    @Binding var hex: String

    private var selection: Binding<Color?> {
        Binding(
            get: { Color(hex: ColorHex.normalized(hex) ?? "#808080") },
            set: { if let color = $0 { hex = color.hexString } }
        )
    }

    var body: some View {
        HStack(spacing: 12) {
            Text(title)
                .frame(minWidth: 48, alignment: .leading)
            ColorSelector(selection: selection)
                .showsAlpha(false)
                .controlSize(.large)
                .pickerSize(.constant(CGSize(width: 260, height: 300)))
                .fixedSize()
                .accessibilityLabel("\(title)取色器")
            TextField("#RRGGBB", text: $hex)
                .textFieldStyle(.roundedBorder)
                .font(.system(.body, design: .monospaced))
                .frame(width: 112)
                .accessibilityLabel("\(title) HEX 色值")
            if ColorHex.normalized(hex) == nil {
                Image(systemName: "exclamationmark.circle")
                    .foregroundStyle(.orange)
                    .help("请输入 3 位或 6 位 HEX 色值，例如 #F59E0B")
            }
        }
    }
}

struct ColorSwatchButton: View {
    let hex: String
    let selectedHex: String
    let size: CGFloat
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Circle()
                .fill(Color(hex: hex))
                .frame(width: size, height: size)
                .overlay { Circle().strokeBorder(Color.primary.opacity(0.15), lineWidth: 1) }
                .overlay {
                    if selectedHex.caseInsensitiveCompare(hex) == .orderedSame {
                        Circle().strokeBorder(Color.primary, lineWidth: 2).padding(-3)
                    }
                }
                .padding(4)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .help(hex)
        .accessibilityLabel("颜色 \(hex)")
        .accessibilityAddTraits(selectedHex.caseInsensitiveCompare(hex) == .orderedSame ? .isSelected : [])
    }
}

struct PalettePicker: View {
    @Binding var selectedHex: String
    var size: CGFloat = 16
    /// Project pickers show the matching area's color group first.
    var areaColorHex: String? = nil
    @State private var isPresented = false

    var body: some View {
        Button {
            isPresented = true
        } label: {
            HStack(spacing: 5) {
                Circle()
                    .fill(Color(hex: selectedHex))
                    .frame(width: size, height: size)
                    .overlay { Circle().strokeBorder(Color.primary.opacity(0.2), lineWidth: 1) }
                Image(systemName: "chevron.down")
                    .font(.system(size: 9, weight: .semibold))
                    .foregroundStyle(.secondary)
            }
            .padding(5)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .help("从色组卡或取色器选择颜色")
        .accessibilityLabel(areaColorHex == nil ? "选择领域颜色" : "选择子项目颜色")
        .popover(isPresented: $isPresented) {
            ColorSelectionPanel(selectedHex: selectedHex, areaColorHex: areaColorHex) { hex in
                selectedHex = hex
                isPresented = false
            } onManage: {
                isPresented = false
            }
        }
    }
}

struct ColorSelectionPanel: View {
    @EnvironmentObject private var model: AppModel
    let selectedHex: String
    let areaColorHex: String?
    let onSelect: (String) -> Void
    let onManage: () -> Void
    @State private var customHex: String

    init(selectedHex: String, areaColorHex: String? = nil,
         onSelect: @escaping (String) -> Void, onManage: @escaping () -> Void) {
        self.selectedHex = selectedHex
        self.areaColorHex = areaColorHex
        self.onSelect = onSelect
        self.onManage = onManage
        _customHex = State(initialValue: selectedHex)
    }

    private var orderedGroups: [ColorGroupCard] {
        guard let areaColorHex else { return model.colorGroups }
        return model.colorGroups.filter { $0.primaryHex.caseInsensitiveCompare(areaColorHex) == .orderedSame }
            + model.colorGroups.filter { $0.primaryHex.caseInsensitiveCompare(areaColorHex) != .orderedSame }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            HStack {
                Text(areaColorHex == nil ? "选择领域颜色" : "选择子项目颜色")
                    .font(.headline)
                Spacer()
                Button("管理色组卡") {
                    onManage()
                    model.selectedPage = .settings
                }
                .buttonStyle(.link)
            }

            if model.colorGroups.isEmpty {
                Text("还没有色组卡，可在设置中创建，也可直接自由取色。")
                    .font(.callout)
                    .foregroundStyle(.secondary)
            } else {
                ScrollView {
                    VStack(alignment: .leading, spacing: 12) {
                        ForEach(orderedGroups) { group in
                            VStack(alignment: .leading, spacing: 6) {
                                HStack {
                                    Text(group.name).font(.callout.weight(.semibold))
                                    if let areaColorHex,
                                       group.primaryHex.caseInsensitiveCompare(areaColorHex) == .orderedSame {
                                        Text("领域配色")
                                            .font(.caption2)
                                            .foregroundStyle(Color.brand)
                                    }
                                }
                                HStack(alignment: .top, spacing: 10) {
                                    VStack(spacing: 3) {
                                        ColorSwatchButton(hex: group.primaryHex, selectedHex: selectedHex, size: 26) {
                                            onSelect(group.primaryHex)
                                        }
                                        Text("主色").font(.caption2).foregroundStyle(.secondary)
                                    }
                                    Divider().frame(height: 42)
                                    VStack(alignment: .leading, spacing: 3) {
                                        FlowLayout(spacing: 4) {
                                            ForEach(Array(group.supportingHexes.enumerated()), id: \.offset) { _, hex in
                                                ColorSwatchButton(hex: hex, selectedHex: selectedHex, size: 22) {
                                                    onSelect(hex)
                                                }
                                            }
                                        }
                                        Text("辅色").font(.caption2).foregroundStyle(.secondary)
                                    }
                                }
                            }
                            .padding(12)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .background(Color.primary.opacity(0.035), in: RoundedRectangle(cornerRadius: 10))
                        }
                    }
                    .padding(4)
                }
                .frame(height: min(340, CGFloat(model.colorGroups.count) * 128))
            }

            Divider()
            HStack {
                ColorValueEditor(title: "自由取色", hex: $customHex)
                Spacer(minLength: 4)
                Button("应用") {
                    if let hex = ColorHex.normalized(customHex) { onSelect(hex) }
                }
                .buttonStyle(.borderedProminent)
                .disabled(ColorHex.normalized(customHex) == nil)
            }
        }
        .padding(18)
        .frame(width: 410)
    }
}

struct ColorGroupEditor: View {
    @Environment(\.dismiss) private var dismiss
    @State private var draft: ColorGroupCard
    @State private var harmony: ColorHarmonyStyle = .analogous
    private let isNew: Bool
    let onSave: (ColorGroupCard) -> Void

    init(group: ColorGroupCard, isNew: Bool, onSave: @escaping (ColorGroupCard) -> Void) {
        _draft = State(initialValue: group)
        self.isNew = isNew
        self.onSave = onSave
    }

    private func supportingColor(at index: Int) -> Binding<String> {
        Binding(
            get: { draft.supportingHexes.indices.contains(index) ? draft.supportingHexes[index] : "#808080" },
            set: { value in
                guard draft.supportingHexes.indices.contains(index) else { return }
                draft.supportingHexes[index] = value
            }
        )
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 18) {
            Text(isNew ? "新建色组卡" : "编辑色组卡")
                .font(.title2.bold())
            TextField("色组名称，如：暖阳", text: $draft.name)
                .textFieldStyle(.roundedBorder)
                .accessibilityLabel("色组名称")

            ScrollView {
                VStack(alignment: .leading, spacing: 18) {
                    ColorValueEditor(title: "主色", hex: $draft.primaryHex)
                    Divider()
                    HStack {
                        Text("辅色").font(.headline)
                        Spacer()
                        Picker("配色方式", selection: $harmony) {
                            ForEach(ColorHarmonyStyle.allCases) { style in
                                Text(style.title).tag(style)
                            }
                        }
                        .labelsHidden()
                        .frame(width: 110)
                        Button("生成辅色") {
                            draft.supportingHexes = ColorGroupCard.suggestedSupportingColors(
                                primaryHex: draft.primaryHex, style: harmony
                            )
                        }
                        .disabled(ColorHex.normalized(draft.primaryHex) == nil)
                    }
                    Text("可逐个取色，也可根据主色生成后微调。生成会替换当前草稿中的辅色。")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                    ForEach(draft.supportingHexes.indices, id: \.self) { index in
                        HStack {
                            ColorValueEditor(title: "辅色 \(index + 1)", hex: supportingColor(at: index))
                            Spacer()
                            Button {
                                guard draft.supportingHexes.indices.contains(index) else { return }
                                draft.supportingHexes.remove(at: index)
                            } label: {
                                Image(systemName: "minus.circle")
                            }
                            .buttonStyle(.borderless)
                            .disabled(draft.supportingHexes.count <= 1)
                            .accessibilityLabel("删除辅色 \(index + 1)")
                        }
                    }
                    Button {
                        draft.supportingHexes.append("#808080")
                    } label: {
                        Label("添加辅色", systemImage: "plus")
                    }
                    .disabled(draft.supportingHexes.count >= 12)

                    Divider()
                    Text("色卡预览").font(.headline)
                    HStack(spacing: 8) {
                        RoundedRectangle(cornerRadius: 8)
                            .fill(Color(hex: ColorHex.normalized(draft.primaryHex) ?? "#808080"))
                            .frame(width: 66, height: 56)
                        FlowLayout(spacing: 6) {
                            ForEach(Array(draft.supportingHexes.enumerated()), id: \.offset) { _, hex in
                                RoundedRectangle(cornerRadius: 6)
                                    .fill(Color(hex: ColorHex.normalized(hex) ?? "#808080"))
                                    .frame(width: 32, height: 40)
                            }
                        }
                    }
                }
                .padding(4)
            }
            Text("修改色卡不会自动更改已使用的领域和子项目颜色。")
                .font(.caption)
                .foregroundStyle(.secondary)
            HStack {
                Spacer()
                Button("取消") { dismiss() }
                    .keyboardShortcut(.cancelAction)
                Button("保存色卡") {
                    if let clean = draft.normalized {
                        onSave(clean)
                        dismiss()
                    }
                }
                .buttonStyle(.borderedProminent)
                .keyboardShortcut(.defaultAction)
                .disabled(draft.normalized == nil)
            }
        }
        .padding(24)
        .frame(width: 560, height: 650)
    }
}
