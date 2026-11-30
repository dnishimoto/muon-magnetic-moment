import SwiftUI
import SwiftUI
import SceneKit
import UIKit
import Combine

// MARK: - Terrain

enum OffRoadTerrain: String, CaseIterable, Identifiable {
    case mudPit = "Mud Pit"
    case boulderClimb = "Boulder Climb"
    case moabSideClimb = "Moab Side Climb"

    var id: String { rawValue }

    var material: GroundMaterial {
        switch self {
        case .mudPit: return .mud
        case .boulderClimb, .moabSideClimb: return .rock
        }
    }
}

enum GroundMaterial {
    case mud
    case snow
    case rock
}

enum TireSurface {
    case mud
    case packedMud
    case snow
    case packedSnow
    case rock
    case disturbed
}

// MARK: - Tire Types

enum OffRoadTireType: String, CaseIterable, Identifiable {
    case allTerrain = "All Terrain"
    case mudTerrain = "Mud Terrain"
    case snowTerrain = "Snow Terrain"
    case rockCrawler = "Rock Crawler"

    var id: String { rawValue }

    func grip(on surface: TireSurface) -> Float {
        switch self {
        case .allTerrain:
            switch surface {
            case .mud: return 0.65
            case .packedMud: return 0.82
            case .snow: return 0.58
            case .packedSnow: return 0.78
            case .rock: return 0.92
            case .disturbed: return 0.72
            }

        case .mudTerrain:
            switch surface {
            case .mud: return 1.05
            case .packedMud: return 0.95
            case .snow: return 0.48
            case .packedSnow: return 0.62
            case .rock: return 0.78
            case .disturbed: return 0.88
            }

        case .snowTerrain:
            switch surface {
            case .mud: return 0.58
            case .packedMud: return 0.70
            case .snow: return 1.00
            case .packedSnow: return 1.08
            case .rock: return 0.82
            case .disturbed: return 0.86
            }

        case .rockCrawler:
            switch surface {
            case .mud: return 0.62
            case .packedMud: return 0.78
            case .snow: return 0.55
            case .packedSnow: return 0.72
            case .rock: return 1.12
            case .disturbed: return 0.82
            }
        }
    }
}

// MARK: - Cellular Automaton Cell

struct TerrainCell {
    var material: GroundMaterial
    var moisture: Float = 0.7
    var compaction: Float = 0
    var deformation: Float = 0
    var looseMaterial: Float = 1
}

struct TireContact {
    var wheelIndex: Int
    var loadNewtons: Float
    var footprintArea: Float
    var tireType: OffRoadTireType
    var slip: Float
}

// MARK: - Vehicle Structure

struct VehicleStructure {
    var mass: Float = 1250
    var centerOfGravityHeight: Float = 0.75
    var wheelbase: Float = 2.5
    var trackWidth: Float = 2.3
    var frontWeightFraction: Float = 0.52
    var chassisFlex: Float = 0.15
    var suspensionCompliance: Float = 0.35
}

// MARK: - Cellular Automaton

final class TireTractionCA {

    private(set) var cells: [[TerrainCell]]

    let width: Int
    let height: Int

    init(
        width: Int = 100,
        height: Int = 100,
        defaultMaterial: GroundMaterial = .mud
    ) {
        self.width = width
        self.height = height

        let initial = TerrainCell(material: defaultMaterial)

        cells = Array(
            repeating: Array(
                repeating: initial,
                count: width
            ),
            count: height
        )
    }

    func reset(material: GroundMaterial) {
        let initial = TerrainCell(material: material)

        cells = Array(
            repeating: Array(
                repeating: initial,
                count: width
            ),
            count: height
        )
    }

