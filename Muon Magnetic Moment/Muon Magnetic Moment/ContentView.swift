import SwiftUI
import SceneKit

/*
 ============================================================================
 QRTL MUON MODEL
 BORLAGRINO FLOW & BORLAGRINO–MASS INTERACTION PROTOTYPE (REV 4)
 ============================================================================

 THEORETICAL FOUNDATION & PROTOTYPE EQUATIONS:

 Borlagrino flow Φ_B is modeled as the primary underlying lattice flow
 (normalized by a native reference scale Φ_ref rather than assumed to be
 Amperes). Interaction between Φ_B and mass-bearing lattice sites transfers
 energy and momentum and produces observable effects: induced current J_ind,
 magnetic moment μ_QRTL, and effective rest energy E_QRTL.

 ---------------------------------------------------------------------------
 1. BORLAGRINO FLOW DYNAMICS & NORMALIZATION
 ---------------------------------------------------------------------------

    Native flow variable Φ_B [flow units], normalized by Φ_ref:
    Φ̃_B = Φ_B / Φ_ref

    Site flow evolution:
    dΦ_j/dt = -γ_B Φ_j + α_{B,tw} A_j² sin(φ_{j+1} - φ_j)
              + κ_B (Φ_{j+1} - 2Φ_j + Φ_{j-1})

    Induced velocity v_ind [m/s] from Borlagrino–mass coupling:
    dv_ind/dt = -γ_v v_ind + v_scale * α_{B,m} Φ̃_circ - α_quark v_ind

 ---------------------------------------------------------------------------
 2. CENTRAL EQUATION: BORLAGRINO–MASS INTERACTION
 ---------------------------------------------------------------------------

    E_{B-m} = -g_{B-m} Φ̃_circ (1/N) Σ m_site A_j cos(φ_j)
    p_{B-m} = m_carrier * v_ind

 ---------------------------------------------------------------------------
 3. DETECTION MECHANISM, ENERGY BUDGET & OBSERVABLES
 ---------------------------------------------------------------------------

    J_ind  = σ_{B-q} ρ_q v_ind θ̂
    I_ind  = (n_w * q * v_ind) / (2π R)
    μ_QRTL ≈ ½ n_w q v_ind R

    E_QRTL = E_current + E_quark + E_twister + E_interaction + E_field
    m_eff  = E_QRTL / c²
    g_QRTL = (2 m_eff |μ_QRTL|) / (|q| |S|)
    a_μ    = (g_QRTL - 2) / 2
    E_B    = -μ_QRTL · B
    ω_L    = (g_QRTL |q| |B|) / (2 m_eff)

    Target muon rest energy: 105.6583755 MeV (comparison target only).
    Spin-1/2 emergence, charge quantization, and first-principles Φ_ref /
    coupling constants remain open QRTL derivations.
 ============================================================================
*/

// MARK: - Physical constants

nonisolated private enum QRTLConstants {

    // Prototype value chosen by hand, not derived. It dominates the mass.
    static let fixedQuarkBaseJoules = 1.5e-12

    static let hbar = 1.054571817e-34
    static let elementaryCharge = 1.602176634e-19
    static let speedOfLight = 299792458.0
    static let vacuumPermeability = 4.0 * Double.pi * 1.0e-7

    static let joulesPerMeV = 1.602176634e-13
    static let kgPerMeVC2 = joulesPerMeV / pow(speedOfLight, 2.0)

    static let referenceMuonMassMeV = 105.6583755
    static let referenceMuonMoment = 4.4904483e-26
    static let referenceMuonG = 2.00233184
    static let referenceMuonAnomaly = (referenceMuonG - 2.0) / 2.0
}

// MARK: - Particle

nonisolated enum QRTLParticle: String, CaseIterable, Identifiable, Sendable {

    case positive = "Positive muon"
    case negative = "Negative muon"

    var id: String { rawValue }

    var symbol: String {
        self == .positive ? "μ⁺" : "μ⁻"
    }

    var chargeSign: Double {
        self == .positive ? 1.0 : -1.0
    }

    var color: UIColor {
        self == .positive ? .systemOrange : .systemCyan
    }
}

// MARK: - Model parameters

nonisolated struct QRTLParameters: Hashable, Sendable {

    var siteCount: Int = 8
    var majorRadius: Double = 1.0e-14
    var minorRadius: Double = 2.0e-15
    var windingNumber: Int = 1

    var driveAmplitude: Double = 0.85
    var naturalFrequency: Double = 2.40
    var damping: Double = 0.18
    var nonlinearity: Double = 0.35

    var borlagrinoDrive: Double = 0.80
    var borlagrinoMassCoupling: Double = 0.80
    var chargeDetectionCoupling: Double = 0.55

    var magneticField: Double = 1.0
    var spinorRotationDegrees: Double = 0.0
}

// MARK: - Energy accounting

nonisolated struct QRTLEnergyBudget: Sendable {

    let currentEnergyJoules: Double
    let quarkEnergyJoules: Double
    let twisterEnergyJoules: Double
    let interactionEnergyJoules: Double
    let fieldEnergyJoules: Double

    var totalEnergyJoules: Double {
        currentEnergyJoules
            + quarkEnergyJoules
            + twisterEnergyJoules
            + interactionEnergyJoules
            + fieldEnergyJoules
    }

    var totalEnergyMeV: Double {
        totalEnergyJoules / QRTLConstants.joulesPerMeV
    }
}

// MARK: - Stability & sweep reports

nonisolated struct QRTLStabilityReport: Sendable {

    let isStable: Bool
    let postPerturbationMaxAmplitude: Double
    let postPerturbationDriftPercent: Double
    let recovered: Bool
}

nonisolated struct QRTLSweepSummary: Sendable {

    let evaluatedGridPoints: Int
    let settledGridPoints: Int
    let stableGridPoints: Int
    let maxStableMassMeV: Double?
    let driveAtMaxStableMass: Double?
    let couplingAtMaxStableMass: Double?
    let momentAtMaxStableMass: Double?
    let reachesMuonMassScale: Bool
}

nonisolated struct QRTLKinematicSpinorState: Sendable {

    let alphaReal: Double
    let alphaImag: Double
    let betaReal: Double
    let betaImag: Double
    let spinProjectionZ: Double
    let norm: Double

    static func rotatedState(degrees: Double) -> QRTLKinematicSpinorState {
        let theta = degrees * Double.pi / 180.0
        let halfTheta = 0.5 * theta

        let aRe = cos(halfTheta)
        let aIm = -sin(halfTheta)
        let bRe = 0.0
        let bIm = 0.0

        let normSq = aRe * aRe + aIm * aIm + bRe * bRe + bIm * bIm
        let sz = 0.5 * QRTLConstants.hbar * ((aRe * aRe + aIm * aIm) - (bRe * bRe + bIm * bIm))

        return QRTLKinematicSpinorState(
            alphaReal: aRe,
            alphaImag: aIm,
            betaReal: bRe,
            betaImag: bIm,
            spinProjectionZ: sz,
            norm: sqrt(normSq)
        )
    }
}

// MARK: - Results

