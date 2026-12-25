import SwiftUI
import SceneKit
import simd

/// Procedural 3D hand: a sphere per joint and a cylinder per bone.
final class HandModel {
    let root = SCNNode()
    private var jointNodes: [HandJoint: SCNNode] = [:]
    private var bones: [(HandJoint, HandJoint, SCNNode)] = []
    private var current: [HandJoint: SIMD3<Float>] = [:]

    init(color: UIColor) {
        let material = SCNMaterial()
        material.lightingModel = .physicallyBased
        material.diffuse.contents = color
        material.roughness.contents = 0.6
        material.metalness.contents = 0.0

        for chain in HandJoint.fingers {
            for i in 1..<chain.count {
                // Palm bones are thick; finger bones taper towards the tip.
                let radius: CGFloat = i == 1 ? 0.22 : 0.19 - CGFloat(i - 2) * 0.022
                addBone(chain[i - 1], chain[i], radius, material)
            }
        }
        addBone(.indexMCP, .middleMCP, 0.19, material)
        addBone(.middleMCP, .ringMCP, 0.19, material)
        addBone(.ringMCP, .littleMCP, 0.18, material)
        addBone(.thumbMP, .indexMCP, 0.13, material)

        for joint in HandJoint.allCases {
            var radius: CGFloat = 0.19
            if joint == .wrist { radius = 0.34 }
            if joint.isTip { radius = 0.14 }
            let sphere = SCNSphere(radius: radius)
            sphere.segmentCount = 16
            sphere.materials = [material]
            let node = SCNNode(geometry: sphere)
            jointNodes[joint] = node
            root.addChildNode(node)
        }
        root.isHidden = true
    }

    private func addBone(_ a: HandJoint, _ b: HandJoint, _ radius: CGFloat, _ material: SCNMaterial) {
        let cylinder = SCNCylinder(radius: radius, height: 1)
        cylinder.radialSegmentCount = 12
        cylinder.materials = [material]
        let node = SCNNode(geometry: cylinder)
        bones.append((a, b, node))
        root.addChildNode(node)
    }

    /// Moves towards the target; `alpha` = 1 snaps.
    func update(target: [HandJoint: SIMD3<Float>], alpha: Float) {
        let first = current.isEmpty
        for (joint, goal) in target {
            let old = current[joint] ?? goal
            current[joint] = first ? goal : old + (goal - old) * alpha
            jointNodes[joint]?.simdPosition = current[joint]!
        }
        for (a, b, node) in bones {
            guard let p = current[a], let q = current[b] else { continue }
            let d = q - p
            let length = simd_length(d)
            guard length > 0.0001 else { continue }
            node.simdPosition = (p + q) / 2
            node.simdScale = SIMD3<Float>(1, length, 1)
            node.simdOrientation = simd_quatf(from: SIMD3<Float>(0, 1, 0), to: d / length)
        }
        root.isHidden = false
    }
}

/// Draws the two virtual hands. `handsRoot` can be added to any SceneKit scene.
final class VirtualHandRenderer: NSObject, SCNSceneRendererDelegate {
    let handsRoot = SCNNode()
    private let store: TrackingStore
    private let models: [HandID: HandModel] = [
        .left: HandModel(color: UIColor(red: 0.45, green: 0.72, blue: 0.85, alpha: 1)),
        .right: HandModel(color: UIColor(red: 0.90, green: 0.66, blue: 0.50, alpha: 1))
    ]
    private var lastTime: TimeInterval?

    // World layout: at z = 0 the camera sees exactly `viewHeight` units.
    static let cameraDistance: Float = 18
    static let viewHeight: Float = 10
    static let palmLength: Float = 1.6

    init(store: TrackingStore) {
        self.store = store
        super.init()
        models.values.forEach { handsRoot.addChildNode($0.root) }
    }

    static func worldJoints(_ hand: HandSkeleton, aspect: Double) -> [HandJoint: SIMD3<Float>] {
        let pose = HandPose3D.estimate(from: hand, aspect: aspect)
        let scale = Float(pose.palmScale)
        // Depth is chosen so that perspective reproduces the apparent hand size.
        var z = cameraDistance * (1 - palmLength / (viewHeight * scale))
        z = min(max(z, -10), 8)
        let w = hand.position(.wrist)
        let k = (cameraDistance - z) / cameraDistance
        let wrist = SIMD3<Float>(Float((w.x - 0.5) * aspect) * viewHeight * k,
                                 Float(0.5 - w.y) * viewHeight * k, z)
        let unit = palmLength / scale
        return pose.joints.mapValues { wrist + SIMD3<Float>($0) * unit }
    }

    func renderer(_ renderer: SCNSceneRenderer, updateAtTime time: TimeInterval) {
        let dt = Float(min(time - (lastTime ?? time), 0.1))
        lastTime = time
        let alpha = 1 - exp(-dt / 0.045)
        let frame = store.latest()
        for hand in frame.hands {
            // A held hand receives the same pose every frame, so it stays frozen.
            models[hand.id]?.update(target: Self.worldJoints(hand, aspect: frame.aspect), alpha: alpha)
        }
    }

    /// Neutral scene: a floor, lights and the two hands.
    func makeScene() -> SCNScene {
        let scene = SCNScene()
        scene.background.contents = UIColor(white: 0.12, alpha: 1)

        let camera = SCNCamera()
        camera.projectionDirection = .vertical
        camera.fieldOfView = CGFloat(2 * atan(Self.viewHeight / 2 / Self.cameraDistance) * 180 / .pi)
        camera.zFar = 200
        let cameraNode = SCNNode()
        cameraNode.camera = camera
        cameraNode.simdPosition = SIMD3<Float>(0, 0, Self.cameraDistance)
        scene.rootNode.addChildNode(cameraNode)

        let floor = SCNPlane(width: 60, height: 60)
        floor.firstMaterial?.diffuse.contents = UIColor(white: 0.32, alpha: 1)
        floor.firstMaterial?.lightingModel = .lambert
        let floorNode = SCNNode(geometry: floor)
        floorNode.eulerAngles.x = -.pi / 2
        floorNode.position = SCNVector3(0, -6, -10)
        scene.rootNode.addChildNode(floorNode)

        let ambient = SCNNode()
        ambient.light = SCNLight()
        ambient.light?.type = .ambient
        ambient.light?.intensity = 500
        scene.rootNode.addChildNode(ambient)

        let sun = SCNNode()
        sun.light = SCNLight()
        sun.light?.type = .directional
        sun.light?.intensity = 900
        sun.eulerAngles = SCNVector3(-0.8, 0.4, 0)
        scene.rootNode.addChildNode(sun)

        scene.rootNode.addChildNode(handsRoot)
        return scene
    }
}

struct VirtualHandsView: UIViewRepresentable {
    let store: TrackingStore

    func makeCoordinator() -> VirtualHandRenderer { VirtualHandRenderer(store: store) }

    func makeUIView(context: Context) -> SCNView {
        let view = SCNView()
        view.scene = context.coordinator.makeScene()
        view.delegate = context.coordinator
        view.preferredFramesPerSecond = 60
        view.antialiasingMode = .multisampling2X
        view.rendersContinuously = true
        view.isPlaying = true
        return view
    }

    func updateUIView(_ uiView: SCNView, context: Context) {}
}
