import AcousticsCore
import Foundation

/// 1 回のテイクで測る組み合わせ（spec 4.4.2、6.10、7.3 の `takes[].pos`）。
///
/// 1台モードでは 1 つの位置（`P1`）、2台モードでは録音側と再生側の組（`M1S1`）になる。
struct MeasurementTarget: Equatable, Sendable, Identifiable {
  /// 記録に使う記号。
  let label: String
  /// 録音側を置く位置。
  let recorder: MeasurementPosition
  /// 再生側を置く位置（1台モードは `nil`）。
  let player: MeasurementPosition?

  var id: String { label }

  /// 測る順を作る（spec 4.4.2）。
  ///
  /// 2台モードは M1S1, M1S2, M2S2, M2S1 の順（録音側の移動が最小になる）。
  /// 位置が置き換えられていても記号は変わらないので、記号で引き当てる。
  static func targets(
    for mode: MeasurementMode, positions: [MeasurementPosition]
  ) -> [MeasurementTarget] {
    switch mode {
    case .single:
      return positions.map { MeasurementTarget(label: $0.label, recorder: $0, player: nil) }
    case .dual:
      return InitialPositions.dualPairs.compactMap { pair in
        guard
          let recorder = positions.first(where: { $0.label == pair.recorder }),
          let player = positions.first(where: { $0.label == pair.player })
        else { return nil }
        return MeasurementTarget(
          label: pair.recorder + pair.player, recorder: recorder, player: player)
      }
    }
  }
}

extension MeasurementTarget {
  /// この組で動かす端末の案内（spec 6.10）。
  ///
  /// 直前の組から変わった方だけを伝える。最初の組では両方を伝える。
  func movementText(from previous: MeasurementTarget?) -> String {
    guard let player else {
      return "iPhone を \(recorder.label) の位置に置いてください。"
    }
    guard let previous, let previousPlayer = previous.player else {
      return "録音側を \(recorder.label)、再生側を \(player.label) の位置に置いてください。"
    }
    let recorderMoved = previous.recorder.label != recorder.label
    let playerMoved = previousPlayer.label != player.label
    switch (recorderMoved, playerMoved) {
    case (true, true):
      return "録音側を \(recorder.label)、再生側を \(player.label) の位置へ移してください。"
    case (true, false):
      return "録音側を \(recorder.label) の位置へ移してください。再生側はそのままです。"
    case (false, true):
      return "再生側を \(player.label) の位置へ移してください。録音側はそのままです。"
    case (false, false):
      return "どちらの端末もそのままで測ります。"
    }
  }
}