nonisolated struct QRTLResult: Sendable {

    let meanAmplitude: Double
    let phaseCoherence: Double
    let stability: QRTLStabilityReport

    let borlagrinoFlowRaw: Double
    let normalizedBorlagrinoFlow: Double
    let borlagrinoMassEnergyJoules: Double
    let transferredMomentum: Double

    let latticeVolume: Double
    let inducedVelocity: Double
    let inducedCurrent: Double
    let charge: Double
    let chargeDensity: Double
    let inducedCurrentDensity: Double

    let magneticMoment: Double
    let energyBudget: QRTLEnergyBudget

    let effectiveMassKg: Double?
    let effectiveMassMeV: Double?

    let gFactor: Double?
    let anomaly: Double?

    let magneticEnergy: Double
    let precessionFrequency: Double?

    let spinor: QRTLKinematicSpinorState

    let massDifferencePercent: Double?
    let momentDifferencePercent: Double
    let gDifferencePercent: Double?

    let velocityIsSubLuminal: Bool

    // Settling information. Observables are averages over the last window.
    let isSettled: Bool
    let simulatedTime: Double
    let measuredPhaseWinding: Int
}

/// Time averages over one window of the simulation.
nonisolated private struct QRTLWindowAverage: Sendable {
    var velocity = 0.0
    var maxSpeed = 0.0
    var flow = 0.0
    var amplitude = 0.0
    var coherence = 0.0
    var borlagrinoMass = 0.0
    var current = 0.0
    var quark = 0.0
    var twister = 0.0
    var interaction = 0.0
    var field = 0.0

    var totalEnergy: Double {
        current + quark + twister + interaction + field
    }
}

// MARK: - Coupled QRTL Numerical Solver

