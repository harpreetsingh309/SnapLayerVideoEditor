import SwiftUI

struct OverlayCanvasView: View {
    @Binding var overlays: [OverlayItem]
    @Binding var selectedOverlayID: UUID?
    var showGrid: Bool = false
    var aspectGuide: AspectGuide = .free
    var playbackTime: Double = 0
    /// Leave the player control strip tappable underneath.
    var controlsBottomInset: CGFloat = 0
    var onChanged: (() -> Void)?

    var body: some View {
        GeometryReader { geo in
            ZStack {
                if showGrid {
                    AlignmentGrid()
                        .allowsHitTesting(false)
                }

                AspectGuideOverlay(guide: aspectGuide, size: geo.size)
                    .allowsHitTesting(false)

                // Hit target for deselect — excludes bottom controls region.
                VStack(spacing: 0) {
                    Color.clear
                        .contentShape(Rectangle())
                        .onTapGesture {
                            selectedOverlayID = nil
                        }
                    Color.clear
                        .frame(height: controlsBottomInset)
                        .allowsHitTesting(false)
                }

                ForEach($overlays) { $item in
                    let isSelected = selectedOverlayID == item.id
                    let fadeOpacity = isSelected ? 1.0 : item.visibilityOpacity(at: playbackTime)
                    OverlayItemView(
                        item: $item,
                        canvasSize: geo.size,
                        isSelected: isSelected,
                        aspectGuide: aspectGuide,
                        onSelect: { selectedOverlayID = item.id },
                        onDelete: {
                            overlays.removeAll { $0.id == item.id }
                            if selectedOverlayID == item.id {
                                selectedOverlayID = nil
                            }
                            onChanged?()
                        },
                        onChanged: { onChanged?() }
                    )
                    .opacity(fadeOpacity)
                    .allowsHitTesting(fadeOpacity > 0.05 || isSelected)
                }
            }
        }
    }
}

private struct AspectGuideOverlay: View {
    let guide: AspectGuide
    let size: CGSize

    var body: some View {
        GeometryReader { _ in
            if let ratio = guide.ratio {
                let frame = fittedRect(ratio: ratio, in: size)
                ZStack {
                    Color.black.opacity(0.45)
                        .mask(
                            Rectangle()
                                .overlay {
                                    Rectangle()
                                        .frame(width: frame.width, height: frame.height)
                                        .position(x: frame.midX, y: frame.midY)
                                        .blendMode(.destinationOut)
                                }
                                .compositingGroup()
                        )
                    Rectangle()
                        .stroke(EditorTheme.cyan.opacity(0.7), style: StrokeStyle(lineWidth: 1.2, dash: [6, 4]))
                        .frame(width: frame.width, height: frame.height)
                        .position(x: frame.midX, y: frame.midY)
                }
            }
        }
    }

    private func fittedRect(ratio: CGFloat, in size: CGSize) -> CGRect {
        let canvasRatio = size.width / max(size.height, 1)
        if canvasRatio > ratio {
            let height = size.height
            let width = height * ratio
            return CGRect(x: (size.width - width) / 2, y: 0, width: width, height: height)
        } else {
            let width = size.width
            let height = width / ratio
            return CGRect(x: 0, y: (size.height - height) / 2, width: width, height: height)
        }
    }
}

private struct AlignmentGrid: View {
    var body: some View {
        Canvas { context, size in
            var path = Path()
            for i in 1..<3 {
                let x = size.width * CGFloat(i) / 3
                path.move(to: CGPoint(x: x, y: 0))
                path.addLine(to: CGPoint(x: x, y: size.height))
                let y = size.height * CGFloat(i) / 3
                path.move(to: CGPoint(x: 0, y: y))
                path.addLine(to: CGPoint(x: size.width, y: y))
            }
            context.stroke(path, with: .color(.white.opacity(0.18)), lineWidth: 1)

            let center = CGPoint(x: size.width / 2, y: size.height / 2)
            var cross = Path()
            cross.move(to: CGPoint(x: center.x - 12, y: center.y))
            cross.addLine(to: CGPoint(x: center.x + 12, y: center.y))
            cross.move(to: CGPoint(x: center.x, y: center.y - 12))
            cross.addLine(to: CGPoint(x: center.x, y: center.y + 12))
            context.stroke(cross, with: .color(EditorTheme.cyan.opacity(0.7)), lineWidth: 1.5)
        }
    }
}

