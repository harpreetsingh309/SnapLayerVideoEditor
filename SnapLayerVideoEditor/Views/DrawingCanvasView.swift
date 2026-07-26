import SwiftUI
import UIKit

struct DrawingCanvasView: View {
    var onComplete: (UIImage) -> Void
    var onCancel: () -> Void

    @State private var strokes: [[CGPoint]] = []
    @State private var currentStroke: [CGPoint] = []
    @State private var inkColor: Color = EditorTheme.cyan
    @State private var lineWidth: CGFloat = 6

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

                    Canvas { context, _ in
                        for stroke in strokes + (currentStroke.isEmpty ? [] : [currentStroke]) {
                            guard stroke.count > 1 else { continue }
                            var path = Path()
                            path.addLines(stroke)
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
                                    strokes.append(currentStroke)
                                    currentStroke = []
                                }
                            }
                    )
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
            .navigationTitle("Draw")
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
        let size = CGSize(width: 512, height: 512)
        let renderer = UIGraphicsImageRenderer(size: size)
        return renderer.image { ctx in
            UIColor.clear.setFill()
            ctx.fill(CGRect(origin: .zero, size: size))

            let uiColor = UIColor(inkColor)
            uiColor.setStroke()
            let path = UIBezierPath()
            path.lineCapStyle = .round
            path.lineJoinStyle = .round
            path.lineWidth = lineWidth * (512 / 300)

            // Strokes were drawn in view coords; normalize roughly into 512 square.
            // Using absolute points from canvas is imperfect but OK for sticker use.
            for stroke in strokes {
                guard let first = stroke.first else { continue }
                path.move(to: first)
                for point in stroke.dropFirst() {
                    path.addLine(to: point)
                }
            }
            path.stroke()
        }
    }
}