nonisolated struct QRTLModel {

    nonisolated private struct LatticeState {
        var phi: [Double]
        var amp: [Double]
        var velAmp: [Double]
        var phiB: [Double]
        var vInduced: Double
    }

    nonisolated private struct DimensionalScales {
        let phiRef: Double
        let mCarrier: Double
        let mTwister: Double
        let kTwister: Double
        let latLength: Double
        let eQuarkBase: Double
        let ePhase: Double
        let gBorlagrinoMass: Double
        let vDriveScale: Double
    }

    static func calculate(
        parameters p: QRTLParameters,
        particle: QRTLParticle
    ) throws -> QRTLResult {

        let n = max(4, p.siteCount)
        let radius = max(p.majorRadius, 1.0e-30)
        let minorRadius = max(p.minorRadius, 1.0e-30)
        let winding = Double(max(1, p.windingNumber))
        let omega0 = max(0.1, p.naturalFrequency)
        let gamma = max(0.01, p.damping)
        let lambda = max(0.0, p.nonlinearity)
        let f0 = max(0.0, p.driveAmplitude)

        let volume = 2.0 * pow(Double.pi, 2.0) * radius * pow(minorRadius, 2.0)
        let charge = particle.chargeSign * QRTLConstants.elementaryCharge
        let chargeDensity = charge / volume

        // Explicit dimensional prototype scales (not fitted to experimental muon mass)
        let scales = DimensionalScales(
            phiRef: 1.0,
            mCarrier: 1.0e-28,
            mTwister: 5.0e-29,
            kTwister: 5.0e-29 * omega0 * omega0,
            latLength: minorRadius,
            eQuarkBase: QRTLConstants.fixedQuarkBaseJoules,
            ePhase: 2.0e-13,
            gBorlagrinoMass: 4.5e-13,
            vDriveScale: 2.5e7
        )

        let kappaRes = 0.65 * p.borlagrinoDrive
        let kappaLat = 0.45 * p.borlagrinoDrive
        let kappaB = 0.35 * p.borlagrinoDrive
        let gammaB = 0.14
        let alphaBTw = 0.85 * p.borlagrinoDrive
        let alphaBM = 0.75 * p.borlagrinoMassCoupling
        let alphaQuark = 0.25 + 0.40 * p.borlagrinoMassCoupling
        let gammaV = 0.15
        let sigmaBQ = 0.20 + 0.80 * p.chargeDetectionCoupling

        var state = LatticeState(
            phi: (0..<n).map { j in 2.0 * Double.pi * Double(j) * winding / Double(n) },
            amp: Array(repeating: max(0.05, f0 * 0.5), count: n),
            velAmp: Array(repeating: 0.0, count: n),
            phiB: Array(repeating: 0.15 * scales.phiRef, count: n),
            vInduced: 1.0e5
        )

        let dt = 0.02
        let windowTime = 100.0
        let maxTime = 3000.0
        let stepsPerWindow = Int((windowTime / dt).rounded())
        let maxWindows = Int((maxTime / windowTime).rounded())
        let sampleEvery = 10
        let relativeTolerance = 1.0e-3
        let velocityFloor = 1.0 // m/s, so a velocity decaying to zero can settle
        let requiredPasses = 3
        let detectionFactor = 0.25 + 0.75 * p.chargeDetectionCoupling

        func step(_ current: LatticeState) -> LatticeState {
            rk4Step(
                state: current,
                dt: dt,
                omega0: omega0,
                gamma: gamma,
                lambda: lambda,
                f0: f0,
                kappaRes: kappaRes,
                kappaLat: kappaLat,
                kappaB: kappaB,
                gammaB: gammaB,
                alphaBTw: alphaBTw,
                alphaBM: alphaBM,
                alphaQuark: alphaQuark,
                gammaV: gammaV,
                sigmaBQ: sigmaBQ,
                scales: scales
            )
        }

        func energy(_ current: LatticeState) -> QRTLEnergyBudget {
            computeEnergyBudget(
                state: current,
                n: n,
                winding: winding,
                charge: charge,
                radius: radius,
                minorRadius: minorRadius,
                lambda: lambda,
                kappaLat: kappaLat,
                kappaRes: kappaRes,
                borlagrinoMassCoupling: p.borlagrinoMassCoupling,
                chargeDetectionCoupling: p.chargeDetectionCoupling,
                scales: scales
            )
        }

        func accumulate(_ current: LatticeState, into sum: inout QRTLWindowAverage) {
            var cosSum = 0.0
            var sinSum = 0.0
            var ampSum = 0.0
            var massSum = 0.0
            for j in 0..<n {
                cosSum += cos(current.phi[j])
                sinSum += sin(current.phi[j])
                ampSum += abs(current.amp[j])
                massSum += current.amp[j] * cos(current.phi[j])
            }
            let flow = current.phiB.reduce(0.0, +) / Double(n)
            let velocity = current.vInduced * detectionFactor
            let budget = energy(current)

            sum.velocity += velocity
            sum.maxSpeed = max(sum.maxSpeed, abs(velocity))
            sum.flow += flow
            sum.amplitude += ampSum / Double(n)
            sum.coherence += hypot(cosSum, sinSum) / Double(n)
            sum.borlagrinoMass += -p.borlagrinoMassCoupling
                * scales.gBorlagrinoMass
                * (flow / scales.phiRef)
                * (massSum / Double(n))
            sum.current += budget.currentEnergyJoules
            sum.quark += budget.quarkEnergyJoules
            sum.twister += budget.twisterEnergyJoules
            sum.interaction += budget.interactionEnergyJoules
            sum.field += budget.fieldEnergyJoules
        }

        func scaled(_ sum: QRTLWindowAverage, by k: Double) -> QRTLWindowAverage {
            QRTLWindowAverage(
                velocity: sum.velocity * k,
                maxSpeed: sum.maxSpeed,
                flow: sum.flow * k,
                amplitude: sum.amplitude * k,
                coherence: sum.coherence * k,
                borlagrinoMass: sum.borlagrinoMass * k,
                current: sum.current * k,
                quark: sum.quark * k,
                twister: sum.twister * k,
                interaction: sum.interaction * k,
                field: sum.field * k
            )
        }

        // Run until the window averages of velocity and total energy stop changing.
        var average = QRTLWindowAverage()
        var previous: QRTLWindowAverage?
        var passes = 0
        var settled = false
        var simulatedTime = 0.0

        for window in 1...maxWindows {
            try Task.checkCancellation()

            var sum = QRTLWindowAverage()
            for stepIndex in 1...stepsPerWindow {
                state = step(state)
                if stepIndex % sampleEvery == 0 {
                    accumulate(state, into: &sum)
                }
            }
            average = scaled(sum, by: 1.0 / Double(stepsPerWindow / sampleEvery))
            simulatedTime = Double(window) * windowTime

            guard average.velocity.isFinite, average.totalEnergy.isFinite else { break }

            if let last = previous {
                let velocityHolds = abs(average.velocity - last.velocity)
                    <= max(velocityFloor, relativeTolerance * abs(average.velocity))
                let energyHolds = abs(average.totalEnergy - last.totalEnergy)
                    <= relativeTolerance * abs(average.totalEnergy)
                passes = (velocityHolds && energyHolds) ? passes + 1 : 0
            }
            previous = average

            if passes >= requiredPasses {
                settled = true
                break
            }
        }

        // Stability: advance undisturbed and disturbed copies together,
        // so both are compared at the same simulation time.
        var reference = state
        var perturbed = state
        for j in 0..<n {
            let sign: Double = (j % 2 == 0) ? 1.0 : -1.0
            perturbed.amp[j] += sign * 0.05
            perturbed.phi[j] += sign * 0.04
            perturbed.phiB[j] += sign * 0.02 * scales.phiRef
        }

        var maxPerturbedAmp = 0.0
        for _ in 0..<250 {
            reference = step(reference)
            perturbed = step(perturbed)
            let stepMaxAmp = perturbed.amp.map { abs($0) }.max() ?? 0.0
            if stepMaxAmp > maxPerturbedAmp {
                maxPerturbedAmp = stepMaxAmp
            }
        }

        let referenceEnergy = energy(reference).totalEnergyJoules
        let perturbedEnergy = energy(perturbed).totalEnergyJoules

        let energyDriftPct = abs(perturbedEnergy - referenceEnergy)
            / max(1.0e-30, abs(referenceEnergy)) * 100.0
        let stateDelta = zip(reference.amp, perturbed.amp)
            .map { abs($0 - $1) }
            .max() ?? 0.0
        let recovered = stateDelta < 0.05 && maxPerturbedAmp.isFinite && maxPerturbedAmp < 10.0
        let isStable = recovered && energyDriftPct < 5.0

        let stability = QRTLStabilityReport(
            isStable: isStable,
            postPerturbationMaxAmplitude: maxPerturbedAmp,
            postPerturbationDriftPercent: energyDriftPct,
            recovered: recovered
        )

        // Winding actually present in the final lattice phases.
        var wrappedPhaseSum = 0.0
        for j in 0..<n {
            let d = state.phi[(j + 1) % n] - state.phi[j]
            wrappedPhaseSum += atan2(sin(d), cos(d))
        }
        let measuredWinding = Int((wrappedPhaseSum / (2.0 * Double.pi)).rounded())

        // Every observable below comes from the same final averaging window.
        let borlagrinoFlowRaw = average.flow
        let normalizedFlow = borlagrinoFlowRaw / scales.phiRef
        let meanAmplitude = average.amplitude
        let phaseCoherence = average.coherence
        let borlagrinoMassEnergyJ = average.borlagrinoMass

        let inducedVelocity = average.velocity
        let subLuminal = average.maxSpeed < QRTLConstants.speedOfLight
        let transferredMomentum = scales.mCarrier * inducedVelocity

        let inducedCurrentDensity = chargeDensity * inducedVelocity
        let inducedCurrent = (winding * charge * inducedVelocity) / (2.0 * Double.pi * radius)
        let magneticMoment = 0.5 * winding * charge * inducedVelocity * radius

        let budget = QRTLEnergyBudget(
            currentEnergyJoules: average.current,
            quarkEnergyJoules: average.quark,
            twisterEnergyJoules: average.twister,
            interactionEnergyJoules: average.interaction,
            fieldEnergyJoules: average.field
        )

        let validState = settled && subLuminal && budget.totalEnergyJoules.isFinite && budget.totalEnergyJoules > 0
        let massKg: Double? = validState
            ? budget.totalEnergyJoules / pow(QRTLConstants.speedOfLight, 2.0)
            : nil
        let massMeV: Double? = validState
            ? budget.totalEnergyMeV
            : nil

        let spinor = QRTLKinematicSpinorState.rotatedState(degrees: p.spinorRotationDegrees)
        let spinMag = 0.5 * QRTLConstants.hbar

        let gFactor: Double? = massKg.map { m in
            (2.0 * m * abs(magneticMoment)) / (abs(charge) * spinMag)
        }
        let anomaly: Double? = gFactor.map { g in
            (g - 2.0) / 2.0
        }

        let magneticEnergy = -magneticMoment * p.magneticField
        let precessionFrequency: Double? = {
            guard let m = massKg, let g = gFactor else { return nil }
            return (g * abs(charge) * abs(p.magneticField)) / (2.0 * m)
        }()

        return QRTLResult(
            meanAmplitude: meanAmplitude,
            phaseCoherence: phaseCoherence,
            stability: stability,
            borlagrinoFlowRaw: borlagrinoFlowRaw,
            normalizedBorlagrinoFlow: normalizedFlow,
            borlagrinoMassEnergyJoules: borlagrinoMassEnergyJ,
            transferredMomentum: transferredMomentum,
            latticeVolume: volume,
            inducedVelocity: inducedVelocity,
            inducedCurrent: inducedCurrent,
            charge: charge,
            chargeDensity: chargeDensity,
            inducedCurrentDensity: inducedCurrentDensity,
            magneticMoment: magneticMoment,
            energyBudget: budget,
            effectiveMassKg: massKg,
            effectiveMassMeV: massMeV,
            gFactor: gFactor,
            anomaly: anomaly,
            magneticEnergy: magneticEnergy,
            precessionFrequency: precessionFrequency,
            spinor: spinor,
            massDifferencePercent: massMeV.map {
                percentageDifference($0, QRTLConstants.referenceMuonMassMeV)
            },
            momentDifferencePercent: percentageDifference(
                abs(magneticMoment),
                QRTLConstants.referenceMuonMoment
            ),
            gDifferencePercent: gFactor.map {
                percentageDifference($0, QRTLConstants.referenceMuonG)
            },
            velocityIsSubLuminal: subLuminal,
            isSettled: settled,
            simulatedTime: simulatedTime,
            measuredPhaseWinding: measuredWinding
        )
    }

    /// Sweeps Borlagrino drive and Borlagrino–mass coupling to check whether
    /// stable configurations reach the muon rest-energy scale (~105.6584 MeV).
    static func sweepBorlagrinoCouplings(
        baseParameters: QRTLParameters,
        particle: QRTLParticle,
        stepsPerAxis: Int = 6
    ) throws -> QRTLSweepSummary {

        let count = max(2, stepsPerAxis)
        let drives = (0..<count).map { 1.5 * Double($0) / Double(count - 1) }
        let couplings = (0..<count).map { 1.5 * Double($0) / Double(count - 1) }

        var totalPoints = 0
        var stablePoints = 0
        var settledPoints = 0
        var bestMassMeV: Double?
        var bestDrive: Double?
        var bestCoupling: Double?
        var bestMoment: Double?

        for d in drives {
            for c in couplings {
                totalPoints += 1
                var trial = baseParameters
                trial.borlagrinoDrive = d
                trial.borlagrinoMassCoupling = c

                let res = try calculate(parameters: trial, particle: particle)
                if res.isSettled {
                    settledPoints += 1
                }
                if res.stability.isStable, let mMeV = res.effectiveMassMeV {
                    stablePoints += 1
                    if bestMassMeV == nil || mMeV > (bestMassMeV ?? 0.0) {
                        bestMassMeV = mMeV
                        bestDrive = d
                        bestCoupling = c
                        bestMoment = abs(res.magneticMoment)
                    }
                }
            }
        }

        let reachesScale = bestMassMeV.map {
            abs($0 - QRTLConstants.referenceMuonMassMeV) / QRTLConstants.referenceMuonMassMeV < 0.25
        } ?? false

        return QRTLSweepSummary(
            evaluatedGridPoints: totalPoints,
            settledGridPoints: settledPoints,
            stableGridPoints: stablePoints,
            maxStableMassMeV: bestMassMeV,
            driveAtMaxStableMass: bestDrive,
            couplingAtMaxStableMass: bestCoupling,
            momentAtMaxStableMass: bestMoment,
            reachesMuonMassScale: reachesScale
        )
    }

    private static func computeEnergyBudget(
        state s: LatticeState,
        n: Int,
        winding: Double,
        charge: Double,
        radius: Double,
        minorRadius: Double,
        lambda: Double,
        kappaLat: Double,
        kappaRes: Double,
        borlagrinoMassCoupling: Double,
        chargeDetectionCoupling: Double,
        scales: DimensionalScales
    ) -> QRTLEnergyBudget {

        let phiNormMean = (s.phiB.reduce(0.0, +) / Double(n)) / scales.phiRef
        let vInd = s.vInduced * (0.25 + 0.75 * chargeDetectionCoupling)
        let iInd = (winding * charge * vInd) / (2.0 * Double.pi * radius)

        var twisterJ = 0.0
        var phaseOrderingJ = 0.0
        var massResonanceSum = 0.0
        var ampSqSum = 0.0

        for j in 0..<n {
            let jNext = (j + 1) % n
            let a = s.amp[j]
            let vA = s.velAmp[j]
            let dA = s.amp[jNext] - a
            let dPhi = s.phi[jNext] - s.phi[j]

            let disp = scales.latLength * a
            let velDisp = scales.latLength * vA
            let dDisp = scales.latLength * dA

            twisterJ += 0.5 * scales.mTwister * velDisp * velDisp
                + 0.5 * scales.kTwister * disp * disp
                + 0.25 * (scales.kTwister / max(1.0e-30, scales.latLength * scales.latLength)) * lambda * pow(disp, 4.0)
                + 0.5 * scales.kTwister * kappaLat * dDisp * dDisp

            phaseOrderingJ += kappaRes * scales.ePhase * (1.0 - cos(dPhi))
            massResonanceSum += a * cos(s.phi[j])
            ampSqSum += a * a
        }

        let borlagrinoMassJ = -borlagrinoMassCoupling
            * scales.gBorlagrinoMass
            * phiNormMean
            * (massResonanceSum / Double(n))

        let interactionJ = borlagrinoMassJ + (phaseOrderingJ / Double(n))
        let currentJ = 0.5 * scales.mCarrier * vInd * vInd
        let quarkJ = scales.eQuarkBase * (1.0 + 0.1 * borlagrinoMassCoupling * (ampSqSum / Double(n)))

        let inductance = max(
            1.0e-22,
            QRTLConstants.vacuumPermeability * radius * max(0.5, log(8.0 * radius / minorRadius) - 2.0)
        )
        let fieldJ = 0.5 * inductance * iInd * iInd

        return QRTLEnergyBudget(
            currentEnergyJoules: currentJ,
            quarkEnergyJoules: quarkJ,
            twisterEnergyJoules: twisterJ,
            interactionEnergyJoules: interactionJ,
            fieldEnergyJoules: fieldJ
        )
    }

    // MARK: - RK4 Integrator

    private static func derivatives(
        state s: LatticeState,
        omega0: Double,
        gamma: Double,
        lambda: Double,
        f0: Double,
        kappaRes: Double,
        kappaLat: Double,
        kappaB: Double,
        gammaB: Double,
        alphaBTw: Double,
        alphaBM: Double,
        alphaQuark: Double,
        gammaV: Double,
        sigmaBQ: Double,
        scales: DimensionalScales
    ) -> LatticeState {

        let n = s.phi.count
        var dPhi = Array(repeating: 0.0, count: n)
        var dAmp = Array(repeating: 0.0, count: n)
        var dVelAmp = Array(repeating: 0.0, count: n)
        var dPhiB = Array(repeating: 0.0, count: n)

        var flowDriveSum = 0.0

        for j in 0..<n {
            let jPrev = (j - 1 + n) % n
            let jNext = (j + 1) % n

            let sinNext = sin(s.phi[jNext] - s.phi[j])
            let sinPrev = sin(s.phi[jPrev] - s.phi[j])

            let phiBNorm = s.phiB[j] / scales.phiRef
            let laplacianPhiB = s.phiB[jNext] - 2.0 * s.phiB[j] + s.phiB[jPrev]

            dPhi[j] = omega0
                + kappaRes * (sinNext + sinPrev)
                + 0.15 * sigmaBQ * phiBNorm

            let laplacianA = s.amp[jNext] - 2.0 * s.amp[j] + s.amp[jPrev]
            let accA = -gamma * s.velAmp[j]
                - (omega0 * omega0) * s.amp[j]
                - lambda * pow(s.amp[j], 3.0)
                + f0 * cos(s.phi[j])
                + kappaLat * laplacianA
                + 0.20 * alphaBM * phiBNorm

            dAmp[j] = s.velAmp[j]
            dVelAmp[j] = accA

            dPhiB[j] = -gammaB * s.phiB[j]
                + scales.phiRef * alphaBTw * (s.amp[j] * s.amp[j]) * sinNext
                + kappaB * laplacianPhiB

            flowDriveSum += phiBNorm * (0.5 + 0.5 * abs(s.amp[j]))
        }

        let meanPhiBNorm = flowDriveSum / Double(n)
        let dvInduced = -gammaV * s.vInduced
            + scales.vDriveScale * alphaBM * meanPhiBNorm
            - alphaQuark * s.vInduced

        return LatticeState(
            phi: dPhi,
            amp: dAmp,
            velAmp: dVelAmp,
            phiB: dPhiB,
            vInduced: dvInduced
        )
    }

    private static func rk4Step(
        state s: LatticeState,
        dt: Double,
        omega0: Double,
        gamma: Double,
        lambda: Double,
        f0: Double,
        kappaRes: Double,
        kappaLat: Double,
        kappaB: Double,
        gammaB: Double,
        alphaBTw: Double,
        alphaBM: Double,
        alphaQuark: Double,
        gammaV: Double,
        sigmaBQ: Double,
        scales: DimensionalScales
    ) -> LatticeState {

        func add(_ a: LatticeState, _ b: LatticeState, scale: Double) -> LatticeState {
            LatticeState(
                phi: zip(a.phi, b.phi).map { $0 + scale * $1 },
                amp: zip(a.amp, b.amp).map { $0 + scale * $1 },
                velAmp: zip(a.velAmp, b.velAmp).map { $0 + scale * $1 },
                phiB: zip(a.phiB, b.phiB).map { $0 + scale * $1 },
                vInduced: a.vInduced + scale * b.vInduced
            )
        }

        let k1 = derivatives(
            state: s, omega0: omega0, gamma: gamma, lambda: lambda, f0: f0,
            kappaRes: kappaRes, kappaLat: kappaLat, kappaB: kappaB, gammaB: gammaB,
            alphaBTw: alphaBTw, alphaBM: alphaBM, alphaQuark: alphaQuark,
            gammaV: gammaV, sigmaBQ: sigmaBQ, scales: scales
        )
        let k2 = derivatives(
            state: add(s, k1, scale: 0.5 * dt), omega0: omega0, gamma: gamma, lambda: lambda, f0: f0,
            kappaRes: kappaRes, kappaLat: kappaLat, kappaB: kappaB, gammaB: gammaB,
            alphaBTw: alphaBTw, alphaBM: alphaBM, alphaQuark: alphaQuark,
            gammaV: gammaV, sigmaBQ: sigmaBQ, scales: scales
        )
        let k3 = derivatives(
            state: add(s, k2, scale: 0.5 * dt), omega0: omega0, gamma: gamma, lambda: lambda, f0: f0,
            kappaRes: kappaRes, kappaLat: kappaLat, kappaB: kappaB, gammaB: gammaB,
            alphaBTw: alphaBTw, alphaBM: alphaBM, alphaQuark: alphaQuark,
            gammaV: gammaV, sigmaBQ: sigmaBQ, scales: scales
        )
        let k4 = derivatives(
            state: add(s, k3, scale: dt), omega0: omega0, gamma: gamma, lambda: lambda, f0: f0,
            kappaRes: kappaRes, kappaLat: kappaLat, kappaB: kappaB, gammaB: gammaB,
            alphaBTw: alphaBTw, alphaBM: alphaBM, alphaQuark: alphaQuark,
            gammaV: gammaV, sigmaBQ: sigmaBQ, scales: scales
        )

        let n = s.phi.count
        var nextPhi = Array(repeating: 0.0, count: n)
        var nextAmp = Array(repeating: 0.0, count: n)
        var nextVelAmp = Array(repeating: 0.0, count: n)
        var nextPhiB = Array(repeating: 0.0, count: n)

        for j in 0..<n {
            nextPhi[j] = s.phi[j] + (dt / 6.0) * (k1.phi[j] + 2.0 * k2.phi[j] + 2.0 * k3.phi[j] + k4.phi[j])
            nextAmp[j] = s.amp[j] + (dt / 6.0) * (k1.amp[j] + 2.0 * k2.amp[j] + 2.0 * k3.amp[j] + k4.amp[j])
            nextVelAmp[j] = s.velAmp[j] + (dt / 6.0) * (k1.velAmp[j] + 2.0 * k2.velAmp[j] + 2.0 * k3.velAmp[j] + k4.velAmp[j])
            nextPhiB[j] = s.phiB[j] + (dt / 6.0) * (k1.phiB[j] + 2.0 * k2.phiB[j] + 2.0 * k3.phiB[j] + k4.phiB[j])
        }

        let nextVInduced = s.vInduced + (dt / 6.0) * (k1.vInduced + 2.0 * k2.vInduced + 2.0 * k3.vInduced + k4.vInduced)

        return LatticeState(
            phi: nextPhi,
            amp: nextAmp,
            velAmp: nextVelAmp,
            phiB: nextPhiB,
            vInduced: nextVInduced
        )
    }

    private static func percentageDifference(_ calculated: Double, _ reference: Double) -> Double {
        guard reference != 0 else { return 0 }
        return abs(calculated - reference) / abs(reference) * 100.0
    }
}

