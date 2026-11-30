import SwiftUI

/// 部屋の見取り図（spec 6.4）。
///
/// 入口側を下にして描く。座標は保育士が主な入口に立って部屋の中を見た向きで、
/// x は左→右、y は入口側の壁→奥の壁（spec 4.4.1）。
/// 段階 4 で測定位置の表示とタップを足す。
struct FloorPlanView: View {
  /// 描く部屋。
  let room: RoomRecord
  /// 図の余白。
  var padding: CGFloat = 16

  var body: some View {
    GeometryReader { geometry in
      let frame = planFrame(in: geometry.size)
      ZStack {
        Path { path in
          appendOutline(to: &path, in: frame)
        }
        .fill(Color.accentColor.opacity(0.12))
        Path { path in
          appendOutline(to: &path, in: frame)
        }
        .stroke(Color.accentColor, lineWidth: 2)

        // 入口側の壁を太く描く。
        Path { path in
          path.move(to: CGPoint(x: frame.minX, y: frame.maxY))
          path.addLine(to: CGPoint(x: frame.maxX, y: frame.maxY))
        }
        .stroke(Color.primary, lineWidth: 4)

        Text("入口側")
          .font(.caption2)
          .foregroundStyle(.secondary)
          .position(x: frame.midX, y: min(frame.maxY + 12, geometry.size.height - 8))
      }
    }
    .accessibilityLabel(
      "見取り図。幅 \(String(format: "%.1f", room.widthM)) メートル、"
        + "奥行き \(String(format: "%.1f", room.depthM)) メートル。")
  }

  /// 部屋の縦横比を保った描画領域。
  private func planFrame(in size: CGSize) -> CGRect {
    let available = CGSize(
      width: max(size.width - padding * 2, 1),
      height: max(size.height - padding * 2 - 16, 1))
    guard room.widthM > 0, room.depthM > 0 else {
      return CGRect(origin: CGPoint(x: padding, y: padding), size: available)
    }
    let scale = min(available.width / room.widthM, available.height / room.depthM)
    let drawn = CGSize(width: room.widthM * scale, height: room.depthM * scale)
    return CGRect(
      x: (size.width - drawn.width) / 2,
      y: (size.height - 16 - drawn.height) / 2,
      width: drawn.width, height: drawn.height)
  }

  /// 部屋の輪郭。凹凸の場合は切り欠きを除いた形にする。
  private func appendOutline(to path: inout Path, in frame: CGRect) {
    guard room.shape == .notched, let notch = room.notch,
      notch.widthM > 0, notch.depthM > 0,
      notch.widthM < room.widthM, notch.depthM < room.depthM
    else {
      path.addRect(frame)
      return
    }
    let notchWidth = frame.width * notch.widthM / room.widthM
    let notchHeight = frame.height * notch.depthM / room.depthM
    // 画面では上が奥（y が大きい側）になる。
    let notchRect: CGRect
    switch notch.corner {
    case .leftBack:
      notchRect = CGRect(x: frame.minX, y: frame.minY, width: notchWidth, height: notchHeight)
    case .rightBack:
      notchRect = CGRect(
        x: frame.maxX - notchWidth, y: frame.minY, width: notchWidth, height: notchHeight)
    case .leftFront:
      notchRect = CGRect(
        x: frame.minX, y: frame.maxY - notchHeight, width: notchWidth, height: notchHeight)
    case .rightFront:
      notchRect = CGRect(
        x: frame.maxX - notchWidth, y: frame.maxY - notchHeight, width: notchWidth,
        height: notchHeight)
    }
    path.addPath(Path(frame).subtracting(Path(notchRect)))
  }
}
