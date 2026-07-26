import SwiftUI

struct OverlayCanvasView: View {
    @Binding var overlays: [OverlayItem]
    @Binding var selectedOverlayID: UUID?

    var body: some View {
        GeometryReader { geo in
            ZStack {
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
                        }
                    )
                }
            }
        }
    }
}

private struct OverlayItemView: View {
    @Binding var item: OverlayItem
    let canvasSize: CGSize
    let isSelected: Bool
    let onSelect: () -> Void
    let onDelete: () -> Void

    @State private var dragStart: CGPoint?
    @State private var baseScale: CGFloat = 1
    @State private var baseRotation: Angle = .zero

    var body: some View {
        content
            .padding(8)
            .overlay {
                if isSelected {
                    RoundedRectangle(cornerRadius: 6)
                        .stroke(style: StrokeStyle(lineWidth: 1.5, dash: [6, 4]))
                        .foregroundStyle(.white)
                }
            }
            .overlay(alignment: .topTrailing) {
                if isSelected {
                    Button(action: onDelete) {
                        Image(systemName: "xmark.circle.fill")
                            .font(.title3)
                            .symbolRenderingMode(.palette)
                            .foregroundStyle(.white, .red)
                    }
                    .offset(x: 10, y: -10)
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
                .font(.system(size: item.fontSize, weight: .bold))
                .foregroundStyle(item.textColor)
                .shadow(color: .black.opacity(0.65), radius: 3, x: 0, y: 1)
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
                item.position = CGPoint(
                    x: min(max(start.x + dx, 0.05), 0.95),
                    y: min(max(start.y + dy, 0.05), 0.95)
                )
            }
            .onEnded { _ in
                dragStart = nil
            }
    }

    private var magnificationGesture: some Gesture {
        MagnificationGesture()
            .onChanged { value in
                if baseScale == 1 && item.scale != 0 {
                    baseScale = item.scale
                }
                item.scale = min(max(baseScale * value, 0.35), 4.0)
                onSelect()
            }
            .onEnded { _ in
                baseScale = item.scale
            }
    }

    private var rotationGesture: some Gesture {
        RotationGesture()
            .onChanged { value in
                if baseRotation == .zero && item.rotation != .zero {
                    baseRotation = item.rotation
                }
                item.rotation = baseRotation + value
                onSelect()
            }
            .onEnded { _ in
                baseRotation = item.rotation
            }
    }
}
