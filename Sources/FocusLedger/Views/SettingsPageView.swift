import SwiftUI

struct SettingsPageView: View {
    @EnvironmentObject private var model: AppModel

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
        }
        .formStyle(.grouped)
    }
}