// MARK: - Main ContentView

struct ContentView: View {

    @State private var particle: QRTLParticle = .positive

    @State private var siteCount = 8
    @State private var windingNumber = 1

    @State private var driveAmplitude = 0.85
    @State private var naturalFrequency = 2.40
    @State private var damping = 0.18
    @State private var nonlinearity = 0.35

    @State private var borlagrinoDrive = 0.80
    @State private var borlagrinoMassCoupling = 0.80
    @State private var chargeDetectionCoupling = 0.55

    @State private var magneticField = 1.0
    @State private var spinorRotationDegrees = 0.0

    private var parameters: QRTLParameters {
        QRTLParameters(
            siteCount: siteCount,
            majorRadius: 1.0e-14,
            minorRadius: 2.0e-15,
            windingNumber: windingNumber,
            driveAmplitude: driveAmplitude,
            naturalFrequency: naturalFrequency,
            damping: damping,
            nonlinearity: nonlinearity,
            borlagrinoDrive: borlagrinoDrive,
            borlagrinoMassCoupling: borlagrinoMassCoupling,
            chargeDetectionCoupling: chargeDetectionCoupling,
            magneticField: magneticField,
            spinorRotationDegrees: spinorRotationDegrees
        )
    }

    nonisolated private struct RunKey: Hashable, Sendable {
        let parameters: QRTLParameters
        let particle: QRTLParticle
    }

