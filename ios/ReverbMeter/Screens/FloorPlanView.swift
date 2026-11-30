import SwiftUI

/// 見取り図に重ねて示す「置けない場所」（spec 4.4.5）。
struct ForbiddenZones: Equatable, Sendable {
  /// 壁から離すべき距離 [m]。
  var wallMarginM: Double
  /// 中心線の帯の幅の割合（幅・奥行きに対する片側の割合）。
  var centerBandFraction: Double
}

/// 部屋の見取り図（spec 6.4、4.4.3、4.4.5）。
///
/// 入口側を下にして描く。座標は保育士が主な入口に立って部屋の中を見た向きで、
/// x は左→右、y は入口側の壁→奥の壁（spec 4.4.1）。
struct FloorPlanView: View {
  /// 描く部屋。
  let room: RoomRecord
  /// 重ねて描く測定位置。
  var positions: [MeasurementPosition] = []
  /// 強調する位置の記号。
  var highlightedLabel: String?
  /// 「置けない場所」を示す場合に指定する。
  var forbiddenZones: ForbiddenZones?
  /// 図をタップしたときに呼ぶ。指定するとタップを受け付ける。
  var onTap: ((RoomPoint) -> Void)?
  /// 図の余白。
  var padding: CGFloat = 16

  var body: some View {
    GeometryReader { geometry in
      let frame = planFrame(in: geometry.size)
      ZStack(alignment: .topLeading) {
        outline(in: frame)
        if let forbiddenZones {
          forbiddenOverlay(zones: forbiddenZones, in: frame)
        }
        notchOverlay(in: frame)
        entranceWall(in: frame)
        ForEach(positions) { position in
          marker(for: position, in: frame)
        }
        Text("入口側")
          .font(.caption2)
          .foregroundStyle(.secondary)
          .position(x: frame.midX, y: min(frame.maxY + 12, geometry.size.height - 8))
      }
      .contentShape(Rectangle())
      .gesture(tapGesture(in: frame))
    }
    .accessibilityLabel(
      "見取り図。幅 \(String(format: "%.1f", room.widthM)) メートル、"
        + "奥行き \(String(format: "%.1f", room.depthM)) メートル。")
  }

  // MARK: - 部品

  private func outline(in frame: CGRect) -> some View {
    ZStack {
      Path { appendOutline(to: &$0, in: frame) }
        .fill(Color.accentColor.opacity(0.12))
      Path { appendOutline(to: &$0, in: frame) }
        .stroke(Color.accentColor, lineWidth: 2)
    }
  }

  /// 入口側の壁を太く描く。
  private func entranceWall(in frame: CGRect) -> some View {
    Path { path in
      path.move(to: CGPoint(x: frame.minX, y: frame.maxY))
      path.addLine(to: CGPoint(x: frame.maxX, y: frame.maxY))
    }
    .stroke(Color.primary, lineWidth: 4)
  }

  /// 切り欠きを色付けして示す（spec 4.4.5）。
  @ViewBuilder
  private func notchOverlay(in frame: CGRect) -> some View {
    if let rect = notchRectInView(frame) {
      Rectangle()
        .fill(Color.orange.opacity(0.25))
        .frame(width: rect.width, height: rect.height)
        .position(x: rect.midX, y: rect.midY)
    }
  }

  /// 壁ぎわと中心線の帯を示す（spec 4.4.5）。
  private func forbiddenOverlay(zones: ForbiddenZones, in frame: CGRect) -> some View {
    let scaleX = frame.width / max(room.widthM, 0.001)
    let scaleY = frame.height / max(room.depthM, 0.001)
    let marginX = zones.wallMarginM * scaleX
    let marginY = zones.wallMarginM * scaleY
    let inner = frame.insetBy(dx: min(marginX, frame.width / 2), dy: min(marginY, frame.height / 2))
    let centerBandWidth = frame.width * zones.centerBandFraction * 2
    let centerBandHeight = frame.height * zones.centerBandFraction * 2

    return ZStack {
      Path { path in
        path.addRect(frame)
        path.addRect(inner)
      }
      .fill(Color.red.opacity(0.15), style: FillStyle(eoFill: true))
      Rectangle()
        .fill(Color.red.opacity(0.15))
        .frame(width: centerBandWidth, height: frame.height)
        .position(x: frame.midX, y: frame.midY)
      Rectangle()
        .fill(Color.red.opacity(0.15))
        .frame(width: frame.width, height: centerBandHeight)
        .position(x: frame.midX, y: frame.midY)
    }
  }

  private func marker(for position: MeasurementPosition, in frame: CGRect) -> some View {
    let point = viewPoint(
      RoomPoint(
        xM: position.xM(widthM: room.widthM), yM: position.yM(depthM: room.depthM)), in: frame)
    let isHighlighted = position.label == highlightedLabel
    return Text(position.label)
      .font(.caption2.bold())
      .foregroundStyle(.white)
      .padding(5)
      .background(
        Circle().fill(position.role == .player ? Color.purple : Color.blue)
          .opacity(isHighlighted ? 1.0 : 0.75)
      )
      .overlay(Circle().stroke(Color.white, lineWidth: isHighlighted ? 2 : 0))
      .position(point)
  }

  private func tapGesture(in frame: CGRect) -> some Gesture {
    DragGesture(minimumDistance: 0)
      .onEnded { value in
        guard let onTap else { return }
        onTap(roomPoint(value.location, in: frame))
      }
  }

  // MARK: - 座標の変換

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

  /// 実寸の点を画面の座標にする。奥（y が大きい側）が上になる。
  private func viewPoint(_ point: RoomPoint, in frame: CGRect) -> CGPoint {
    CGPoint(
      x: frame.minX + frame.width * point.xM / max(room.widthM, 0.001),
      y: frame.maxY - frame.height * point.yM / max(room.depthM, 0.001))
  }

  /// 画面の座標を実寸の点にする。
  private func roomPoint(_ location: CGPoint, in frame: CGRect) -> RoomPoint {
    let fx = (location.x - frame.minX) / max(frame.width, 0.001)
    let fy = (frame.maxY - location.y) / max(frame.height, 0.001)
    return RoomPoint(
      xM: min(max(Double(fx), 0), 1) * room.widthM,
      yM: min(max(Double(fy), 0), 1) * room.depthM)
  }

  /// 切り欠きの矩形（画面の座標）。
  private func notchRectInView(_ frame: CGRect) -> CGRect? {
    guard room.shape == .notched, let notch = room.notch,
      notch.widthM > 0, notch.depthM > 0,
      notch.widthM < room.widthM, notch.depthM < room.depthM
    else { return nil }
    let width = frame.width * notch.widthM / room.widthM
    let height = frame.height * notch.depthM / room.depthM
    switch notch.corner {
    case .leftBack:
      return CGRect(x: frame.minX, y: frame.minY, width: width, height: height)
    case .rightBack:
      return CGRect(x: frame.maxX - width, y: frame.minY, width: width, height: height)
    case .leftFront:
      return CGRect(x: frame.minX, y: frame.maxY - height, width: width, height: height)
    case .rightFront:
      return CGRect(x: frame.maxX - width, y: frame.maxY - height, width: width, height: height)
    }
  }

  /// 部屋の輪郭。凹凸の場合は切り欠きを除いた形にする。
  private func appendOutline(to path: inout Path, in frame: CGRect) {
    guard let notchRect = notchRectInView(frame) else {
      path.addRect(frame)
      return
    }
    path.addPath(Path(frame).subtracting(Path(notchRect)))
  }
}
