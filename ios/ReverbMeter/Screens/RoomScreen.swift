import SwiftUI

/// 6.4 部屋の情報（spec 6.4）。
///
/// 入力に合わせて見取り図と、容積 V・表面積 S を更新する。
struct RoomScreen: View {
  /// 測定の進行。
  @Bindable var model: MeasurementFlowModel

  var body: some View {
    Form {
      if !model.roomCandidates.isEmpty {
        Section("この施設で過去に入力した部屋") {
          ForEach(model.roomCandidates) { entry in
            Button {
              model.selectRoom(entry)
            } label: {
              VStack(alignment: .leading) {
                Text(entry.name)
                Text(entry.usage.label).font(.footnote).foregroundStyle(.secondary)
              }
            }
          }
        }
      }

      Section("部屋") {
        Picker("用途", selection: $model.session.room.usage) {
          ForEach(RoomUsage.allCases, id: \.self) { Text($0.label).tag($0) }
        }
        if model.session.room.usage.needsFreeText {
          TextField("用途（その他）", text: usageOtherBinding)
        }
        TextField("部屋名", text: $model.session.room.name)
      }

      Section {
        FloorPlanView(room: model.session.room)
          .frame(height: 180)
          .listRowInsets(EdgeInsets())
      } header: {
        Text("見取り図")
      } footer: {
        Text(geometryText)
      }

      Section("形と大きさ") {
        Picker("部屋の形", selection: $model.session.room.shape) {
          ForEach(RoomShape.allCases, id: \.self) { Text($0.label).tag($0) }
        }
        .pickerStyle(.segmented)
        dimensionRow("幅 W", value: $model.session.room.widthM, range: limits.dimensionRangeM)
        dimensionRow("奥行き D", value: $model.session.room.depthM, range: limits.dimensionRangeM)
      }

      if model.session.room.shape == .notched {
        Section {
          Picker("切り欠きの位置", selection: notchCornerBinding) {
            ForEach(NotchCorner.allCases, id: \.self) { Text($0.label).tag($0) }
          }
          dimensionRow(
            "切り欠きの幅", value: notchWidthBinding, range: 0.1...limits.dimensionRangeM.upperBound)
          dimensionRow(
            "切り欠きの奥行き", value: notchDepthBinding, range: 0.1...limits.dimensionRangeM.upperBound)
        } header: {
          Text("切り欠き")
        } footer: {
          Text("部屋全体を囲む長方形の幅・奥行きを上で入力し、ここで欠けている部分を入力します。")
        }
      }

      Section("天井") {
        Picker("天井", selection: $model.session.room.ceiling.type) {
          ForEach(CeilingType.allCases, id: \.self) { Text($0.label).tag($0) }
        }
        .pickerStyle(.segmented)
        switch model.session.room.ceiling.type {
        case .flat:
          dimensionRow(
            "高さ", value: $model.session.room.ceiling.heightM, range: limits.ceilingHeightRangeM)
        case .sloped:
          dimensionRow(
            "最も高い所", value: ceilingMaximumBinding, range: limits.ceilingHeightRangeM)
          dimensionRow(
            "最も低い所", value: ceilingMinimumBinding, range: limits.ceilingHeightRangeM)
        }
      }

      Section("内装") {
        Picker("床", selection: $model.session.room.finish.floor) {
          ForEach(FloorFinish.allCases, id: \.self) { Text($0.label).tag($0) }
        }
        Picker("天井の仕上げ", selection: $model.session.room.finish.ceiling) {
          ForEach(CeilingFinish.allCases, id: \.self) { Text($0.label).tag($0) }
        }
        Picker("窓の面積", selection: $model.session.room.finish.windowArea) {
          ForEach(WindowArea.allCases, id: \.self) { Text($0.label).tag($0) }
        }
        Toggle("カーテンがある", isOn: $model.session.room.finish.curtain)
        Picker("可動式の間仕切り", selection: $model.session.room.finish.partition) {
          ForEach(Partition.allCases, id: \.self) { Text($0.label).tag($0) }
        }
        Toggle("扉のない開口部で隣とつながっている", isOn: $model.session.room.finish.opening)
      }

      Section {
        ForEach(RemainingObject.allCases, id: \.self) { object in
          Toggle(object.label, isOn: remainingObjectBinding(object))
        }
      } header: {
        Text("残っている大きな物")
      } footer: {
        Text("当てはまるものをすべて選んでください。")
      }

      if !model.roomValidationMessages.isEmpty {
        Section {
          ForEach(model.roomValidationMessages, id: \.self) { message in
            Text(message).foregroundStyle(.red).font(.footnote)
          }
        }
      }
    }
  }

  private var limits: RoomInputLimits { model.parameters.roomInput }

  /// 容積と表面積の表示（spec 6.4）。
  private var geometryText: String {
    String(
      format: "容積 V 約 %.0f m³ ／ 表面積 S 約 %.0f m²",
      model.session.room.volumeM3, model.session.room.surfaceAreaM2)
  }

  /// 0.1 m 刻みで入力する行。
  private func dimensionRow(
    _ title: String, value: Binding<Double>, range: ClosedRange<Double>
  ) -> some View {
    Stepper(value: value, in: range, step: limits.stepM) {
      LabeledContent(title, value: String(format: "%.1f m", value.wrappedValue))
    }
  }

  // MARK: - 省略可能な値の受け渡し

  private var usageOtherBinding: Binding<String> {
    Binding(
      get: { model.session.room.usageOther ?? "" },
      set: { model.session.room.usageOther = $0.isEmpty ? nil : $0 })
  }

  private var notchCornerBinding: Binding<NotchCorner> {
    Binding(
      get: { model.session.room.notch?.corner ?? .leftBack },
      set: { corner in
        var notch = model.session.room.notch ?? NotchRecord()
        notch.corner = corner
        model.session.room.notch = notch
      })
  }

  private var notchWidthBinding: Binding<Double> {
    Binding(
      get: { model.session.room.notch?.widthM ?? NotchRecord().widthM },
      set: { value in
        var notch = model.session.room.notch ?? NotchRecord()
        notch.widthM = value
        model.session.room.notch = notch
      })
  }

  private var notchDepthBinding: Binding<Double> {
    Binding(
      get: { model.session.room.notch?.depthM ?? NotchRecord().depthM },
      set: { value in
        var notch = model.session.room.notch ?? NotchRecord()
        notch.depthM = value
        model.session.room.notch = notch
      })
  }

  private var ceilingMaximumBinding: Binding<Double> {
    Binding(
      get: { model.session.room.ceiling.maximumM ?? model.session.room.ceiling.heightM },
      set: { model.session.room.ceiling.maximumM = $0 })
  }

  private var ceilingMinimumBinding: Binding<Double> {
    Binding(
      get: { model.session.room.ceiling.minimumM ?? model.session.room.ceiling.heightM },
      set: { model.session.room.ceiling.minimumM = $0 })
  }

  /// 「なし」はほかと同時に選べない（spec 6.4）。
  private func remainingObjectBinding(_ object: RemainingObject) -> Binding<Bool> {
    Binding(
      get: { model.session.room.finish.remainingObjects.contains(object) },
      set: { isOn in
        var objects = model.session.room.finish.remainingObjects
        if isOn {
          if object.isExclusive {
            objects = [object]
          } else {
            objects.removeAll { $0.isExclusive }
            if !objects.contains(object) { objects.append(object) }
          }
        } else {
          objects.removeAll { $0 == object }
        }
        model.session.room.finish.remainingObjects = objects
      })
  }
}
