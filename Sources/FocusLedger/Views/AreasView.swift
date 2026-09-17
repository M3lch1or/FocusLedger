import FocusLedgerCore
import SwiftUI

struct AreasView: View {
    @EnvironmentObject private var model: AppModel
    @State private var newName = ""
    @State private var selectedColor = AreaPalette.colors[0]

    var body: some View {
        VStack(spacing: 0) {
            if model.areas.isEmpty {
                ContentUnavailableView(
                    "还没有领域",
                    systemImage: "square.grid.2x2",
                    description: Text("创建第一个领域，例如“算法”或“科研”。")
                )
                .frame(maxHeight: .infinity)
            } else {
                List {
                    ForEach(model.areas) { area in
                        AreaRow(area: area)
                    }
                }
            }

            Divider()
            VStack(alignment: .leading, spacing: 14) {
                Text("新建领域").font(.headline)
                HStack(spacing: 12) {
                    TextField("领域名称", text: $newName)
                        .textFieldStyle(.roundedBorder)
                        .onSubmit(addArea)
                    PalettePicker(selectedHex: $selectedColor)
                    Button("添加", action: addArea)
                        .buttonStyle(.borderedProminent)
                        .disabled(newName.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                }
            }
            .padding(20)
            .background(.bar)
        }
        .navigationTitle("领域")
    }

    private func addArea() {
        model.addArea(name: newName, colorHex: selectedColor)
        newName = ""
    }
}

private struct AreaRow: View {
    @EnvironmentObject private var model: AppModel
    let area: FocusArea
    @State private var name: String
    @State private var colorHex: String

    init(area: FocusArea) {
        self.area = area
        _name = State(initialValue: area.name)
        _colorHex = State(initialValue: area.colorHex)
    }

    var body: some View {
        HStack(spacing: 14) {
            Circle()
                .fill(Color(hex: colorHex))
                .frame(width: 13, height: 13)
            TextField("领域名称", text: $name)
                .textFieldStyle(.plain)
                .onSubmit(save)
            PalettePicker(selectedHex: $colorHex)
                .onChange(of: colorHex) { _, _ in save() }
            Button {
                model.deleteArea(area)
            } label: {
                Image(systemName: "trash")
            }
            .buttonStyle(.borderless)
            .foregroundStyle(.secondary)
            .help("删除领域；已有历史记录不会被删除")
        }
        .padding(.vertical, 7)
        .onChange(of: name) { _, _ in
            // Text field submission saves the final value; avoid disk writes per keystroke.
        }
    }

    private func save() {
        model.updateArea(area, name: name, colorHex: colorHex)
    }
}

struct PalettePicker: View {
    @Binding var selectedHex: String

    var body: some View {
        HStack(spacing: 5) {
            ForEach(AreaPalette.colors, id: \.self) { hex in
                Button {
                    selectedHex = hex
                } label: {
                    Circle()
                        .fill(Color(hex: hex))
                        .frame(width: 16, height: 16)
                        .overlay {
                            if selectedHex == hex {
                                Circle().stroke(.primary, lineWidth: 2)
                                    .padding(-3)
                            }
                        }
                }
                .buttonStyle(.plain)
                .help(hex)
            }
        }
    }
}

enum AreaPalette {
    static let colors = [
        "#FF5A5F", "#FF9F0A", "#FFD60A", "#30D158",
        "#64D2FF", "#0A84FF", "#BF5AF2", "#FF375F",
    ]
}