    func update(
        contact: TireContact,
        cellX: Int,
        cellZ: Int
    ) -> Float {

        guard cellX >= 0, cellX < width,
              cellZ >= 0, cellZ < height else {
            return 0.35
        }

        var cell = cells[cellZ][cellX]

        let pressure = contact.loadNewtons /
            max(contact.footprintArea, 0.01)

        let capacity = bearingStrength(for: cell)

        let overload = max(
            0,
            pressure / max(capacity, 1) - 1
        )

        // Soft ground deforms under excessive tire pressure.
        let deformationRate = overload *
            (1 - cell.compaction) *
            0.04

        cell.deformation = min(
            1,
            cell.deformation + deformationRate
        )

        // Mud and snow become compacted under the tire.
        if cell.material != .rock {
            let compactionRate = min(
                0.08,
                pressure / max(capacity, 1) * 0.015
            )

            cell.compaction = min(
                1,
                cell.compaction + compactionRate
            )
        }

        // Tire spin disturbs loose terrain.
        let disturbance = abs(contact.slip) * 0.025

        cell.looseMaterial = max(
            0,
            cell.looseMaterial - disturbance
        )

        cells[cellZ][cellX] = cell

        return calculateFriction(
            cell: cell,
            tire: contact.tireType,
            pressure: pressure,
            slip: contact.slip
        )
    }

    private func bearingStrength(
        for cell: TerrainCell
    ) -> Float {

        switch cell.material {
        case .mud:
            return 18000 *
                (1 - cell.moisture * 0.65) *
                (1 + cell.compaction * 1.5)

        case .snow:
            return 26000 *
                (1 + cell.compaction * 2.2)

        case .rock:
            return 500000
        }
    }

    private func calculateFriction(
        cell: TerrainCell,
        tire: OffRoadTireType,
        pressure: Float,
        slip: Float
    ) -> Float {

        let base: Float

        let surface: TireSurface

        switch cell.material {
        case .mud:
            base = 0.42 + cell.compaction * 0.18
            surface = cell.compaction > 0.5 ? .packedMud : .mud

        case .snow:
            base = 0.32 + cell.compaction * 0.35
            surface = cell.compaction > 0.5 ? .packedSnow : .snow

        case .rock:
            base = 0.95
            surface = .rock
        }

        let tireGrip = tire.grip(on: surface)

        let capacity = bearingStrength(for: cell)

        let sinkagePenalty = min(
            0.75,
            max(0, pressure / max(capacity, 1) - 1) * 0.12
        )

        let slipPenalty = min(
            0.65,
            abs(slip) * 0.3
        )

        let compactionBonus = cell.compaction * 0.12

        return max(
            0.08,
            base * tireGrip +
            compactionBonus -
            sinkagePenalty -
            slipPenalty
        )
    }
}

// MARK: - Driving Controls

final class OffRoadControls: ObservableObject {
    @Published var throttle: CGFloat = 0
    @Published var steering: CGFloat = 0
    @Published var braking: CGFloat = 0
}

// MARK: - Scene Controller