    @State private var latestResult: QRTLResult?
    @State private var latestResultKey: RunKey?
    @State private var latestSweep: QRTLSweepSummary?
    @State private var latestSweepKey: RunKey?

    private var resultKey: RunKey {
        RunKey(parameters: parameters, particle: particle)
    }

    /// The sweep overrides drive and coupling, and its results do not use
    /// the magnetic field or spinor angle, so changing those does not restart it.
    private var sweepKey: RunKey {
        var base = parameters
        base.borlagrinoDrive = 0.0
        base.borlagrinoMassCoupling = 0.0
        base.magneticField = 0.0
        base.spinorRotationDegrees = 0.0
        return RunKey(parameters: base, particle: particle)
    }

    private var isResultCurrent: Bool {
        latestResultKey == resultKey
    }

    /// Runs work off the main thread and cancels it when the caller is cancelled.
    nonisolated private static func runInBackground<T: Sendable>(
        _ work: @escaping @Sendable () throws -> T
    ) async -> T? {
        let task = Task.detached(priority: .userInitiated) { try work() }
        return await withTaskCancellationHandler {
            try? await task.value
        } onCancel: {
            task.cancel()
        }
    }

    private func updateResult(for key: RunKey) async {
        // Short pause so dragging a slider does not start many runs.
        try? await Task.sleep(nanoseconds: 300_000_000)
        guard !Task.isCancelled else { return }

        let value = await Self.runInBackground {
            try QRTLModel.calculate(parameters: key.parameters, particle: key.particle)
        }
        guard !Task.isCancelled, let value else { return }
        latestResult = value
        latestResultKey = key
    }

    private func updateSweep(for key: RunKey) async {
        guard latestSweepKey != key else { return }
        latestSweep = nil
        latestSweepKey = nil

        try? await Task.sleep(nanoseconds: 600_000_000)
        guard !Task.isCancelled else { return }

        let value = await Self.runInBackground {
            try QRTLModel.sweepBorlagrinoCouplings(
                baseParameters: key.parameters,
                particle: key.particle,
                stepsPerAxis: 5
            )
        }
        guard !Task.isCancelled, let value else { return }
        latestSweep = value
        latestSweepKey = key
    }

