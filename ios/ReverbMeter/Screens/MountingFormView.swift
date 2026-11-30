import AcousticsCore
import SwiftUI

/// 設置方法の選択と、方法ごとの入力（spec 4.5）。
struct MountingFormView: View {
  /// 位置の記号。
  let label: String
  /// 位置の役割（三脚の高さの目安に使う）。
  let role: PositionRole
  /// 設置方法の記録。
  @Binding var mounting: MountingRecord
  /// 案内に使うパラメータ。
  let parameters: MountingParameters
  /// 変更できるか（測定中は変更させない）。
  var isEditable: Bool = true

  var body: some View {
    Picker("設置方法", selection: $mounting.method) {
      // 優先順位は三脚 → 椅子や机の上 → 手持ち（spec 4.5）。
      ForEach(MountingMethod.allCases.sorted { $0.priority < $1.priority }, id: \.self) {
        Text($0.label).tag($0)
      }
    }
    .disabled(!isEditable)

    Text(MountingGuidance.note(for: mounting.method, role: role, parameters: parameters))
      .font(.footnote)
      .foregroundStyle(.secondary)

    switch mounting.method {
    case .tripod:
      Stepper(value: heightBinding, in: 0.3...2.0, step: 0.1) {
        LabeledContent("高さ", value: String(format: "%.1f m", heightBinding.wrappedValue))
      }
      .disabled(!isEditable)
    case .furniture:
      Picker("置いた物", selection: objectBinding) {
        ForEach(PlacementObject.allCases, id: \.self) { Text($0.label).tag($0) }
      }
      .disabled(!isEditable)
    case .handheld:
      Stepper(value: peopleBinding, in: 1...20) {
        LabeledContent("室内の人数", value: "\(peopleBinding.wrappedValue) 人")
      }
      .disabled(!isEditable)
    }
  }

  private var defaultHeightM: Double {
    role == .player ? parameters.tripodHeightPlayerM : parameters.tripodHeightRecorderM
  }

  private var heightBinding: Binding<Double> {
    Binding(
      get: { mounting.heightM ?? defaultHeightM },
      set: { mounting.heightM = $0 })
  }

  private var objectBinding: Binding<PlacementObject> {
    Binding(
      get: { mounting.object.flatMap(PlacementObject.init(rawValue:)) ?? .childDesk },
      set: { mounting.object = $0.rawValue })
  }

  private var peopleBinding: Binding<Int> {
    Binding(
      get: { mounting.peopleInRoom ?? 1 },
      set: { mounting.peopleInRoom = $0 })
  }
}