final class OffRoadSceneController: NSObject,
                                    ObservableObject,
                                    SCNSceneRendererDelegate {

    private let vehicleAccessQueue = DispatchQueue(label: "OffRoadSceneController.vehicleAccessQueue")

    let controls = OffRoadControls()

    let structure = VehicleStructure()

    private(set) var scene = SCNScene()

    private var vehicle: SCNPhysicsVehicle?
    private var chassisNode: SCNNode?
    private var cameraNode: SCNNode?

    private var terrain: OffRoadTerrain = .mudPit

    private var tractionCA = TireTractionCA()

    private var tireType: OffRoadTireType = .mudTerrain

    private var previousWheelPositions: [SCNVector3] =
        Array(repeating: SCNVector3Zero, count: 4)

    private var wheelFriction: [Float] =
        Array(repeating: 0.6, count: 4)

    private var currentTime: TimeInterval = 0

    override init() {
        super.init()
        buildScene(.mudPit)
    }

    func selectTerrain(_ selected: OffRoadTerrain) {
        terrain = selected
        buildScene(selected)
    }

    func selectTire(_ selected: OffRoadTireType) {
        tireType = selected
    }

    // MARK: Scene Construction

    private func buildScene(_ selected: OffRoadTerrain) {

        scene = SCNScene()

        scene.physicsWorld.gravity = SCNVector3(0, -9.81, 0)
        scene.physicsWorld.timeStep = 1.0 / 120.0

        tractionCA.reset(material: selected.material)

        addLighting()
        addGround()
        addTerrain(selected)

        buildVehicle(
            at: SCNVector3(0, 2, 8)
        )

        addCamera()

        controls.throttle = 0
        controls.steering = 0
        controls.braking = 0

        previousWheelPositions = Array(
            repeating: SCNVector3Zero,
            count: 4
        )
    }

    private func addLighting() {

        let ambient = SCNNode()
        ambient.light = SCNLight()
        ambient.light?.type = .ambient
        ambient.light?.intensity = 450

        scene.rootNode.addChildNode(ambient)

        let sun = SCNNode()
        sun.light = SCNLight()
        sun.light?.type = .directional
        sun.light?.intensity = 1100
        sun.eulerAngles = SCNVector3(-0.8, -0.5, 0)

        scene.rootNode.addChildNode(sun)

        scene.background.contents = UIColor(
            red: 0.55,
            green: 0.72,
            blue: 0.88,
            alpha: 1
        )
    }

    private func addGround() {

        let ground = SCNBox(
            width: 100,
            height: 1,
            length: 100,
            chamferRadius: 0
        )

        let material = SCNMaterial()

        material.diffuse.contents = UIColor(
            red: 0.34,
            green: 0.30,
            blue: 0.22,
            alpha: 1
        )

        ground.materials = [material]

        let node = SCNNode(geometry: ground)

        node.position = SCNVector3(0, -0.5, 0)

        node.physicsBody = SCNPhysicsBody(
            type: .static,
            shape: SCNPhysicsShape(geometry: ground)
        )

        scene.rootNode.addChildNode(node)
    }

    // MARK: Terrain

    private func addTerrain(_ selected: OffRoadTerrain) {

        switch selected {
        case .mudPit:
            buildMudPit()

        case .boulderClimb:
            buildBoulderClimb()

        case .moabSideClimb:
            buildMoabSideClimb()
        }
    }

    private func buildMudPit() {

        let water = SCNBox(
            width: 15,
            height: 0.12,
            length: 24,
            chamferRadius: 0
        )

        let material = SCNMaterial()
        material.diffuse.contents = UIColor(
            red: 0.20,
            green: 0.25,
            blue: 0.16,
            alpha: 1
        )

        water.materials = [material]

        let waterNode = SCNNode(geometry: water)

        waterNode.position = SCNVector3(0, 0.05, -10)

        scene.rootNode.addChildNode(waterNode)

        for i in 0..<8 {

            let rut = SCNBox(
                width: 2.2,
                height: 0.45,
                length: 3.5,
                chamferRadius: 0.15
            )

            rut.materials.first?.diffuse.contents =
                UIColor.brown

            let node = SCNNode(geometry: rut)

            node.position = SCNVector3(
                Float(i % 2 == 0 ? -3 : 3),
                0.15,
                Float(-3 - i * 3)
            )

            node.physicsBody = SCNPhysicsBody(
                type: .static,
                shape: SCNPhysicsShape(geometry: rut)
            )

            scene.rootNode.addChildNode(node)
        }

        addRock(at: SCNVector3(-8, 0.8, -12), scale: 1.8)
        addRock(at: SCNVector3(8, 0.7, -18), scale: 1.5)
    }

    private func buildBoulderClimb() {

        let positions: [SCNVector3] = [
            SCNVector3(-4, 1, -5),
            SCNVector3(2, 1.2, -8),
            SCNVector3(5, 1.6, -12),
            SCNVector3(-2, 1.8, -15),
            SCNVector3(-6, 2, -19),
            SCNVector3(1, 2.4, -22),
            SCNVector3(6, 2.6, -26),
            SCNVector3(-3, 3, -30)
        ]

        for (index, position) in positions.enumerated() {
            let scale = Float(1.4 + Double(index % 3) * 0.45)
            addRock(at: position, scale: scale)
        }

        addPlatform(
            at: SCNVector3(0, 1, -16),
            size: SCNVector3(12, 1, 5)
        )

        addPlatform(
            at: SCNVector3(0, 2.2, -27),
            size: SCNVector3(14, 1.2, 6)
        )
    }

    private func buildMoabSideClimb() {

        let slab = SCNBox(
            width: 22,
            height: 1.5,
            length: 34,
            chamferRadius: 0.2
        )

        slab.materials.first?.diffuse.contents = UIColor(
            red: 0.62,
            green: 0.34,
            blue: 0.19,
            alpha: 1
        )

        let slabNode = SCNNode(geometry: slab)

        slabNode.position = SCNVector3(0, 2, -16)
        slabNode.eulerAngles.z = -0.30

        slabNode.physicsBody = SCNPhysicsBody(
            type: .static,
            shape: SCNPhysicsShape(geometry: slab)
        )

        scene.rootNode.addChildNode(slabNode)

        for i in 0..<7 {
            let x = Float(-7 + i * 2)
            let y = Float(1.5 + Double(i % 3))
            let z = Float(-7 - i * 4)

            let rockPosition = SCNVector3(x, y, z)

            addRock(
                at: rockPosition,
                scale: 1.5
            )
        }

        addRock(at: SCNVector3(-9, 2, -18), scale: 2)
        addRock(at: SCNVector3(9, 2.5, -25), scale: 2.2)
    }

    private func addRock(
        at position: SCNVector3,
        scale: Float
    ) {

        let geometry = SCNSphere(radius: CGFloat(scale))
        geometry.segmentCount = 8

        geometry.materials.first?.diffuse.contents =
            UIColor(
                red: 0.48,
                green: 0.43,
                blue: 0.36,
                alpha: 1
            )

        let node = SCNNode(geometry: geometry)

        node.position = position
        node.scale = SCNVector3(1, 0.72, 1.2)

        node.physicsBody = SCNPhysicsBody(
            type: .static,
            shape: SCNPhysicsShape(geometry: geometry)
        )

        scene.rootNode.addChildNode(node)
    }

    private func addPlatform(
        at position: SCNVector3,
        size: SCNVector3
    ) {

        let geometry = SCNBox(
            width: CGFloat(size.x),
            height: CGFloat(size.y),
            length: CGFloat(size.z),
            chamferRadius: 0.1
        )

        geometry.materials.first?.diffuse.contents =
            UIColor(
                red: 0.52,
                green: 0.46,
                blue: 0.38,
                alpha: 1
            )

        let node = SCNNode(geometry: geometry)

        node.position = position

        node.physicsBody = SCNPhysicsBody(
            type: .static,
            shape: SCNPhysicsShape(geometry: geometry)
        )

        scene.rootNode.addChildNode(node)
    }

    // MARK: Vehicle

    private func buildVehicle(at position: SCNVector3) {

        let chassisGeometry = SCNBox(
            width: 2.1,
            height: 0.8,
            length: 3.8,
            chamferRadius: 0.18
        )

        let chassis = SCNNode(geometry: chassisGeometry)

        chassis.position = position

        let bodyMaterial = SCNMaterial()
        bodyMaterial.diffuse.contents = UIColor(
            red: 0.12,
            green: 0.32,
            blue: 0.18,
            alpha: 1
        )
        bodyMaterial.metalness.contents = 0.25

        chassis.geometry?.materials = [bodyMaterial]

        // Cabin

        let cabin = SCNNode(
            geometry: SCNBox(
                width: 1.65,
                height: 0.85,
                length: 1.65,
                chamferRadius: 0.12
            )
        )

        cabin.position = SCNVector3(0, 0.75, -0.15)

        cabin.geometry?.firstMaterial?.diffuse.contents =
            UIColor(
                red: 0.08,
                green: 0.22,
                blue: 0.12,
                alpha: 1.0
            )

        chassis.addChildNode(cabin)

        // Hood

        let hood = SCNNode(
            geometry: SCNBox(
                width: 1.9,
                height: 0.35,
                length: 1.25,
                chamferRadius: 0.08
            )
        )

        hood.position = SCNVector3(0, 0.35, -1.45)
        hood.geometry?.firstMaterial?.diffuse.contents =
            UIColor(
                red: 0.12,
                green: 0.32,
                blue: 0.18,
                alpha: 1
            )

        chassis.addChildNode(hood)

        // Bumpers

        let bumper = SCNNode(
            geometry: SCNBox(
                width: 2.4,
                height: 0.25,
                length: 0.3,
                chamferRadius: 0.05
            )
        )

        bumper.position = SCNVector3(0, -0.05, -2)

        bumper.geometry?.firstMaterial?.diffuse.contents =
            UIColor.darkGray

        chassis.addChildNode(bumper)

        // Four wheels

        let positions: [SCNVector3] = [
            SCNVector3(-1.15, -0.35, -1.25),
            SCNVector3(1.15, -0.35, -1.25),
            SCNVector3(-1.15, -0.35, 1.25),
            SCNVector3(1.15, -0.35, 1.25)
        ]

        var wheels: [SCNPhysicsVehicleWheel] = []

        for position in positions {

            let tire = SCNCylinder(
                radius: 0.72,
                height: 0.42
            )

            tire.radialSegmentCount = 24

            let tireMaterial = SCNMaterial()
            tireMaterial.diffuse.contents = UIColor(
                red: 0.06,
                green: 0.06,
                blue: 0.055,
                alpha: 1
            )
            tireMaterial.roughness.contents = 1

            tire.materials = [tireMaterial]

            let wheelNode = SCNNode(geometry: tire)

            wheelNode.position = position
            wheelNode.eulerAngles.z = .pi / 2

            chassis.addChildNode(wheelNode)

            let wheel = SCNPhysicsVehicleWheel(node: wheelNode)

            wheel.connectionPosition = position
            wheel.radius = 0.72
            wheel.suspensionStiffness = 35
            wheel.suspensionCompression = 8
            wheel.suspensionDamping = 5
            wheel.maximumSuspensionTravel = 0.35
            wheel.maximumSuspensionForce = 12000
            wheel.frictionSlip = 3.5

            wheels.append(wheel)
        }

        let shape = SCNPhysicsShape(
            geometry: chassisGeometry,
            options: [
                .type: SCNPhysicsShape.ShapeType.convexHull
            ]
        )

        let body = SCNPhysicsBody(
            type: .dynamic,
            shape: shape
        )

        body.mass = CGFloat(structure.mass)
        body.friction = 1
        body.restitution = 0.05
        body.angularDamping = 0.65
        body.linearRestingThreshold = 0.15

        chassis.physicsBody = body

        let vehicle = SCNPhysicsVehicle(
            chassisBody: body,
            wheels: wheels
            
        )

        scene.physicsWorld.addBehavior(vehicle)

        self.vehicle = vehicle
        self.chassisNode = chassis

        scene.rootNode.addChildNode(chassis)
    }

    // MARK: Chase Camera

    private func addCamera() {

        let camera = SCNNode()

        camera.camera = SCNCamera()
        camera.camera?.fieldOfView = 68
        camera.camera?.zFar = 500

        camera.position = SCNVector3(0, 6, 11)

        scene.rootNode.addChildNode(camera)

        cameraNode = camera
    }

    private func updateChaseCamera() {

        guard let chassis = chassisNode,
              let camera = cameraNode else {
            return
        }

        let desired = chassis.convertPosition(
            SCNVector3(0, 5.5, 10.5),
            to: scene.rootNode
        )

        let target = chassis.convertPosition(
            SCNVector3(0, 1, -3.5),
            to: scene.rootNode
        )

        let current = camera.position
        let smoothing: Float = 0.12

        camera.position = SCNVector3(
            current.x + (desired.x - current.x) * smoothing,
            current.y + (desired.y - current.y) * smoothing,
            current.z + (desired.z - current.z) * smoothing
        )

        camera.look(
            at: target,
            up: SCNVector3(0, 1, 0),
            localFront: SCNVector3(0, 0, -1)
        )
    }

    // MARK: Weight Distribution

    private func calculateWheelLoads(
        acceleration: Float,
        braking: Float,
        rollAngle: Float,
        pitchAngle: Float
    ) -> [Float] {

        let weight = structure.mass * 9.81

        let front = weight * structure.frontWeightFraction
        let rear = weight - front

        let longitudinal = structure.mass *
            structure.centerOfGravityHeight *
            (acceleration - braking) /
            max(structure.wheelbase, 0.1)

        let lateral = structure.mass *
            9.81 *
            structure.centerOfGravityHeight *
            sin(rollAngle) /
            max(structure.trackWidth, 0.1)

        return [
            max(100, front * 0.5 - longitudinal * 0.5 - lateral * 0.5),
            max(100, front * 0.5 - longitudinal * 0.5 + lateral * 0.5),
            max(100, rear * 0.5 + longitudinal * 0.5 - lateral * 0.5),
            max(100, rear * 0.5 + longitudinal * 0.5 + lateral * 0.5)
        ]
    }

    // MARK: Tire Terrain Interaction

 
    private func updateTireTraction() {

        guard
            let chassis = chassisNode,
            let body = chassis.physicsBody,
            let vehicle = vehicle
        else {
            return
        }

        let pitch = chassis.eulerAngles.x
        let roll = chassis.eulerAngles.z

        let acceleration = Float(controls.throttle) * 2.5
        let braking = Float(controls.braking) * 3.0

        let loads: [Float] = calculateWheelLoads(
            acceleration: acceleration,
            braking: braking,
            rollAngle: roll,
            pitchAngle: pitch
        )

        let wheelCount = min(
            4,
            min(
                vehicle.wheels.count,
                min(
                    previousWheelPositions.count,
                    min(loads.count, wheelFriction.count)
                )
            )
        )

        guard wheelCount > 0 else {
            return
        }

        let wheelOffsets: [SCNVector3] = [
            SCNVector3(-1.15, -0.35, -1.25),
            SCNVector3( 1.15, -0.35, -1.25),
            SCNVector3(-1.15, -0.35,  1.25),
            SCNVector3( 1.15, -0.35,  1.25)
        ]

        let speed = Float(body.velocity.length())
        let wheelSpeed = abs(Float(controls.throttle)) * 4.0

        let slip = max(
            0,
            min(1, (wheelSpeed - speed) / max(wheelSpeed, 1))
        )

        for index in 0..<wheelCount {

            let wheelPosition = chassis.convertPosition(
                wheelOffsets[index],
                to: scene.rootNode
            )

            let oldPosition = previousWheelPositions[index]

            let deltaX = wheelPosition.x - oldPosition.x
            let deltaZ = wheelPosition.z - oldPosition.z

            let movement: Float

            if oldPosition.x == 0 &&
               oldPosition.y == 0 &&
               oldPosition.z == 0 {
                movement = 0
            } else {
                movement = sqrt(
                    deltaX * deltaX +
                    deltaZ * deltaZ
                )
            }

            previousWheelPositions[index] = wheelPosition

            // Keep terrain coordinates inside the 100 x 100 grid.
            let cellX = max(
                0,
                min(99, Int((wheelPosition.x + 50).rounded()))
            )

            let cellZ = max(
                0,
                min(99, Int((wheelPosition.z + 50).rounded()))
            )

            let contact = TireContact(
                wheelIndex: index,
                loadNewtons: loads[index],
                footprintArea: 0.035,
                tireType: tireType,
                slip: slip
            )

            let friction = tractionCA.update(
                contact: contact,
                cellX: cellX,
                cellZ: cellZ
            )

           
            if index >= 0 &&
               index < vehicle.wheels.count &&
               index < wheelFriction.count &&
               friction.isFinite {

                wheelFriction[index] = friction

                let safeFriction = max(
                    0.5,
                    min(5.0, friction * 4.0)
                )
                /*
                vehicleAccessQueue.sync {
                    vehicle.wheels[index].frictionSlip = CGFloat(safeFriction)
                }*/
 
            }

            _ = movement
        }
    }


    // MARK: Four-Wheel Drive

    func renderer(
        _ renderer: SCNSceneRenderer,
        updateAtTime time: TimeInterval
    ) {

        guard let vehicle = vehicle else { return }

        currentTime = time

        let throttle = Float(controls.throttle)
        let steering = Float(controls.steering)
        let braking = Float(controls.braking)

        // 4x4: apply engine torque to all four tires.
        let engineForce = CGFloat(throttle * 1800)

        for index in 0..<4 {
            vehicle.applyEngineForce(
                engineForce,
                forWheelAt: index
            )
        }

        // Front axle steering.
        vehicle.setSteeringAngle(
            CGFloat(steering * 0.45),
            forWheelAt: 0
        )

        vehicle.setSteeringAngle(
            CGFloat(steering * 0.45),
            forWheelAt: 1
        )

        // Four-wheel braking.
        for index in 0..<4 {
            vehicle.applyBrakingForce(
                CGFloat(braking * 250),
                forWheelAt: index
            )
        }

        updateTireTraction()
        updateChaseCamera()
    }

    func frictionValues() -> [Float] {
        wheelFriction
    }
}