    var body: some View {

        NavigationStack {

            ScrollView {

                VStack(alignment: .leading, spacing: 18) {

                    header
                    particleSelector
                    latticeVisualization
                    resonanceControls
                    borlagrinoControls
                    fieldAndSpinorControls

                    if !isResultCurrent {
                        HStack(spacing: 10) {
                            ProgressView()
                            Text("Running until the model settles…")
                                .font(.subheadline)
                        }
                    }

                    if let result = latestResult {
                        Group {
                            settlingStatus(result)
                            borlagrinoAndDetectionDiagnostics(result)
                            energyResults(result)
                            massResults(result)
                            magneticResults(result)
                            sweepResults
                            comparisonResults(result)
                        }
                        // Dim old numbers while new ones are being calculated.
                        .opacity(isResultCurrent ? 1.0 : 0.35)
                    }

                    assumedInputs
                    developmentStatus
                }
                .padding()
            }
            .background(Color(uiColor: .systemGroupedBackground))
            .navigationTitle("QRTL Muon Model")
            .navigationBarTitleDisplayMode(.inline)
            .task(id: resultKey) {
                await updateResult(for: resultKey)
            }
            .task(id: sweepKey) {
                await updateSweep(for: sweepKey)
            }
        }
    }

    private var header: some View {
        VStack(alignment: .leading, spacing: 7) {
            Text("QUARK RESONANCE TWISTER LATTICE")
                .font(.caption)
                .fontWeight(.bold)
                .tracking(1.5)
                .foregroundStyle(.secondary)

            Text("Borlagrino–Mass Interaction Prototype")
                .font(.title2)
                .fontWeight(.bold)

            Text(
                "Evaluates Borlagrino flow strength, flow–mass coupling, induced current, "
                + "stability, and muon mass/moment scaling."
            )
            .font(.subheadline)
            .foregroundStyle(.secondary)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private var particleSelector: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("Charge configuration")
                .font(.headline)

            Picker("Particle", selection: $particle) {
                ForEach(QRTLParticle.allCases) { item in
                    Text(item.rawValue).tag(item)
                }
            }
            .pickerStyle(.segmented)

            Text("Selected configuration: \(particle.symbol) (q = \(particle == .positive ? "+e" : "−e"))")
                .font(.caption)
                .foregroundStyle(.secondary)
        }
        .panelStyle()
    }

    private var latticeVisualization: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Text("Toroidal quark–twister lattice")
                    .font(.headline)

                Spacer()