private struct OverlayItemView: View {
    @Binding var item: OverlayItem
    let canvasSize: CGSize
    let isSelected: Bool
    var aspectGuide: AspectGuide = .free
    let onSelect: () -> Void
    let onDelete: () -> Void
    let onChanged: () -> Void

    @State private var dragStart: CGPoint?
    @State private var baseScale: CGFloat = 1
    @State private var baseRotation: Angle = .zero
    @State private var gestureBegan = false

    /// Normalized crop bounds in canvas space (0…1). Full canvas when free.
    private var clampBounds: (minX: CGFloat, maxX: CGFloat, minY: CGFloat, maxY: CGFloat) {
        guard let ratio = aspectGuide.ratio else {
            return (0.05, 0.95, 0.05, 0.95)
        }
        let crop = fittedRect(ratio: ratio, in: canvasSize)
        let minX = crop.minX / max(canvasSize.width, 1)
        let maxX = crop.maxX / max(canvasSize.width, 1)
        let minY = crop.minY / max(canvasSize.height, 1)
        let maxY = crop.maxY / max(canvasSize.height, 1)
        let pad: CGFloat = 0.02
        return (
            min(minX + pad, maxX - pad),
            max(maxX - pad, minX + pad),
            min(minY + pad, maxY - pad),
            max(maxY - pad, minY + pad)
        )
    }

    var body: some View {
        content
            .padding(10)
            .opacity(item.opacity)
            .scaleEffect(x: item.flipHorizontal ? -1 : 1, y: item.flipVertical ? -1 : 1)
            .background {
                if isSelected {
                    RoundedRectangle(cornerRadius: 10)
                        .fill(.white.opacity(0.06))
                }
            }
            .overlay {
                if isSelected {
                    RoundedRectangle(cornerRadius: 10)
                        .stroke(
                            item.isLocked ? EditorTheme.amber : EditorTheme.cyan,
                            style: StrokeStyle(lineWidth: 1.8, dash: [7, 4])
                        )
                        .shadow(color: (item.isLocked ? EditorTheme.amber : EditorTheme.cyan).opacity(0.45), radius: 6)
                }
            }
            .overlay(alignment: .topTrailing) {
                if isSelected && !item.isLocked {
                    Button(action: onDelete) {
                        Image(systemName: "xmark.circle.fill")
                            .font(.title3)
                            .symbolRenderingMode(.palette)
                            .foregroundStyle(.white, EditorTheme.coral)
                            .shadow(radius: 2)
                    }
                    .offset(x: 12, y: -12)
                }
            }
            .overlay(alignment: .topLeading) {
                if isSelected && item.isLocked {
                    Image(systemName: "lock.fill")
                        .font(.caption.weight(.bold))
                        .foregroundStyle(EditorTheme.amber)
                        .padding(5)
                        .background(.black.opacity(0.55), in: Circle())
                        .offset(x: -10, y: -10)
                }
            }
            .scaleEffect(item.scale)
            .rotationEffect(item.rotation)
            .position(
                x: item.position.x * canvasSize.width,
                y: item.position.y * canvasSize.height
            )
            .gesture(item.isLocked ? nil : dragGesture)
            .simultaneousGesture(item.isLocked ? nil : magnificationGesture)
            .simultaneousGesture(item.isLocked ? nil : rotationGesture)
            .onTapGesture(perform: onSelect)
    }