// MARK: - SceneKit View

struct OffRoadSceneView: UIViewRepresentable {

    @ObservedObject var controller: OffRoadSceneController

    func makeUIView(context: Context) -> SCNView {

        let view = SCNView()

        view.scene = controller.scene
        view.delegate = controller

        view.allowsCameraControl = false
        view.autoenablesDefaultLighting = false
        view.backgroundColor = .black
        view.isPlaying = true

        return view
    }

    func updateUIView(
        _ view: SCNView,
        context: Context
    ) {

        if view.scene !== controller.scene {
            view.scene = controller.scene
        }
    }
}

// MARK: - Driving Buttons

struct OffRoadHoldButton: View {

    let title: String
    let systemImage: String
    let action: (Bool) -> Void

    var body: some View {

        VStack(spacing: 5) {

            Image(systemName: systemImage)
                .font(.title2)

            Text(title)
                .font(.caption.bold())
        }
        .foregroundStyle(.white)
        .frame(width: 76, height: 70)
        .background(.black.opacity(0.75))
        .clipShape(RoundedRectangle(cornerRadius: 14))
        .gesture(
            DragGesture(minimumDistance: 0)
                .onChanged { _ in action(true) }
                .onEnded { _ in action(false) }
        )
    }
}

// MARK: - Main Content View

