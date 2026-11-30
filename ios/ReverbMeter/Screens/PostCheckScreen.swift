import SwiftUI

/// 6.11 全体の事後確認（spec 6.11）。
struct PostCheckScreen: View {
  /// 測定の進行。
  @Bindable var model: MeasurementFlowModel

  var body: some View {
    Form {
      Section {
        Picker("変えなかった", selection: conditionsBinding) {
          Text("変えていない").tag(true)
          Text("変えた").tag(false)
        }
        .pickerStyle(.segmented)
        .labelsHidden()
      } header: {
        Text("測定中に部屋の状態（窓、ドア、エアコン、間仕切りなど）を変えませんでしたか？")
      }

      Section {
        TextField("自由にお書きください", text: noteBinding, axis: .vertical)
          .lineLimit(3...6)
      } header: {
        Text(conditionsBinding.wrappedValue ? "気づいたこと（任意）" : "変えた内容と気づいたこと")
      } footer: {
        Text(
          conditionsBinding.wrappedValue
            ? "測定中に気になったことがあれば書いてください。"
            : "どの状態をいつ変えたかを書いてください。解析のときに参考にします。")
      }
    }
  }

  private var conditionsBinding: Binding<Bool> {
    Binding(
      get: { model.session.postCheck?.conditionsUnchanged ?? true },
      set: { value in
        var record = model.session.postCheck ?? PostCheckRecord()
        record.conditionsUnchanged = value
        model.session.postCheck = record
      })
  }

  private var noteBinding: Binding<String> {
    Binding(
      get: { model.session.postCheck?.note ?? "" },
      set: { value in
        var record = model.session.postCheck ?? PostCheckRecord()
        record.note = value
        model.session.postCheck = record
      })
  }
}