    @ViewBuilder
    private var content: some View {
        switch item.type {
        case .text(let string):
            let label = Text(string)
                .font(.system(size: item.fontSize, weight: item.fontStyle.weight, design: item.fontStyle.design))
                .foregroundStyle(item.textColor)
                .shadow(color: .black.opacity(0.7), radius: 3, x: 0, y: 1)
                .overlay {
                    if item.showOutline {
                        Text(string)
                            .font(.system(size: item.fontSize, weight: item.fontStyle.weight, design: item.fontStyle.design))
                            .foregroundStyle(.clear)
                            .shadow(color: .black, radius: 0, x: 1, y: 0)
                            .shadow(color: .black, radius: 0, x: -1, y: 0)
                            .shadow(color: .black, radius: 0, x: 0, y: 1)
                            .shadow(color: .black, radius: 0, x: 0, y: -1)
                    }
                }

            if item.hasBackground {
                label
                    .padding(.horizontal, 14)
                    .padding(.vertical, 8)
                    .background(item.backgroundColor, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
            } else {
                label
            }
        case .sticker(let image):
            Image(uiImage: image)
                .resizable()
                .scaledToFit()
                .frame(width: 120, height: 120)
        case .shape(let kind):
            ShapeOverlayView(kind: kind, color: item.textColor)
                .frame(width: 120, height: 120)
        }
    }

    private var dragGesture: some Gesture {
        DragGesture()
            .onChanged { value in
                if dragStart == nil {
                    dragStart = item.position
                    onSelect()
                }
                guard let start = dragStart else { return }
                let dx = value.translation.width / max(canvasSize.width, 1)
                let dy = value.translation.height / max(canvasSize.height, 1)
                var x = start.x + dx
                var y = start.y + dy
                if abs(x - 0.5) < 0.03 { x = 0.5 }
                if abs(y - 0.5) < 0.03 { y = 0.5 }
                let bounds = clampBounds
                item.position = CGPoint(
                    x: min(max(x, bounds.minX), bounds.maxX),
                    y: min(max(y, bounds.minY), bounds.maxY)
                )
            }
            .onEnded { _ in
                dragStart = nil
                onChanged()
            }
    }

    private func fittedRect(ratio: CGFloat, in size: CGSize) -> CGRect {
        let canvasRatio = size.width / max(size.height, 1)
        if canvasRatio > ratio {
            let height = size.height
            let width = height * ratio
            return CGRect(x: (size.width - width) / 2, y: 0, width: width, height: height)
        } else {
            let width = size.width
            let height = width / ratio
            return CGRect(x: 0, y: (size.height - height) / 2, width: width, height: height)
        }
    }

    private var magnificationGesture: some Gesture {
        MagnificationGesture()
            .onChanged { value in
                if !gestureBegan {
                    baseScale = item.scale
                    gestureBegan = true
                    onSelect()
                }
                item.scale = min(max(baseScale * value, 0.35), 4.0)
            }
            .onEnded { _ in
                gestureBegan = false
                baseScale = item.scale
                onChanged()
            }
    }

    private var rotationGesture: some Gesture {
        RotationGesture()
            .onChanged { value in
                if !gestureBegan {
                    baseRotation = item.rotation
                    gestureBegan = true
                    onSelect()
                }
                item.rotation = baseRotation + value
            }
            .onEnded { _ in
                gestureBegan = false
                // Snap to 15°
                let degrees = item.rotation.degrees
                let snapped = (degrees / 15.0).rounded() * 15.0
                if abs(degrees - snapped) < 6 {
                    item.rotation = .degrees(snapped)
                }
                baseRotation = item.rotation
                onChanged()
            }
    }
}

private struct ShapeOverlayView: View {
    let kind: OverlayShapeKind
    let color: Color

    var body: some View {
        Canvas { context, size in
            let rect = CGRect(origin: .zero, size: size).insetBy(dx: 10, dy: 10)
            var path = Path()
            switch kind {
            case .circle:
                path.addEllipse(in: rect)
            case .rect:
                path.addRoundedRect(in: rect, cornerSize: CGSize(width: 14, height: 14))
            case .line:
                path.move(to: CGPoint(x: rect.minX, y: rect.midY))
                path.addLine(to: CGPoint(x: rect.maxX, y: rect.midY))
            case .arrow:
                path.move(to: CGPoint(x: rect.minX, y: rect.maxY - 8))
                path.addLine(to: CGPoint(x: rect.maxX - 18, y: rect.minY + 18))
                path.addLine(to: CGPoint(x: rect.maxX - 18, y: rect.minY + 36))
                path.move(to: CGPoint(x: rect.maxX - 18, y: rect.minY + 18))
                path.addLine(to: CGPoint(x: rect.maxX - 36, y: rect.minY + 18))
            }
            context.stroke(
                path,
                with: .color(color),
                style: StrokeStyle(lineWidth: kind == .line ? 8 : 5, lineCap: .round, lineJoin: .round)
            )
            if kind == .circle || kind == .rect {
                context.fill(path, with: .color(color.opacity(0.18)))
            }
        }
        .shadow(color: .black.opacity(0.35), radius: 3, y: 1)
    }
}