struct ContentView: View {

    @StateObject private var controller =
        OffRoadSceneController()

    @State private var selectedTerrain: OffRoadTerrain = .mudPit

    @State private var selectedTire: OffRoadTireType =
        .mudTerrain

    var body: some View {

        ZStack {

            OffRoadSceneView(controller: controller)
                .ignoresSafeArea()

            VStack {

                // Header

                HStack {

                    VStack(alignment: .leading, spacing: 3) {

                        Text("4×4 OFF-ROAD")
                            .font(.headline.bold())

                        Text("CELLULAR TERRAIN SIMULATION")
                            .font(.caption2)
                            .foregroundStyle(.gray)
                    }

                    Spacer()

                    Button("RESET") {
                        controller.selectTerrain(selectedTerrain)
                    }
                    .font(.caption.bold())
                    .padding(10)
                    .background(.black.opacity(0.7))
                    .clipShape(Capsule())
                }
                .foregroundStyle(.white)
                .padding()

                // Terrain Selection

                Picker(
                    "Terrain",
                    selection: $selectedTerrain
                ) {

                    ForEach(OffRoadTerrain.allCases) { terrain in
                        Text(terrain.rawValue)
                            .tag(terrain)
                    }
                }
                .pickerStyle(.segmented)
                .padding(.horizontal)
                .onChange(of: selectedTerrain) { _, newValue in
                    controller.selectTerrain(newValue)
                }

                // Tire Selection

                HStack {

                    Text("TIRE TYPE")
                        .font(.caption.bold())
                        .foregroundStyle(.white)

                    Spacer()

                    Picker(
                        "Tire",
                        selection: $selectedTire
                    ) {

                        ForEach(OffRoadTireType.allCases) { tire in
                            Text(tire.rawValue)
                                .tag(tire)
                        }
                    }
                    .pickerStyle(.menu)
                    .tint(.white)
                    .onChange(of: selectedTire) { _, newValue in
                        controller.selectTire(newValue)
                    }
                }
                .padding(.horizontal)
                .padding(.vertical, 8)
                .background(.black.opacity(0.55))
                .clipShape(RoundedRectangle(cornerRadius: 12))
                .padding(.horizontal)

                Spacer()

                // Driving Controls

                HStack(alignment: .bottom) {

                    HStack(spacing: 10) {

                        OffRoadHoldButton(
                            title: "LEFT",
                            systemImage: "arrow.left"
                        ) { pressed in
                            controller.controls.steering =
                                pressed ? -1 : 0
                        }

                        OffRoadHoldButton(
                            title: "RIGHT",
                            systemImage: "arrow.right"
                        ) { pressed in
                            controller.controls.steering =
                                pressed ? 1 : 0
                        }
                    }

                    Spacer()

                    VStack(spacing: 10) {

                        OffRoadHoldButton(
                            title: "THROTTLE",
                            systemImage: "arrow.up"
                        ) { pressed in
                            controller.controls.throttle =
                                pressed ? 1 : 0
                        }

                        OffRoadHoldButton(
                            title: "BRAKE",
                            systemImage: "hand.raised.fill"
                        ) { pressed in
                            controller.controls.braking =
                                pressed ? 1 : 0
                        }
                    }
                }
                .padding()
            }
        }
        .preferredColorScheme(.dark)
    }
}



// MARK: - Vector Helper

private extension SCNVector3 {

    static var Zero: SCNVector3 {
        SCNVector3(0, 0, 0)
    }

    func length() -> CGFloat {
        CGFloat(
            sqrt(x * x + y * y + z * z)
        )
    }
}

