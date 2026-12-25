import SwiftUI
import AVFoundation

struct CameraPreview: UIViewRepresentable {
    let session: AVCaptureSession

    final class PreviewView: UIView {
        override class var layerClass: AnyClass { AVCaptureVideoPreviewLayer.self }
        var previewLayer: AVCaptureVideoPreviewLayer { layer as! AVCaptureVideoPreviewLayer }

        override func layoutSubviews() {
            super.layoutSubviews()
            if let c = previewLayer.connection, c.isVideoStabilizationSupported {
                c.preferredVideoStabilizationMode = .off
            }
        }
    }

    func makeUIView(context: Context) -> PreviewView {
        let view = PreviewView()
        view.previewLayer.session = session
        view.previewLayer.videoGravity = .resizeAspect
        return view
    }

    func updateUIView(_ uiView: PreviewView, context: Context) {}
}

/// Skeleton overlay. The view must have the same aspect ratio as the camera frame.
struct RealityRenderer: View {
    @ObservedObject var store: TrackingStore
    @ObservedObject var settings: AppSettings

    var body: some View {
        let hands = store.frame.hands
        return Canvas { context, size in
            for hand in hands { draw(hand, in: context, size: size) }
        }
        .allowsHitTesting(false)
    }

    private func draw(_ hand: HandSkeleton, in context: GraphicsContext, size: CGSize) {
        func point(_ j: HandJoint) -> CGPoint {
            let p = hand.position(j)
            return CGPoint(x: p.x * size.width, y: p.y * size.height)
        }
        var context = context
        let held = hand.visibility == .held
        context.opacity = held ? 0.35 : 1
        let color: Color = hand.id == .left ? .cyan : .orange

        if settings.showPalm {
            var palm = Path()
            palm.addLines(HandJoint.palmOutline.map(point))
            palm.closeSubpath()
            context.fill(palm, with: .color(color.opacity(0.18)))
            context.stroke(palm, with: .color(color), lineWidth: 1)
        }
        if settings.showLines {
            var bones = Path()
            for chain in HandJoint.fingers { bones.addLines(chain.map(point)) }
            context.stroke(bones, with: .color(color),
                           style: StrokeStyle(lineWidth: 3, lineCap: .round, lineJoin: .round,
                                              dash: held ? [6, 6] : []))
        }
        if settings.showPoints {
            for joint in HandJoint.allCases {
                let p = point(joint)
                let r: CGFloat = joint.isTip || joint == .wrist ? 6 : 4
                let dot = Path(ellipseIn: CGRect(x: p.x - r, y: p.y - r, width: 2 * r, height: 2 * r))
                if hand.joints[joint]?.isEstimated == true {
                    context.stroke(dot, with: .color(.white), lineWidth: 1.5)
                } else {
                    context.fill(dot, with: .color(joint.isTip ? .white : color))
                }
            }
        }
        if settings.showLabels {
            let labels: [(HandJoint, String)] = [(.wrist, "Wrist"), (.thumbTip, "Thumb"), (.indexTip, "Index"),
                                                 (.middleTip, "Middle"), (.ringTip, "Ring"), (.littleTip, "Little")]
            for (joint, name) in labels {
                let p = point(joint)
                context.draw(Text("\(hand.id.title) \(name)").font(.caption2.bold()).foregroundColor(.white),
                             at: CGPoint(x: p.x, y: p.y - 14))
            }
        }
    }
}
