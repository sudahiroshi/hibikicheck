import SwiftUI

/// 6.3 施設情報（spec 6.3）。
struct FacilityScreen: View {
  /// 測定の進行。
  @Bindable var model: MeasurementFlowModel

  var body: some View {
    Form {
      if !model.history.facilities.isEmpty {
        Section("過去に入力した施設") {
          ForEach(model.history.facilities, id: \.name) { facility in
            Button {
              model.selectFacility(facility)
            } label: {
              VStack(alignment: .leading) {
                Text(facility.name)
                Text("\(facility.prefecture) \(facility.city)")
                  .font(.footnote)
                  .foregroundStyle(.secondary)
              }
            }
          }
        }
      }

      Section("施設") {
        Picker("都道府県", selection: $model.session.facility.prefecture) {
          Text("選んでください").tag("")
          ForEach(Prefectures.all, id: \.self) { Text($0).tag($0) }
        }
        TextField("市町村", text: $model.session.facility.city)
        TextField("施設名", text: $model.session.facility.name)
      }
    }
  }
}