                Text("N = \(siteCount) • Winding: \(windingNumber)")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }

            QRTLSceneView(
                particle: particle,
                siteCount: siteCount,
                windingNumber: windingNumber,
                amplitude: latestResult?.meanAmplitude ?? driveAmplitude * 0.5,
                frequency: naturalFrequency,
                magneticField: magneticField,
                precessionFrequency: latestResult?.precessionFrequency
            )
            .frame(height: 260)
            .clipShape(RoundedRectangle(cornerRadius: 14))
        }
    }

    private var resonanceControls: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text("Twister resonance & lattice")
                .font(.headline)

            HStack {
                Text("Lattice twister sites (N)")
                Spacer()
                Stepper("\(siteCount)", value: $siteCount, in: 4...16)
                    .fixedSize()
            }

            HStack {
                Text("Phase winding number")
                Spacer()
                Stepper("\(windingNumber)", value: $windingNumber, in: 1...5)
                    .fixedSize()
            }

            parameterSlider("Drive amplitude (F₀)", value: $driveAmplitude, range: 0.1...2.0, format: "%.2f")
            parameterSlider("Natural frequency (ω₀)", value: $naturalFrequency, range: 0.5...6.0, format: "%.2f")
            parameterSlider("Nonlinear stiffness (λ)", value: $nonlinearity, range: 0.0...1.5, format: "%.2f")
            parameterSlider("Damping (γ)", value: $damping, range: 0.02...1.0, format: "%.2f")
        }
        .panelStyle()
    }

    private var borlagrinoControls: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text("Borlagrino flow & mass coupling")
                .font(.headline)

            parameterSlider("Borlagrino flow drive", value: $borlagrinoDrive, range: 0.0...1.5, format: "%.2f")
            parameterSlider("Borlagrino–mass coupling", value: $borlagrinoMassCoupling, range: 0.0...1.5, format: "%.2f")
            parameterSlider("Charge detection coupling", value: $chargeDetectionCoupling, range: 0.0...1.5, format: "%.2f")
        }
        .panelStyle()
    }

    private var fieldAndSpinorControls: some View {
        let spinor = QRTLKinematicSpinorState.rotatedState(degrees: spinorRotationDegrees)

        return VStack(alignment: .leading, spacing: 14) {
            Text("External field & kinematic spinor check")
                .font(.headline)

            parameterSlider("External magnetic field (B)", value: $magneticField, range: -5.0...5.0, format: "%.2f T")
            parameterSlider("Spinor rotation angle (θ)", value: $spinorRotationDegrees, range: 0.0...720.0, format: "%.0f°")

            resultRow(
                "Spinor component α",
                value: String(format: "%.4f %+.4fi", spinor.alphaReal, spinor.alphaImag)
            )
            resultRow("Spin projection ⟨S_z⟩", value: scientific(spinor.spinProjectionZ) + " J·s")

            Text("Kinematic SU(2) rotation check only; ab initio spin-½ emergence remains open.")
                .font(.caption)
                .foregroundStyle(.secondary)
        }
        .panelStyle()
    }

    private func borlagrinoAndDetectionDiagnostics(_ result: QRTLResult) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("Borlagrino flow & detection diagnostics")
                .font(.headline)

            resultRow("Perturbation stability", value: result.stability.isStable ? "Stable & recovered" : "Unstable / drifted")
            resultRow("Post-kick energy drift", value: percentText(result.stability.postPerturbationDriftPercent))
            resultRow("Borlagrino flow (Φ_B, native)", value: settledText(result, scientific(result.borlagrinoFlowRaw) + " Φ"))
            resultRow("Normalized flow (Φ̃_B = Φ_B/Φ_ref)", value: settledText(result, String(format: "%.4f", result.normalizedBorlagrinoFlow)))
            resultRow("Borlagrino–mass energy (E_{B-m})", value: settledText(result, scientific(result.borlagrinoMassEnergyJoules) + " J"))
            resultRow("Transferred momentum (p_{B-m})", value: settledText(result, scientific(result.transferredMomentum) + " kg·m/s"))
            resultRow("Induced velocity (v_ind)", value: settledText(result, scientific(result.inducedVelocity) + " m/s"))
            resultRow("Induced current (I_ind)", value: settledText(result, scientific(result.inducedCurrent) + " A"))
            resultRow("Induced current density (J_ind)", value: settledText(result, scientific(result.inducedCurrentDensity) + " A/m²"))
            resultRow("Sub-luminal check (|v_ind| < c)", value: result.velocityIsSubLuminal ? "Valid (< c)" : "Exceeds c")
        }
        .panelStyle()
    }

    private func energyResults(_ result: QRTLResult) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("Total QRTL rest-energy budget")
                .font(.headline)

            energyRow("Induced flow kinetic energy", value: result.energyBudget.currentEnergyJoules, settled: result.isSettled)
            energyRow("Quark lattice energy", value: result.energyBudget.quarkEnergyJoules, settled: result.isSettled)
            energyRow("Twister oscillator energy", value: result.energyBudget.twisterEnergyJoules, settled: result.isSettled)
            energyRow("Interaction energy (incl. Φ_B–mass)", value: result.energyBudget.interactionEnergyJoules, settled: result.isSettled)
            energyRow("Self-magnetic field energy", value: result.energyBudget.fieldEnergyJoules, settled: result.isSettled)

            Divider()

            energyRow("Total rest energy (E_QRTL)", value: result.energyBudget.totalEnergyJoules, settled: result.isSettled)
        }
        .panelStyle()
    }

    private func massResults(_ result: QRTLResult) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("Effective mass (m = E_QRTL / c²)")
                .font(.headline)

            resultRow(
                "Calculated mass",
                value: result.effectiveMassMeV.map { String(format: "%.6f MeV/c²", $0) } ?? (result.isSettled ? "Invalid state (|v| ≥ c or E ≤ 0)" : "Not settled")
            )
            resultRow(
                "Calculated mass (kg)",
                value: result.effectiveMassKg.map { scientific($0) + " kg" } ?? "Unavailable"
            )
            resultRow(
                "Measured muon reference",
                value: String(format: "%.7f MeV/c²", QRTLConstants.referenceMuonMassMeV)
            )
        }
        .panelStyle()
    }

    private func magneticResults(_ result: QRTLResult) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("Magnetic properties & precession")
                .font(.headline)

            resultRow("Calculated magnetic moment", value: settledText(result, scientific(result.magneticMoment) + " J/T"))
            resultRow("Measured magnetic moment", value: scientific(QRTLConstants.referenceMuonMoment) + " J/T")
            resultRow("Magnetic energy (E_B = −μ·B)", value: settledText(result, scientific(result.magneticEnergy) + " J"))
            resultRow("Derived g-factor", value: result.gFactor.map { String(format: "%.8f", $0) } ?? "Unavailable")
            resultRow("Derived anomaly (a_μ)", value: result.anomaly.map { String(format: "%.8f", $0) } ?? "Unavailable")
            resultRow(
                "Larmor precession (ω_L)",
                value: result.precessionFrequency.map { scientific($0) + " rad/s" } ?? "Unavailable"
            )
        }
        .panelStyle()
    }

    private func settlingStatus(_ result: QRTLResult) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("Settling")
                .font(.headline)

            resultRow(
                "Long-run averages",
                value: result.isSettled ? "Settled" : "Not settled"
            )
            resultRow("Simulated time", value: String(format: "%.0f", result.simulatedTime))
            resultRow("Phase winding in final lattice", value: "\(result.measuredPhaseWinding)")

            Text("Settled means the 100-unit averages of velocity and total energy stayed within 0.1% (velocity floor 1 m/s) for three comparisons in a row, with a limit of 3000. Values shown are last-window averages. Amplitude is not part of the test.")
                .font(.caption)
                .foregroundStyle(.secondary)
        }
        .panelStyle()
    }

    private var assumedInputs: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("Assumed inputs (not derived)")
                .font(.headline)

            resultRow("Quark base energy", value: String(format: "%.2f MeV", QRTLConstants.fixedQuarkBaseJoules / QRTLConstants.joulesPerMeV))
            resultRow("Φ_ref", value: "1.0")
            resultRow("Φ_B–mass energy scale", value: "4.5e-13 J")
            resultRow("Phase energy scale", value: "2.0e-13 J")
            resultRow("Velocity drive scale", value: "2.5e7 m/s")
            resultRow("Carrier / twister mass", value: "1.0e-28 / 5.0e-29 kg")
            resultRow("Major / minor radius", value: "1.0e-14 / 2.0e-15 m")
            resultRow("Charge", value: "±e, set by the picker")
            resultRow("Spin used for g", value: "ħ/2, assigned")

            Text("Mass, μ, g and a_μ depend on these choices, so matching a measurement by adjusting them would not be a prediction. Coupling formulas in the solver also use hand-set coefficients.")
                .font(.caption)
                .foregroundStyle(.secondary)
        }
        .panelStyle()
    }

    @ViewBuilder
    private var sweepResults: some View {
        if let sweepSummary = latestSweep, latestSweepKey == sweepKey {
            sweepPanel(sweepSummary)
        } else {
            HStack(spacing: 10) {
                ProgressView()
                Text("Running coupling sweep…")
                    .font(.subheadline)
            }
            .panelStyle()
        }
    }

    private func sweepPanel(_ sweepSummary: QRTLSweepSummary) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("Borlagrino strength sweep (0.0–1.5 grid)")
                .font(.headline)

            resultRow(
                "Settled grid configurations",
                value: "\(sweepSummary.settledGridPoints) / \(sweepSummary.evaluatedGridPoints)"
            )
            resultRow(
                "Settled and stable",
                value: "\(sweepSummary.stableGridPoints) / \(sweepSummary.evaluatedGridPoints)"
            )
            resultRow(
                "Reaches ~105.66 MeV muon scale?",
                value: sweepSummary.reachesMuonMassScale ? "Yes (within 25%)" : "No (insufficient in current scales)"
            )
            resultRow(
                "Peak stable mass in sweep",
                value: sweepSummary.maxStableMassMeV.map { String(format: "%.4f MeV/c²", $0) } ?? "None settled and stable"
            )
            resultRow(
                "Drive / mass coupling at peak",
                value: {
                    if let d = sweepSummary.driveAtMaxStableMass, let c = sweepSummary.couplingAtMaxStableMass {
                        return String(format: "Drive %.2f, Coupling %.2f", d, c)
                    }
                    return "N/A"
                }()
            )
            resultRow(
                "|μ| at peak stable mass",
                value: sweepSummary.momentAtMaxStableMass.map { scientific($0) + " J/T" } ?? "N/A"
            )
        }
        .panelStyle()
    }

    private func comparisonResults(_ result: QRTLResult) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("Experimental comparison")
                .font(.headline)

            resultRow("Muon mass difference", value: result.massDifferencePercent.map(percentText) ?? "Unavailable")
            resultRow("Magnetic moment difference", value: settledText(result, percentText(result.momentDifferencePercent)))
            resultRow("g-factor difference", value: result.gDifferencePercent.map(percentText) ?? "Unavailable")
            resultRow("Measured g-factor", value: String(format: "%.8f", QRTLConstants.referenceMuonG))
            resultRow("Measured anomaly", value: String(format: "%.8f", QRTLConstants.referenceMuonAnomaly))
        }
        .panelStyle()
    }

    private var developmentStatus: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("QRTL model status")
                .font(.headline)

            statusRow("Borlagrino flow variable & Φ_ref scale", "Implemented (prototype)", .green)
            statusRow("Borlagrino–mass interaction equation", "Implemented (prototype)", .green)
            statusRow("Perturbation & coupling-sweep test", "Implemented", .green)
            statusRow("Observables from one settled average", "Implemented", .green)
            statusRow("Current feedback into phase & amplitude", "Not implemented", .red)
            statusRow("Mass, μ, g, a_μ without prototype scales", "Open derivation", .red)
            statusRow("Muon mass scale from Borlagrino flow", "Not yet reached without scale derivation", .orange)
            statusRow("First-principles Φ_ref & g_{B-m} derivation", "Open derivation", .red)
            statusRow("Ab initio charge & spin-½ emergence", "Open derivation", .red)
        }
        .panelStyle()
    }

    private func parameterSlider(
        _ title: String,
        value: Binding<Double>,
        range: ClosedRange<Double>,
        format: String
    ) -> some View {
        VStack(alignment: .leading, spacing: 5) {
            HStack {
                Text(title)
                Spacer()
                Text(String(format: format, value.wrappedValue))
                    .monospacedDigit()
            }
            Slider(value: value, in: range)
        }
    }

    private func resultRow(_ label: String, value: String) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 8) {
            Text(label)
                .font(.subheadline)
                .foregroundStyle(.secondary)
            Spacer(minLength: 8)
            Text(value)
                .font(.subheadline)
                .fontWeight(.medium)
                .monospacedDigit()
                .multilineTextAlignment(.trailing)
                .textSelection(.enabled)
        }
    }

    private func energyRow(_ label: String, value: Double, settled: Bool) -> some View {
        resultRow(label, value: settled ? scientific(value) + " J" : "Not settled")
    }

    private func settledText(_ result: QRTLResult, _ text: String) -> String {
        result.isSettled ? text : "Not settled"
    }

    private func statusRow(_ label: String, _ status: String, _ color: Color) -> some View {
        HStack {
            Text(label)
                .font(.subheadline)
            Spacer()
            Text(status)
                .font(.caption)
                .fontWeight(.semibold)
                .foregroundStyle(color)
        }
    }

    private func scientific(_ value: Double) -> String {
        guard value.isFinite else { return "Undefined" }
        return String(format: "%.4e", value)
    }

    private func percentText(_ value: Double) -> String {
        guard value.isFinite else { return "Undefined" }
        return String(format: "%.5f%%", value)
    }
}

