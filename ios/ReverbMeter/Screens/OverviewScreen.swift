import SwiftUI

/// 6.1 アプリの概要（spec 6.1）。
struct OverviewScreen: View {
  /// 測定の進行。
  let model: MeasurementFlowModel

  var body: some View {
    Form {
      Section {
        Label(model.texts.overviewNotice, systemImage: "exclamationmark.triangle")
          .foregroundStyle(.orange)
      }
      Section("この測定について") { Text(model.texts.overviewPurpose) }
      Section("測定の流れ") { Text(model.texts.overviewFlow) }
      Section("所要時間") { Text(model.texts.overviewDuration) }
      Section("用意するもの") { Text(model.texts.overviewThingsToBring) }
      Section("データの取り扱い") { Text(model.texts.overviewDataHandling) }
    }
  }
}
