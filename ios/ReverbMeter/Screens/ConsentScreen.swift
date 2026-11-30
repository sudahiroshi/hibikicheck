import SwiftUI

/// 6.2 同意の確認と参加コード（spec 6.2）。
///
/// 参加コードの照合はサーバーで行う（spec 9.3）。段階 3 では形式だけを確かめ、
/// サーバーへの接続は段階 8 で足す。
struct ConsentScreen: View {
  /// 測定の進行。
  @Bindable var model: MeasurementFlowModel

  var body: some View {
    Form {
      Section("確認") {
        Toggle(model.texts.consentFacility, isOn: $model.facilityApproved)
        Toggle(model.texts.consentDataHandling, isOn: $model.dataHandlingUnderstood)
      }
      Section {
        TextField("参加コード", text: $model.session.participationCode)
          .textInputAutocapitalization(.characters)
          .autocorrectionDisabled()
        if !model.session.participationCode.trimmed.isEmpty, !isCodeValid {
          Text(formatGuidance)
            .font(.footnote)
            .foregroundStyle(.red)
        }
      } header: {
        Text("参加コード")
      } footer: {
        Text(model.texts.participationCodeGuidance + "\n" + formatGuidance)
      }
    }
  }

  private var isCodeValid: Bool {
    model.parameters.participationCode.isValidFormat(model.session.participationCode)
  }

  private var formatGuidance: String {
    let rules = model.parameters.participationCode
    return "英数字 \(rules.minimumLength)〜\(rules.maximumLength) 文字です。"
  }
}