private extension View {
    func panelStyle() -> some View {
        self
            .padding()
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(Color(uiColor: .secondarySystemGroupedBackground))
            .clipShape(RoundedRectangle(cornerRadius: 14))
    }
}

struct QRTLSceneView: UIViewRepresentable {

    let particle: QRTLParticle
    let siteCount: Int
    let windingNumber: Int
    let amplitude: Double
    let frequency: Double
    let magneticField: Double
    let precessionFrequency: Double?

    func makeUIView(context: Context) -> SCNView {
        let view = SCNView()
        view.scene = makeScene()
        view.backgroundColor = UIColor(red: 0.025, green: 0.04, blue: 0.09, alpha: 1.0)
        view.autoenablesDefaultLighting = true
        view.allowsCameraControl = true
        view.antialiasingMode = .multisampling4X
        return view
    }

    func updateUIView(_ view: SCNView, context: Context) {
        guard let root = view.scene?.rootNode,
              let latticeGroup = root.childNode(withName: "latticeGroup", recursively: true),
              let ring = latticeGroup.childNode(withName: "resonanceRing", recursively: true),
              let core = latticeGroup.childNode(withName: "particleCore", recursively: true),
              let twisterContainer = latticeGroup.childNode(withName: "twisterNodes", recursively: true)
        else {
            return
        }

        ring.geometry?.firstMaterial?.diffuse.contents = particle.color
        ring.geometry?.firstMaterial?.emission.contents = particle.color
        core.geometry?.firstMaterial?.diffuse.contents = particle.color
        core.geometry?.firstMaterial?.emission.contents = particle.color

        if twisterContainer.childNodes.count != siteCount {
            twisterContainer.childNodes.forEach { $0.removeFromParentNode() }
            let majorRadius: Float = 1.25
            for j in 0..<siteCount {
                let angle = Float(2.0 * Double.pi * Double(j) / Double(siteCount))
                let nodeGeo = SCNSphere(radius: 0.09)
                let mat = SCNMaterial()
                mat.diffuse.contents = UIColor.white
                mat.emission.contents = UIColor.cyan
                nodeGeo.materials = [mat]

                let node = SCNNode(geometry: nodeGeo)
                node.position = SCNVector3(majorRadius * cos(angle), majorRadius * sin(angle), 0)
                twisterContainer.addChildNode(node)
            }
        }

        let nodeScale = Float(min(1.8, max(0.5, 0.7 + 0.5 * amplitude)))
        for node in twisterContainer.childNodes {
            node.scale = SCNVector3(nodeScale, nodeScale, nodeScale)
        }

        ring.removeAllActions()
        let direction = particle.chargeSign
        let turns = Double(max(1, windingNumber))
        let cycleDuration = max(1.2, 10.0 / max(0.2, frequency))
        let circulation = SCNAction.rotateBy(
            x: 0,
            y: 0,
            z: direction * turns * Double.pi * 2.0,
            duration: cycleDuration
        )
        ring.runAction(SCNAction.repeatForever(circulation))

        latticeGroup.removeAllActions()
        if abs(magneticField) > 0.05 {
            let tiltAngle = Float(min(0.45, max(-0.45, magneticField * 0.08)))
            latticeGroup.eulerAngles.x = tiltAngle

            let omegaL = max(1.0, precessionFrequency ?? 1.0)
            let scaledPrecession = min(6.0, max(0.4, log10(omegaL) * 0.25))
            let precessionDuration = max(1.5, 12.0 / scaledPrecession)
            let precessSign = magneticField >= 0 ? 1.0 : -1.0

            let precess = SCNAction.rotateBy(
                x: 0,
                y: precessSign * Double.pi * 2.0,
                z: 0,
                duration: precessionDuration
            )
            latticeGroup.runAction(SCNAction.repeatForever(precess))
        } else {
            latticeGroup.eulerAngles = SCNVector3Zero
        }
    }

    private func makeScene() -> SCNScene {
        let scene = SCNScene()
        let root = scene.rootNode

        let latticeGroup = SCNNode()
        latticeGroup.name = "latticeGroup"
        root.addChildNode(latticeGroup)

        let coreGeometry = SCNSphere(radius: 0.40)
        coreGeometry.segmentCount = 48
        let coreMaterial = SCNMaterial()
        coreMaterial.diffuse.contents = particle.color
        coreMaterial.emission.contents = particle.color
        coreMaterial.metalness.contents = 0.3
        coreMaterial.roughness.contents = 0.2
        coreGeometry.materials = [coreMaterial]

        let core = SCNNode(geometry: coreGeometry)
        core.name = "particleCore"
        latticeGroup.addChildNode(core)

        let ringGeometry = SCNTorus(ringRadius: 1.25, pipeRadius: 0.08)
        ringGeometry.ringSegmentCount = 120
        ringGeometry.pipeSegmentCount = 24
        let ringMaterial = SCNMaterial()
        ringMaterial.diffuse.contents = particle.color
        ringMaterial.emission.contents = particle.color
        ringMaterial.metalness.contents = 0.5
        ringMaterial.roughness.contents = 0.25
        ringGeometry.materials = [ringMaterial]

        let ring = SCNNode(geometry: ringGeometry)
        ring.name = "resonanceRing"
        latticeGroup.addChildNode(ring)

        let twisterContainer = SCNNode()
        twisterContainer.name = "twisterNodes"
        latticeGroup.addChildNode(twisterContainer)

        let camera = SCNCamera()
        camera.fieldOfView = 48
        let cameraNode = SCNNode()
        cameraNode.camera = camera
        cameraNode.position = SCNVector3(0, 0.6, 5.6)
        cameraNode.look(at: SCNVector3Zero)
        root.addChildNode(cameraNode)

        let ambient = SCNLight()
        ambient.type = .ambient
        ambient.intensity = 450
        let ambientNode = SCNNode()
        ambientNode.light = ambient
        root.addChildNode(ambientNode)

        let directional = SCNLight()
        directional.type = .directional
        directional.intensity = 900
        let lightNode = SCNNode()
        lightNode.light = directional
        lightNode.eulerAngles = SCNVector3(-0.5, 0.5, 0)
        root.addChildNode(lightNode)

        return scene
    }
}

#Preview {
    ContentView()
}

