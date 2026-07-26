import SwiftUI

struct OverlayCanvasView: View {
    @Binding var overlays: [OverlayItem]
    @Binding var selectedOverlayID: UUID?
    var showGrid: Bool = false
    var onChanged: (() -> Void)?

    var body: some View {
        GeometryReader { geo in
            ZStack {
                if showGrid {
                    AlignmentGrid()
                        .allowsHitTesting(false)
                }

                Color.clear
                    .contentShape(Rectangle())
                    .onTapGesture {
                        selectedOverlayID = nil
                    }

                ForEach($overlays) { $item in
                    OverlayItemView(
                        item: $item,
                        canvasSize: geo.size,
                        isSelected: selectedOverlayID == item.id,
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
                }
            }
        }
    }
}

private struct AlignmentGrid: View {
    var body: some View {
        Canvas { context, size in
            var path = Path()
            let cols = 3
            let rows = 3
            for i in 1..<cols {
                let x = size.width * CGFloat(i) / CGFloat(cols)
                path.move(to: CGPoint(x: x, y: 0))
                path.addLine(to: CGPoint(x: x, y: size.height))
            }
            for i in 1..<rows {
                let y = size.height * CGFloat(i) / CGFloat(rows)
                path.move(to: CGPoint(x: 0, y: y))
                path.addLine(to: CGPoint(x: size.width, y: y))
            }
            context.stroke(path, with: .color(.white.opacity(0.18)), lineWidth: 1)

            let center = CGPoint(x: size.width / 2, y: size.height / 2)
            let cross = Path { p in
                p.move(to: CGPoint(x: center.x - 12, y: center.y))
                p.addLine(to: CGPoint(x: center.x + 12, y: center.y))
                p.move(to: CGPoint(x: center.x, y: center.y - 12))
                p.addLine(to: CGPoint(x: center.x, y: center.y + 12))
            }
            context.stroke(cross, with: .color(EditorTheme.cyan.opacity(0.7)), lineWidth: 1.5)
        }
    }
}

private struct OverlayItemView: View {
    @Binding var item: OverlayItem
    let canvasSize: CGSize
    let isSelected: Bool
    let onSelect: () -> Void
    let onDelete: () -> Void
    let onChanged: () -> Void

    @State private var dragStart: CGPoint?
    @State private var baseScale: CGFloat = 1
    @State private var baseRotation: Angle = .zero
    @State private var gestureBegan = false

    var body: some View {
        content
            .padding(10)
            .opacity(item.opacity)
            .background {
                if isSelected {
                    RoundedRectangle(cornerRadius: 10)
                        .fill(.white.opacity(0.06))
                }
            }
            .overlay {
                if isSelected {
                    RoundedRectangle(cornerRadius: 10)
                        .stroke(EditorTheme.cyan, style: StrokeStyle(lineWidth: 1.8, dash: [7, 4]))
                        .shadow(color: EditorTheme.cyan.opacity(0.45), radius: 6)
                }
            }
            .overlay(alignment: .topTrailing) {
                if isSelected {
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
            .scaleEffect(item.scale)
            .rotationEffect(item.rotation)
            .position(
                x: item.position.x * canvasSize.width,
                y: item.position.y * canvasSize.height
            )
            .gesture(dragGesture)
            .simultaneousGesture(magnificationGesture)
            .simultaneousGesture(rotationGesture)
            .onTapGesture(perform: onSelect)
    }

    @ViewBuilder
    private var content: some View {
        switch item.type {
        case .text(let string):
            Text(string)
                .font(.system(size: item.fontSize, weight: item.fontStyle.weight, design: item.fontStyle.design))
                .foregroundStyle(item.textColor)
                .shadow(color: .black.opacity(0.7), radius: 3, x: 0, y: 1)
        case .sticker(let image):
            Image(uiImage: image)
                .resizable()
                .scaledToFit()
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
                // Soft snap to center
                if abs(x - 0.5) < 0.03 { x = 0.5 }
                if abs(y - 0.5) < 0.03 { y = 0.5 }
                item.position = CGPoint(
                    x: min(max(x, 0.05), 0.95),
                    y: min(max(y, 0.05), 0.95)
                )
            }
            .onEnded { _ in
                dragStart = nil
                onChanged()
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
                baseRotation = item.rotation
                onChanged()
            }
    }
}
