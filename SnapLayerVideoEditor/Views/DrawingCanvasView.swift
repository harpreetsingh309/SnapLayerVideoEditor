import SwiftUI
import UIKit

struct DrawingCanvasView: View {
    var backgroundImage: UIImage? = nil
    var onComplete: (UIImage) -> Void
    var onCancel: () -> Void

    @State private var strokes: [(color: Color, points: [CGPoint])] = []
    @State private var currentStroke: [CGPoint] = []
    @State private var inkColor: Color = EditorTheme.cyan
    @State private var lineWidth: CGFloat = 6
    @State private var canvasSize: CGSize = .zero

    private let palette: [Color] = [
        EditorTheme.cyan, .white, EditorTheme.amber, EditorTheme.coral, .black, .green
    ]

    var body: some View {
        NavigationStack {
            VStack(spacing: 12) {
                ZStack {
                    RoundedRectangle(cornerRadius: 16, style: .continuous)
                        .fill(Color.black.opacity(0.85))
                    RoundedRectangle(cornerRadius: 16, style: .continuous)
                        .strokeBorder(EditorTheme.cyan.opacity(0.3), lineWidth: 1)

                    GeometryReader { geo in
                        ZStack {
                            if let backgroundImage {
                                Image(uiImage: backgroundImage)
                                    .resizable()
                                    .scaledToFit()
                                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                                    .opacity(0.95)
                            }

                            Canvas { context, _ in
                                for stroke in strokes {
                                    guard stroke.points.count > 1 else { continue }
                                    var path = Path()
                                    path.addLines(stroke.points)
                                    context.stroke(
                                        path,
                                        with: .color(stroke.color),
                                        style: StrokeStyle(lineWidth: lineWidth, lineCap: .round, lineJoin: .round)
                                    )
                                }
                                if currentStroke.count > 1 {
                                    var path = Path()
                                    path.addLines(currentStroke)
                                    context.stroke(
                                        path,
                                        with: .color(inkColor),
                                        style: StrokeStyle(lineWidth: lineWidth, lineCap: .round, lineJoin: .round)
                                    )
                                }
                            }
                            .gesture(
                                DragGesture(minimumDistance: 0)
                                    .onChanged { value in
                                        currentStroke.append(value.location)
                                    }
                                    .onEnded { _ in
                                        if !currentStroke.isEmpty {
                                            strokes.append((color: inkColor, points: currentStroke))
                                            currentStroke = []
                                        }
                                    }
                            )
                        }
                        .onAppear { canvasSize = geo.size }
                        .onChange(of: geo.size) { _, size in canvasSize = size }
                    }
                    .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .padding(.horizontal)

                HStack(spacing: 10) {
                    ForEach(Array(palette.enumerated()), id: \.offset) { _, color in
                        Circle()
                            .fill(color)
                            .frame(width: 28, height: 28)
                            .overlay {
                                Circle().stroke(.white.opacity(inkColor == color ? 0.9 : 0.15), lineWidth: 2)
                            }
                            .onTapGesture { inkColor = color }
                    }
                    Spacer()
                    Slider(value: $lineWidth, in: 2...16)
                        .frame(width: 100)
                        .tint(EditorTheme.cyan)
                }
                .padding(.horizontal)

                HStack {
                    Button("Undo") {
                        _ = strokes.popLast()
                    }
                    .disabled(strokes.isEmpty)

                    Button("Clear") {
                        strokes.removeAll()
                        currentStroke.removeAll()
                    }
                    .disabled(strokes.isEmpty && currentStroke.isEmpty)

                    Spacer()
                }
                .padding(.horizontal)
                .foregroundStyle(.white)
            }
            .background(EditorTheme.ink.ignoresSafeArea())
            .navigationTitle(backgroundImage == nil ? "Draw" : "Draw on Frame")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel", action: onCancel)
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Add") {
                        if let image = renderImage() {
                            onComplete(image)
                        }
                    }
                    .disabled(strokes.isEmpty)
                }
            }
        }
    }

    private func renderImage() -> UIImage? {
        let size: CGSize
        if let backgroundImage {
            size = backgroundImage.size
        } else {
            let side = max(canvasSize.width, canvasSize.height, 512)
            size = CGSize(width: side, height: side)
        }

        let renderer = UIGraphicsImageRenderer(size: size)
        return renderer.image { ctx in
            if let backgroundImage {
                backgroundImage.draw(in: CGRect(origin: .zero, size: size))
            } else {
                UIColor.clear.setFill()
                ctx.fill(CGRect(origin: .zero, size: size))
            }

            let scaleX = size.width / max(canvasSize.width, 1)
            let scaleY = size.height / max(canvasSize.height, 1)
            let strokeScale = (scaleX + scaleY) / 2

            for stroke in strokes {
                guard let first = stroke.points.first else { continue }
                UIColor(stroke.color).setStroke()
                let path = UIBezierPath()
                path.lineCapStyle = .round
                path.lineJoinStyle = .round
                path.lineWidth = lineWidth * strokeScale
                path.move(to: CGPoint(x: first.x * scaleX, y: first.y * scaleY))
                for point in stroke.points.dropFirst() {
                    path.addLine(to: CGPoint(x: point.x * scaleX, y: point.y * scaleY))
                }
                path.stroke()
            }
        }
    }
}
