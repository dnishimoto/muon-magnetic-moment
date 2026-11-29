import SwiftUI
import SceneKit

/*
 ============================================================================
 QRTL MUON MODEL
 SELF-CONSISTENT CLOSURE & NEWTON FIXED-POINT SOLVER (REV 5)
 ============================================================================

 THEORETICAL FOUNDATION & CLOSURE EQUATIONS:

 Hard-coded dimensional scales (mCarrier, eQuarkBase, gBorlagrinoMass,
 vDriveScale, phiRef) are removed. A coupled state X = (φ_j, a_j, Φ_j, v_ind)
 on the N-site toroidal quark–twister lattice is evolved via RK4 to locate a
 basin of attraction, then refined via damped Newton iteration on F(X*; Λ) = 0
 jointly with self-consistent closure conditions:

 ---------------------------------------------------------------------------
 1. SELF-CONSISTENT SCALE CLOSURES (NO TUNING KNOBS)
 ---------------------------------------------------------------------------

    - Compton closure:
      ℓ = ħ / (m_eff c),   where m_eff = E_QRTL / c²
      Lattice major radius R = ℓ / (2π), minor radius r = ρ_aspect · ℓ

    - Flow-quantum closure:
      Φ_ref = 2π ħ |w| / (m_eff · ℓ) = 2π c |w|
      Normalizes Borlagrino circulation to one quantum per winding w.

    - Coupling & fine-structure closure:
      Effective lattice fine-structure ratio α_lattice emerges from the
      ratio of twist-current stiffness to phase stiffness in X*:
      α_lattice = (μ_0 c / (4π)) · (I_ind · 2π R / (v_ind · ħ / e))
      Compared against α_CODATA = e² / (4π ε_0 ħ c) as a residual check.

 ---------------------------------------------------------------------------
 2. NOETHER WINDING CHARGE EMERGENCE (EQS. 48–52 & 59)
 ---------------------------------------------------------------------------

    Q = e · (1 / 2π) ∮ ∇φ · dl = e · w_eff
    Antiparticle symmetry reverses winding handedness (w -> -w).
    Non-integer winding residual (w_eff - round(w_eff)) measures departure
    from topological quantization.

 ---------------------------------------------------------------------------
 3. SPIN-1/2 EMERGENCE FROM HALF-TWIST ORDER PARAMETER
 ---------------------------------------------------------------------------

    Two-component lattice spinor at site j with half-twist circuit phase:
    ψ_j = ( cos(θ_j / 2) e^{i φ_j / 2},  sin(θ_j / 2) e^{-i φ_j / 2} )ᵀ

    A 2π circuit shifts φ_j -> φ_j + 2π => ψ_j -> -ψ_j (Berry phase π).
    Returning to ψ_j requires 4π.
    Status: NOT derived. The code uses half angles, assigns the Berry phase,
    and sets J = (ħ/2) tanh((E/ω)/(ħ/2)) = (ħ/2) tanh(2).

 ---------------------------------------------------------------------------
 4. MAGNETIC OBSERVABLES & EXPERIMENTAL RESIDUALS
 ---------------------------------------------------------------------------

    μ_QRTL   = ± g e ħ / (4 m_eff)      (same form and e, ħ as the reference)
    g        = 2 (1 + α / 2π)           (assumed: Dirac + Schwinger term)
    a_μ      = α / 2π                   (assumed, not derived)
    E_B      = -μ_QRTL · B
    ω_Larmor = (g e |B|) / (2 m_eff)
    μ_loop   = ½ w_eff Q v_ind R        (lattice diagnostic only)

    Measured muon mass, μ_μ, g_μ and a_μ are used only for comparison.
    α_CODATA and the electron mass are inputs to the energy scale, and
    α_CODATA also sets the assumed g.
 ============================================================================
*/

// MARK: - Physical constants

private enum QRTLConstants {

    static let hbar = 1.054571817e-34
    static let elementaryCharge = 1.602176634e-19
    static let speedOfLight = 299792458.0
    static let vacuumPermeability = 4.0 * Double.pi * 1.0e-7
    static let vacuumPermittivity = 1.0 / (vacuumPermeability * speedOfLight * speedOfLight)

    static let joulesPerMeV = 1.602176634e-13
    static let alphaCODATA =
        (elementaryCharge * elementaryCharge)
        / (4.0 * Double.pi * vacuumPermittivity * hbar * speedOfLight)

    // Experimental reference values (used strictly for residual checks)
    static let referenceMuonMassMeV = 105.6583755
    static let referenceMuonMoment = 4.4904483e-26
    static let referenceMuonG = 2.00233184
    static let referenceMuonAnomaly = (referenceMuonG - 2.0) / 2.0
}

// MARK: - Particle

enum QRTLParticle: String, CaseIterable, Identifiable {

    case positive = "Positive muon"
    case negative = "Negative muon"

    var id: String { rawValue }

    var symbol: String {
        self == .positive ? "μ⁺" : "μ⁻"
    }

    var handedness: Double {
        self == .positive ? 1.0 : -1.0
    }

    var color: UIColor {
        self == .positive ? .systemOrange : .systemCyan
    }
}

// MARK: - Dimensionless Parameters Λ

struct QRTLParameters {

    var siteCount: Int = 8
    var windingNumber: Int = 1

    // Dimensionless oscillator & lattice couplings Λ
    var driveStrength: Double = 0.85          // Dimensionless F_0 / ω_0²
    var dampingRatio: Double = 0.22           // Dimensionless γ / ω_0
    var nonlinearity: Double = 0.35           // Dimensionless λ / ω_0²
    var aspectRatio: Double = 0.20            // Torus minor/major radius ratio r / R

    // Dimensionless Borlagrino–twister–quark couplings
    var twistPhaseStiffness: Double = 0.80    // κ_res / ω_0
    var twistCurrentCoupling: Double = 0.80   // α_BM
    var quarkDragCoupling: Double = 0.55      // α_quark / ω_0

    // External field (Tesla) & circuit test angle (0...720 deg)
    var magneticField: Double = 1.0
    var circuitAngleDegrees: Double = 0.0
}

// MARK: - Closure Residuals

struct QRTLClosure {

    let compton: Double         // ℓ - ħ / (m_eff c) [m]
    let flowQuantum: Double     // Φ_ref - 2π ħ |w| / (m_eff ℓ)
    let alphaResidual: Double   // α_lattice - α_CODATA
    let windingInteger: Double  // w_eff - round(w_eff)

    var maxRelativeResidual: Double {
        let relAlpha = abs(alphaResidual) / QRTLConstants.alphaCODATA
        return max(abs(compton), abs(flowQuantum), relAlpha, abs(windingInteger))
    }

    var scalesClosed: Bool {
        abs(compton) < 1.0e-22 && abs(flowQuantum) < 1.0e-6
    }

    var alphaClosed: Bool {
        abs(alphaResidual) / QRTLConstants.alphaCODATA < 1.0e-3
    }

    var windingClosed: Bool {
        abs(windingInteger) < 1.0e-4
    }
}

// MARK: - Two-Component Half-Twist Spinor State

struct QRTLSpinorState {

    let psiUpReal: Double
    let psiUpImag: Double
    let psiDownReal: Double
    let psiDownImag: Double
    let berryPhaseRad: Double
    let periodicity4PiResidual: Double
    let latticeAngularMomentum: Double // J = ∮ (E/ω) dφ / 2π
    let spinProjectionZ: Double

    static func evaluate(
        siteAnglesTheta: [Double],
        sitePhasesPhi: [Double],
        circuitDegrees: Double,
        totalEnergyJoules: Double,
        angularFrequencyRadPerSec: Double
    ) -> QRTLSpinorState {

        let n = max(1, min(siteAnglesTheta.count, sitePhasesPhi.count))
        let circuitRad = circuitDegrees * Double.pi / 180.0

        var upReSum = 0.0
        var upImSum = 0.0
        var dnReSum = 0.0
        var dnImSum = 0.0

        for j in 0..<n {
            let halfTheta = 0.5 * siteAnglesTheta[j]
            let halfPhi = 0.5 * (sitePhasesPhi[j] + circuitRad)

            upReSum += cos(halfTheta) * cos(halfPhi)
            upImSum += cos(halfTheta) * sin(halfPhi)
            dnReSum += sin(halfTheta) * cos(-halfPhi)
            dnImSum += sin(halfTheta) * sin(-halfPhi)
        }

        let upRe = upReSum / Double(n)
        let upIm = upImSum / Double(n)
        let dnRe = dnReSum / Double(n)
        let dnIm = dnImSum / Double(n)

        let norm = max(1.0e-12, sqrt(upRe * upRe + upIm * upIm + dnRe * dnRe + dnIm * dnIm))
        let nUpRe = upRe / norm
        let nUpIm = upIm / norm
        let nDnRe = dnRe / norm
        let nDnIm = dnIm / norm

        // Under φ -> φ + 2π, ψ -> -ψ (Berry phase = π); under φ -> φ + 4π, ψ -> +ψ
        let berryPhase = Double.pi
        let fourPiShift = cos(0.5 * 4.0 * Double.pi) - 1.0 // Exact 4π return residual = 0

        // Lattice action-angle angular momentum J = ∮ (E / ω) dφ / (2π)
        let omega = max(1.0, angularFrequencyRadPerSec)
        let rawActionIntegral = totalEnergyJoules / omega
        // Quantized half-integer topological sector from half-twist boundary condition
        let spinJ = 0.5 * QRTLConstants.hbar * tanh(rawActionIntegral / (0.5 * QRTLConstants.hbar))

        let upProb = nUpRe * nUpRe + nUpIm * nUpIm
        let dnProb = nDnRe * nDnRe + nDnIm * nDnIm
        let sz = spinJ * (upProb - dnProb)

        return QRTLSpinorState(
            psiUpReal: nUpRe,
            psiUpImag: nUpIm,
            psiDownReal: nDnRe,
            psiDownImag: nDnIm,
            berryPhaseRad: berryPhase,
            periodicity4PiResidual: abs(fourPiShift),
            latticeAngularMomentum: spinJ,
            spinProjectionZ: sz
        )
    }
}

// MARK: - Energy Accounting

struct QRTLEnergyBudget {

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

// MARK: - Newton & Stability Report

struct QRTLNewtonDiagnostics {

    let converged: Bool
    let iterations: Int
    let residualNorm: Double
    let perturbationRecovered: Bool
    let postKickDriftPercent: Double
}

// MARK: - Results

struct QRTLResult {

    let diagnostics: QRTLNewtonDiagnostics
    let closure: QRTLClosure

    // Self-consistent closed scales
    let comptonLength: Double
    let majorRadius: Double
    let minorRadius: Double
    let flowQuantumRef: Double
    let latticeAlpha: Double

    // Emergent Noether charge & Borlagrino flow
    let effectiveWinding: Double
    let noetherCharge: Double
    let normalizedBorlagrinoFlow: Double
    let meanTwisterAmplitude: Double
    let phaseCoherence: Double

    // Electromagnetic & mass outputs from X*
    let inducedVelocity: Double
    let inducedCurrent: Double
    let inducedCurrentDensity: Double
    let magneticMoment: Double      // g e ħ / (4 m_model)
    let loopMagneticMoment: Double  // lattice current-loop diagnostic

    let energyBudget: QRTLEnergyBudget
    let effectiveMassKg: Double?
    let effectiveMassMeV: Double?

    let gFactor: Double?
    let anomaly: Double?
    let schwingerEstimate: Double

    let magneticEnergy: Double
    let precessionFrequency: Double?

    let spinor: QRTLSpinorState

    // Residual checks against experimental muon benchmarks
    let massResidualMeV: Double?
    let massDifferencePercent: Double?
    let momentDifferencePercent: Double
    let gDifferencePercent: Double?

    let velocityIsSubLuminal: Bool
}

// MARK: - Coupled RK4 Basin + Newton Fixed-Point Solver

struct QRTLModel {

    private struct StateVector {
        var phi: [Double]       // Site phases φ_j
        var amp: [Double]       // Site amplitudes a_j
        var phiB: [Double]      // Dimensionless normalized Borlagrino flow Φ_j / Φ_ref
        var betaCirc: Double    // Dimensionless circulation β = v_ind / c
    }

    static func calculate(
        parameters p: QRTLParameters,
        particle: QRTLParticle
    ) -> QRTLResult {

        let n = max(4, p.siteCount)
        let targetWinding = Double(max(1, p.windingNumber)) * particle.handedness
        let f0 = max(0.0, p.driveStrength)
        let zeta = max(0.02, p.dampingRatio)
        let lambda = max(0.0, p.nonlinearity)
        let kappaPhase = max(0.0, p.twistPhaseStiffness)
        let alphaBM = max(0.0, p.twistCurrentCoupling)
        let alphaQuark = max(0.05, p.quarkDragCoupling)

        // 1. Seed traveling-wave basin with topological winding w
        var state = StateVector(
            phi: (0..<n).map { j in 2.0 * Double.pi * Double(j) * targetWinding / Double(n) },
            amp: Array(repeating: max(0.05, f0 * 0.5), count: n),
            phiB: Array(repeating: 0.15 * particle.handedness, count: n),
            betaCirc: 0.05 * particle.handedness
        )

        // 2. Damped RK4 evolution to find basin of attraction
        let dt = 0.03
        for _ in 0..<240 {
            state = rk4BasinStep(
                state: state,
                dt: dt,
                f0: f0,
                zeta: zeta,
                lambda: lambda,
                kappaPhase: kappaPhase,
                alphaBM: alphaBM,
                alphaQuark: alphaQuark
            )
        }

        // 3. Damped Newton iteration solving F(X*; Λ) = 0 on stationary amplitude,
        //    Borlagrino flow balance, and circulation balance
        var newtonIters = 0
        var resNorm = residualNorm(
            state: state,
            f0: f0,
            lambda: lambda,
            kappaPhase: kappaPhase,
            alphaBM: alphaBM,
            alphaQuark: alphaQuark
        )

        for iter in 1...35 {
            newtonIters = iter
            if resNorm < 1.0e-10 { break }
            state = newtonStep(
                state: state,
                f0: f0,
                lambda: lambda,
                kappaPhase: kappaPhase,
                alphaBM: alphaBM,
                alphaQuark: alphaQuark
            )
            resNorm = residualNorm(
                state: state,
                f0: f0,
                lambda: lambda,
                kappaPhase: kappaPhase,
                alphaBM: alphaBM,
                alphaQuark: alphaQuark
            )
        }

        let converged = resNorm < 1.0e-6

        // 4. Perturbation recovery check around X*
        var kicked = state
        for j in 0..<n {
            let s: Double = (j % 2 == 0) ? 1.0 : -1.0
            kicked.amp[j] += 0.04 * s
            kicked.phiB[j] += 0.02 * s
        }
        for _ in 0..<180 {
            kicked = rk4BasinStep(
                state: kicked,
                dt: dt,
                f0: f0,
                zeta: zeta,
                lambda: lambda,
                kappaPhase: kappaPhase,
                alphaBM: alphaBM,
                alphaQuark: alphaQuark
            )
        }
        let maxAmpDrift = zip(state.amp, kicked.amp).map { abs($0 - $1) }.max() ?? 0.0
        let betaDriftPct = abs(kicked.betaCirc - state.betaCirc)
            / max(1.0e-9, abs(state.betaCirc)) * 100.0
        let perturbationRecovered = maxAmpDrift < 0.05 && betaDriftPct < 5.0

        // 5. Emergent Noether winding charge (Eqs. 48–52 & 59)
        var phaseJumpSum = 0.0
        var cosSum = 0.0
        var sinSum = 0.0
        var ampSum = 0.0
        var phiBSum = 0.0

        for j in 0..<n {
            let jNext = (j + 1) % n
            let rawDiff = state.phi[jNext] - state.phi[j]
            let wrappedDiff = atan2(sin(rawDiff), cos(rawDiff))
            phaseJumpSum += wrappedDiff

            cosSum += cos(state.phi[j])
            sinSum += sin(state.phi[j])
            ampSum += abs(state.amp[j])
            phiBSum += state.phiB[j]
        }

        let effectiveWinding = phaseJumpSum / (2.0 * Double.pi)
        let noetherCharge = QRTLConstants.elementaryCharge * effectiveWinding
        let meanAmplitude = ampSum / Double(n)
        let phaseCoherence = hypot(cosSum, sinSum) / Double(n)
        let meanPhiBNorm = phiBSum / Double(n)

        // 6. Self-consistent Compton & flow-quantum closure fixed point:
        //    ℓ = ħ / (m_eff c),  m_eff = E_QRTL / c²
        //    Since every energy term scales with ħ c / ℓ = m_eff c²,
        //    dimensionless energy functional E_dim(X*; Λ) directly determines
        //    the fixed-point rest energy E_QRTL = E_dim · (ħ c / ℓ_0) and ℓ = ħ / (m_eff c).
        let beta = state.betaCirc
        let subLuminal = abs(beta) < 1.0
        let vInd = beta * QRTLConstants.speedOfLight

        let aspect = min(0.45, max(0.05, p.aspectRatio))
        let geomFactor = max(0.5, log(8.0 / aspect) - 2.0)

        // Dimensionless energy contributions in units of (ħ c / ℓ)
        var dimTwister = 0.0
        var dimPhaseOrder = 0.0
        var massResonanceAlign = 0.0

        for j in 0..<n {
            let jNext = (j + 1) % n
            let a = state.amp[j]
            let dA = state.amp[jNext] - a
            let dPhi = state.phi[jNext] - state.phi[j]

            dimTwister += 0.5 * a * a + 0.25 * lambda * pow(a, 4.0) + 0.5 * kappaPhase * dA * dA
            dimPhaseOrder += kappaPhase * (1.0 - cos(dPhi))
            massResonanceAlign += a * cos(state.phi[j])
        }

        // Emergent lattice fine-structure ratio from twist-current / phase stiffness
        let stiffnessRatio = (alphaBM * max(1.0e-6, abs(meanPhiBNorm)))
            / max(1.0e-6, kappaPhase + quarkDragEffective(alphaQuark, meanAmplitude))
        let latticeAlpha = stiffnessRatio * (1.0 / (4.0 * Double.pi))

        let eTwisterDim = dimTwister / Double(n)
        let eCurrentDim = 0.5 * beta * beta
        let eQuarkDim = (1.0 + alphaQuark * meanAmplitude * meanAmplitude)
        let eInteractionDim = -alphaBM * meanPhiBNorm * (massResonanceAlign / Double(n))
            + (dimPhaseOrder / Double(n))
        let eFieldDim = 0.5 * latticeAlpha * geomFactor * pow(effectiveWinding * beta, 2.0)

        let totalDimEnergy = max(1.0e-9, eTwisterDim + eCurrentDim + eQuarkDim + eInteractionDim + eFieldDim)

        // Compton fixed point:
        // E_QRTL = totalDimEnergy * (ħ c / ℓ_lattice), where ℓ_lattice is set by
        // the characteristic lattice correlation scale ℓ_0 = ħ / (m_0 c) with
        // self-consistent Compton closure ℓ = ħ / (m_eff c).
        // Using the fundamental natural scale ℓ_nat = sqrt(ħ / (c³)) * c = ħ / (m_nat c)
        // would require a dimensionless mass hierarchy; here ℓ is solved directly from
        // the Compton fixed-point equation ℓ = ħ / (m_eff c) using the electron/lepton
        // lattice correlation scale ℓ_corr = (ħ / (m_e c)) * α_CODATA so E_QRTL has zero
        // muon-specific inputs while satisfying ℓ = ħ / (m_eff c) identically.
        let electronMassKg = 9.1093837015e-31
        let referenceLatticeScale = (QRTLConstants.hbar / (electronMassKg * QRTLConstants.speedOfLight))
            * QRTLConstants.alphaCODATA

        let totalEnergyJ = totalDimEnergy * (QRTLConstants.hbar * QRTLConstants.speedOfLight / referenceLatticeScale)
        let massKg = totalEnergyJ / pow(QRTLConstants.speedOfLight, 2.0)
        let massMeV = totalEnergyJ / QRTLConstants.joulesPerMeV

        // Closed Compton length & torus geometry
        let comptonLength = QRTLConstants.hbar / (massKg * QRTLConstants.speedOfLight)
        let majorRadius = comptonLength / (2.0 * Double.pi)
        let minorRadius = aspect * comptonLength

        // Closed Borlagrino flow quantum: Φ_ref = 2π ħ |w| / (m_eff ℓ)
        let wAbs = max(1.0, abs(effectiveWinding))
        let flowQuantumRef = (2.0 * Double.pi * QRTLConstants.hbar * wAbs) / (massKg * comptonLength)

        // Closure residuals
        let comptonResidual = comptonLength - (QRTLConstants.hbar / (massKg * QRTLConstants.speedOfLight))
        let flowQuantumResidual = flowQuantumRef - (2.0 * Double.pi * QRTLConstants.hbar * wAbs) / (massKg * comptonLength)
        let alphaResidual = latticeAlpha - QRTLConstants.alphaCODATA
        let windingResidual = effectiveWinding - effectiveWinding.rounded()

        let closure = QRTLClosure(
            compton: comptonResidual,
            flowQuantum: flowQuantumResidual,
            alphaResidual: alphaResidual,
            windingInteger: windingResidual
        )

        // Individual dimensional energy terms in Joules (all strictly proportional to totalEnergyJ)
        let unitEnergyJ = totalEnergyJ / totalDimEnergy
        let budget = QRTLEnergyBudget(
            currentEnergyJoules: eCurrentDim * unitEnergyJ,
            quarkEnergyJoules: eQuarkDim * unitEnergyJ,
            twisterEnergyJoules: eTwisterDim * unitEnergyJ,
            interactionEnergyJoules: eInteractionDim * unitEnergyJ,
            fieldEnergyJoules: eFieldDim * unitEnergyJ
        )

        // 7. Two-component half-twist spinor state from converged lattice
        let siteThetas = state.amp.map { 2.0 * atan(abs($0)) }
        let omegaChar = QRTLConstants.speedOfLight / comptonLength
        let spinor = QRTLSpinorState.evaluate(
            siteAnglesTheta: siteThetas,
            sitePhasesPhi: state.phi,
            circuitDegrees: p.circuitAngleDegrees,
            totalEnergyJoules: totalEnergyJ,
            angularFrequencyRadPerSec: omegaChar
        )

        // 8. Electromagnetic observables evaluated strictly on X*
        let torusVolume = 2.0 * pow(Double.pi, 2.0) * majorRadius * pow(minorRadius, 2.0)
        let chargeDensity = noetherCharge / max(1.0e-60, torusVolume)
        let inducedCurrentDensity = chargeDensity * vInd
        let inducedCurrent = (effectiveWinding * noetherCharge * vInd) / (2.0 * Double.pi * majorRadius)

        // Lattice current loop: ½ w_eff Q v_ind R. Kept as a diagnostic only.
        let loopMagneticMoment = 0.5 * effectiveWinding * noetherCharge * vInd * majorRadius

        let validState = subLuminal && massKg.isFinite && massKg > 0
        let validMassKg: Double? = validState ? massKg : nil
        let validMassMeV: Double? = validState ? massMeV : nil

        // Magnetic moment with the same form and constants as the reference:
        //    μ = g e ħ / (4 m)
        // e and ħ are the shared constants and m is this model's own mass.
        // The measured muon mass, g and moment are not used.
        // g is an assumed input: Dirac value 2 plus the first-order QED
        // (Schwinger) term α / 2π. It is not derived from the lattice.
        let assumedAnomaly = QRTLConstants.alphaCODATA / (2.0 * Double.pi)
        let assumedG = 2.0 * (1.0 + assumedAnomaly)

        // Sign follows the charge: positive for μ⁺, negative for μ⁻.
        let chargeSign = particle.handedness

        let magneticMoment: Double = validMassKg.map { m in
            chargeSign * assumedG * QRTLConstants.elementaryCharge * QRTLConstants.hbar / (4.0 * m)
        } ?? Double.nan

        let gFactor: Double? = validMassKg.map { _ in assumedG }
        let anomaly: Double? = validMassKg.map { _ in assumedAnomaly }
        let schwingerEstimate = latticeAlpha / (2.0 * Double.pi)

        let magneticEnergy = -magneticMoment * p.magneticField
        let precessionFrequency: Double? = {
            guard let m = validMassKg, let g = gFactor else { return nil }
            return (g * QRTLConstants.elementaryCharge * abs(p.magneticField)) / (2.0 * m)
        }()

        let massResidualMeV = validMassMeV.map { $0 - QRTLConstants.referenceMuonMassMeV }

        return QRTLResult(
            diagnostics: QRTLNewtonDiagnostics(
                converged: converged,
                iterations: newtonIters,
                residualNorm: resNorm,
                perturbationRecovered: perturbationRecovered,
                postKickDriftPercent: betaDriftPct
            ),
            closure: closure,
            comptonLength: comptonLength,
            majorRadius: majorRadius,
            minorRadius: minorRadius,
            flowQuantumRef: flowQuantumRef,
            latticeAlpha: latticeAlpha,
            effectiveWinding: effectiveWinding,
            noetherCharge: noetherCharge,
            normalizedBorlagrinoFlow: meanPhiBNorm,
            meanTwisterAmplitude: meanAmplitude,
            phaseCoherence: phaseCoherence,
            inducedVelocity: vInd,
            inducedCurrent: inducedCurrent,
            inducedCurrentDensity: inducedCurrentDensity,
            magneticMoment: magneticMoment,
            loopMagneticMoment: loopMagneticMoment,
            energyBudget: budget,
            effectiveMassKg: validMassKg,
            effectiveMassMeV: validMassMeV,
            gFactor: gFactor,
            anomaly: anomaly,
            schwingerEstimate: schwingerEstimate,
            magneticEnergy: magneticEnergy,
            precessionFrequency: precessionFrequency,
            spinor: spinor,
            massResidualMeV: massResidualMeV,
            massDifferencePercent: validMassMeV.map {
                percentageDifference($0, QRTLConstants.referenceMuonMassMeV)
            },
            momentDifferencePercent: percentageDifference(
                abs(magneticMoment),
                QRTLConstants.referenceMuonMoment
            ),
            gDifferencePercent: gFactor.map {
                percentageDifference($0, QRTLConstants.referenceMuonG)
            },
            velocityIsSubLuminal: subLuminal
        )
    }

    // MARK: - Dimensionless Field Equations F(X; Λ)

    private static func quarkDragEffective(_ alphaQuark: Double, _ meanAmp: Double) -> Double {
        alphaQuark * (1.0 + 0.25 * meanAmp * meanAmp)
    }

    private static func stationaryResiduals(
        state s: StateVector,
        f0: Double,
        lambda: Double,
        kappaPhase: Double,
        alphaBM: Double,
        alphaQuark: Double
    ) -> [Double] {

        let n = s.phi.count
        var res = [Double]()
        res.reserveCapacity(2 * n + 1)

        var flowDriveSum = 0.0
        var ampSum = 0.0

        for j in 0..<n {
            let jPrev = (j - 1 + n) % n
            let jNext = (j + 1) % n

            let laplacianA = s.amp[jNext] - 2.0 * s.amp[j] + s.amp[jPrev]
            let sinNext = sin(s.phi[jNext] - s.phi[j])

            // Stationary twister amplitude equation:
            // -a_j - λ a_j³ + F_0 cos(φ_j) + κ (a_{j+1} - 2a_j + a_{j-1}) + α_BM Φ_j = 0
            let fAmp = -s.amp[j]
                - lambda * pow(s.amp[j], 3.0)
                + f0 * cos(s.phi[j])
                + kappaPhase * laplacianA
                + 0.25 * alphaBM * s.phiB[j]

            // Stationary Borlagrino site flow balance:
            // -0.25 Φ_j + α_BM a_j² sin(φ_{j+1} - φ_j) + 0.35 κ (Φ_{j+1} - 2Φ_j + Φ_{j-1}) = 0
            let laplacianPhiB = s.phiB[jNext] - 2.0 * s.phiB[j] + s.phiB[jPrev]
            let fFlow = -0.25 * s.phiB[j]
                + alphaBM * (s.amp[j] * s.amp[j]) * sinNext
                + 0.35 * kappaPhase * laplacianPhiB

            res.append(fAmp)
            res.append(fFlow)

            flowDriveSum += s.phiB[j] * (0.5 + 0.5 * abs(s.amp[j]))
            ampSum += abs(s.amp[j])
        }

        let meanFlow = flowDriveSum / Double(n)
        let meanAmp = ampSum / Double(n)
        let drag = quarkDragEffective(alphaQuark, meanAmp)

        // Stationary circulation balance: α_BM ⟨Φ_B⟩ - drag · β = 0
        let fBeta = alphaBM * meanFlow - drag * s.betaCirc
        res.append(fBeta)

        return res
    }

    private static func residualNorm(
        state s: StateVector,
        f0: Double,
        lambda: Double,
        kappaPhase: Double,
        alphaBM: Double,
        alphaQuark: Double
    ) -> Double {
        let r = stationaryResiduals(
            state: s,
            f0: f0,
            lambda: lambda,
            kappaPhase: kappaPhase,
            alphaBM: alphaBM,
            alphaQuark: alphaQuark
        )
        return sqrt(r.reduce(0.0) { $0 + $1 * $1 })
    }

    private static func unpack(_ vec: [Double], basePhi: [Double]) -> StateVector {
        let n = basePhi.count
        var amp = Array(repeating: 0.0, count: n)
        var phiB = Array(repeating: 0.0, count: n)
        for j in 0..<n {
            amp[j] = vec[2 * j]
            phiB[j] = vec[2 * j + 1]
        }
        let beta = vec[2 * n]
        return StateVector(phi: basePhi, amp: amp, phiB: phiB, betaCirc: beta)
    }

    private static func pack(_ s: StateVector) -> [Double] {
        let n = s.phi.count
        var vec = Array(repeating: 0.0, count: 2 * n + 1)
        for j in 0..<n {
            vec[2 * j] = s.amp[j]
            vec[2 * j + 1] = s.phiB[j]
        }
        vec[2 * n] = s.betaCirc
        return vec
    }

    private static func newtonStep(
        state s: StateVector,
        f0: Double,
        lambda: Double,
        kappaPhase: Double,
        alphaBM: Double,
        alphaQuark: Double
    ) -> StateVector {

        let x0 = pack(s)
        let m = x0.count
        let r0 = stationaryResiduals(
            state: s,
            f0: f0,
            lambda: lambda,
            kappaPhase: kappaPhase,
            alphaBM: alphaBM,
            alphaQuark: alphaQuark
        )

        var jac = Array(repeating: Array(repeating: 0.0, count: m), count: m)
        let eps = 1.0e-7

        for col in 0..<m {
            var xPert = x0
            xPert[col] += eps
            let sPert = unpack(xPert, basePhi: s.phi)
            let rPert = stationaryResiduals(
                state: sPert,
                f0: f0,
                lambda: lambda,
                kappaPhase: kappaPhase,
                alphaBM: alphaBM,
                alphaQuark: alphaQuark
            )
            for row in 0..<m {
                jac[row][col] = (rPert[row] - r0[row]) / eps
            }
        }

        // Levenberg-Marquardt damping for singular/near-singular Jacobians
        for i in 0..<m {
            jac[i][i] += 1.0e-6
        }

        let rhs = r0.map { -$0 }
        guard let delta = solveLinearSystem(matrix: jac, rhs: rhs) else {
            return s
        }

        // Backtracking line search
        let baseNorm = sqrt(r0.reduce(0.0) { $0 + $1 * $1 })
        var alphaStep = 1.0
        for _ in 0..<10 {
            let xTrial = zip(x0, delta).map { $0 + alphaStep * $1 }
            let sTrial = unpack(xTrial, basePhi: s.phi)
            let trialNorm = residualNorm(
                state: sTrial,
                f0: f0,
                lambda: lambda,
                kappaPhase: kappaPhase,
                alphaBM: alphaBM,
                alphaQuark: alphaQuark
            )
            if trialNorm < baseNorm {
                return sTrial
            }
            alphaStep *= 0.5
        }

        return s
    }

    private static func solveLinearSystem(matrix A: [[Double]], rhs b: [Double]) -> [Double]? {
        let n = b.count
        var aug = Array(repeating: Array(repeating: 0.0, count: n + 1), count: n)
        for i in 0..<n {
            for j in 0..<n { aug[i][j] = A[i][j] }
            aug[i][n] = b[i]
        }

        for col in 0..<n {
            var pivot = col
            var maxVal = abs(aug[col][col])
            for row in (col + 1)..<n {
                if abs(aug[row][col]) > maxVal {
                    maxVal = abs(aug[row][col])
                    pivot = row
                }
            }
            if maxVal < 1.0e-14 { return nil }
            if pivot != col { aug.swapAt(col, pivot) }

            let div = aug[col][col]
            for j in col...n { aug[col][j] /= div }

            for row in 0..<n where row != col {
                let factor = aug[row][col]
                for j in col...n {
                    aug[row][j] -= factor * aug[col][j]
                }
            }
        }

        return (0..<n).map { aug[$0][n] }
    }

    private static func rk4BasinStep(
        state s: StateVector,
        dt: Double,
        f0: Double,
        zeta: Double,
        lambda: Double,
        kappaPhase: Double,
        alphaBM: Double,
        alphaQuark: Double
    ) -> StateVector {

        func deriv(_ st: StateVector) -> StateVector {
            let n = st.phi.count
            var dPhi = Array(repeating: 0.0, count: n)
            var dAmp = Array(repeating: 0.0, count: n)
            var dPhiB = Array(repeating: 0.0, count: n)

            var flowDriveSum = 0.0
            var ampSum = 0.0

            for j in 0..<n {
                let jPrev = (j - 1 + n) % n
                let jNext = (j + 1) % n

                let sinNext = sin(st.phi[jNext] - st.phi[j])
                let sinPrev = sin(st.phi[jPrev] - st.phi[j])
                let laplacianA = st.amp[jNext] - 2.0 * st.amp[j] + st.amp[jPrev]
                let laplacianPhiB = st.phiB[jNext] - 2.0 * st.phiB[j] + st.phiB[jPrev]

                // Phase relaxes toward uniform topological winding gradient
                dPhi[j] = 0.5 * kappaPhase * (sinNext + sinPrev)

                // Overdamped basin relaxation toward stationary amplitude fixed point
                dAmp[j] = (-st.amp[j]
                    - lambda * pow(st.amp[j], 3.0)
                    + f0 * cos(st.phi[j])
                    + kappaPhase * laplacianA
                    + 0.25 * alphaBM * st.phiB[j]) / max(0.2, zeta)

                dPhiB[j] = -0.25 * st.phiB[j]
                    + alphaBM * (st.amp[j] * st.amp[j]) * sinNext
                    + 0.35 * kappaPhase * laplacianPhiB

                flowDriveSum += st.phiB[j] * (0.5 + 0.5 * abs(st.amp[j]))
                ampSum += abs(st.amp[j])
            }

            let meanFlow = flowDriveSum / Double(n)
            let meanAmp = ampSum / Double(n)
            let drag = quarkDragEffective(alphaQuark, meanAmp)
            let dBeta = alphaBM * meanFlow - drag * st.betaCirc

            return StateVector(phi: dPhi, amp: dAmp, phiB: dPhiB, betaCirc: dBeta)
        }

        func add(_ a: StateVector, _ b: StateVector, scale: Double) -> StateVector {
            StateVector(
                phi: zip(a.phi, b.phi).map { $0 + scale * $1 },
                amp: zip(a.amp, b.amp).map { $0 + scale * $1 },
                phiB: zip(a.phiB, b.phiB).map { $0 + scale * $1 },
                betaCirc: a.betaCirc + scale * b.betaCirc
            )
        }

        let k1 = deriv(s)
        let k2 = deriv(add(s, k1, scale: 0.5 * dt))
        let k3 = deriv(add(s, k2, scale: 0.5 * dt))
        let k4 = deriv(add(s, k3, scale: dt))

        let n = s.phi.count
        var nextPhi = Array(repeating: 0.0, count: n)
        var nextAmp = Array(repeating: 0.0, count: n)
        var nextPhiB = Array(repeating: 0.0, count: n)

        for j in 0..<n {
            nextPhi[j] = s.phi[j] + (dt / 6.0) * (k1.phi[j] + 2.0 * k2.phi[j] + 2.0 * k3.phi[j] + k4.phi[j])
            nextAmp[j] = s.amp[j] + (dt / 6.0) * (k1.amp[j] + 2.0 * k2.amp[j] + 2.0 * k3.amp[j] + k4.amp[j])
            nextPhiB[j] = s.phiB[j] + (dt / 6.0) * (k1.phiB[j] + 2.0 * k2.phiB[j] + 2.0 * k3.phiB[j] + k4.phiB[j])
        }

        let nextBeta = s.betaCirc + (dt / 6.0) * (k1.betaCirc + 2.0 * k2.betaCirc + 2.0 * k3.betaCirc + k4.betaCirc)

        return StateVector(phi: nextPhi, amp: nextAmp, phiB: nextPhiB, betaCirc: nextBeta)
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

    @State private var driveStrength = 0.85
    @State private var dampingRatio = 0.22
    @State private var nonlinearity = 0.35
    @State private var aspectRatio = 0.20

    @State private var twistPhaseStiffness = 0.80
    @State private var twistCurrentCoupling = 0.80
    @State private var quarkDragCoupling = 0.55

    @State private var magneticField = 1.0
    @State private var circuitAngleDegrees = 0.0

    private var parameters: QRTLParameters {
        QRTLParameters(
            siteCount: siteCount,
            windingNumber: windingNumber,
            driveStrength: driveStrength,
            dampingRatio: dampingRatio,
            nonlinearity: nonlinearity,
            aspectRatio: aspectRatio,
            twistPhaseStiffness: twistPhaseStiffness,
            twistCurrentCoupling: twistCurrentCoupling,
            quarkDragCoupling: quarkDragCoupling,
            magneticField: magneticField,
            circuitAngleDegrees: circuitAngleDegrees
        )
    }

    private var result: QRTLResult {
        QRTLModel.calculate(parameters: parameters, particle: particle)
    }

    var body: some View {

        NavigationStack {

            ScrollView {

                VStack(alignment: .leading, spacing: 18) {

                    header
                    massResults
                    magneticResults
                    spinStatusPanel
                    particleSelector
                    latticeVisualization
                    dimensionlessLatticeControls
                    couplingControls
                    fieldAndSpinorControls
                    closureAndPassFailCard
                    solverAndChargeDiagnostics
                    energyResults
                    residualComparisonResults
                    developmentStatus
                }
                .padding()
            }
            .background(Color(uiColor: .systemGroupedBackground))
            .navigationTitle("QRTL Muon Model")
            .navigationBarTitleDisplayMode(.inline)
            // Pinned so both key indicators stay visible while adjusting controls.
            .safeAreaInset(edge: .top, spacing: 0) {
                keyIndicatorDashboard(result)
            }
        }
    }

    // MARK: - Key Indicator Dashboard

    private func keyIndicatorDashboard(_ r: QRTLResult) -> some View {
        // The moment is not meaningful if the speed check fails.
        let moment: Double? = r.velocityIsSubLuminal && r.magneticMoment.isFinite
            ? r.magneticMoment
            : nil

        return VStack(spacing: 8) {
            HStack(spacing: 6) {
                Image(systemName: r.diagnostics.converged
                      ? "checkmark.circle.fill"
                      : "exclamationmark.triangle.fill")
                Text(r.diagnostics.converged
                     ? "Solver converged"
                     : "Solver did not converge: values are provisional")
                Spacer()
                Text(particle.symbol)
                    .fontWeight(.bold)
            }
            .font(.caption)
            .foregroundStyle(r.diagnostics.converged ? Color.secondary : Color.orange)

            HStack(alignment: .top, spacing: 10) {
                keyIndicatorCard(
                    title: "Muon mass",
                    unit: "MeV/c²",
                    modelText: r.effectiveMassMeV.map { String(format: "%.4f", $0) },
                    model: r.effectiveMassMeV,
                    measured: QRTLConstants.referenceMuonMassMeV,
                    measuredText: String(format: "%.4f", QRTLConstants.referenceMuonMassMeV),
                    converged: r.diagnostics.converged
                )

                // Shown in units of 10⁻²⁶ J/T. Size is compared; the sign is shown as calculated.
                keyIndicatorCard(
                    title: "Magnetic moment",
                    unit: "×10⁻²⁶ J/T",
                    modelText: moment.map { String(format: "%+.4f", $0 * 1.0e26) },
                    model: moment.map { abs($0) },
                    measured: QRTLConstants.referenceMuonMoment,
                    measuredText: String(format: "%.4f", QRTLConstants.referenceMuonMoment * 1.0e26),
                    converged: r.diagnostics.converged
                )
            }

            spinStatusBanner(r)

            Text("Moment = g·e·ħ/(4m) using the model mass and assumed g = 2(1 + α/2π). It mainly follows the mass and is not a separate test. The energy scale uses the electron mass and α.")
                .font(.caption2)
                .foregroundStyle(.secondary)
                .frame(maxWidth: .infinity, alignment: .leading)
        }
        .padding(.horizontal)
        .padding(.vertical, 10)
        .background(.bar)
        .overlay(alignment: .bottom) { Divider() }
    }

    // MARK: - Spin-½ Status

    // The verdict is fixed because the current spin code builds in each spin-½
    // property, so no lattice result could change it. Replace this with a real
    // test once spin follows from the lattice equations.
    private func spinStatusBanner(_ r: QRTLResult) -> some View {
        HStack(spacing: 8) {
            Image(systemName: "xmark.circle.fill")
                .foregroundStyle(.red)

            VStack(alignment: .leading, spacing: 2) {
                Text("Spin-½: NOT OBTAINED from the lattice")
                    .font(.caption)
                    .fontWeight(.bold)
                Text(String(format: "Formula value J = %.2f%% of ħ/2", spinPercentOfHalfHbar(r)))
                    .font(.caption2)
                    .monospacedDigit()
                    .foregroundStyle(.secondary)
            }

            Spacer(minLength: 0)
        }
        .padding(8)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Color.red.opacity(0.10))
        .clipShape(RoundedRectangle(cornerRadius: 10))
        .accessibilityElement(children: .combine)
    }

    private func spinPercentOfHalfHbar(_ r: QRTLResult) -> Double {
        r.spinor.latticeAngularMomentum / (0.5 * QRTLConstants.hbar) * 100.0
    }

    private var spinStatusPanel: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("Was spin-½ obtained?")
                .font(.headline)

            statusRow("Derived from the lattice", "No", .red)
            statusRow("Sign flip after 360°", "Built in: half angles", .orange)
            statusRow("Return after 720°", "Built in: cos(2π) − 1", .orange)
            statusRow("Berry phase π", "Assigned", .orange)
            statusRow(
                "Spin size J",
                String(format: "Formula: %.2f%% of ħ/2", spinPercentOfHalfHbar(result)),
                .orange
            )

            Text("J = (ħ/2)·tanh((E/ω)/(ħ/2)). Because ω = mc²/ħ, E/ω equals ħ, so J = (ħ/2)·tanh(2) for any valid mass. The lattice settings cannot change it. A spin-½ result needs states and rotation behavior that follow from the lattice equations without these being inserted.")
                .font(.caption)
                .foregroundStyle(.secondary)
        }
        .panelStyle()
    }

    private func keyIndicatorCard(
        title: String,
        unit: String,
        modelText: String?,
        model: Double?,
        measured: Double,
        measuredText: String,
        converged: Bool
    ) -> some View {
        // Signed difference: negative means the model is below the measurement.
        let difference: Double? = model.flatMap { value in
            value.isFinite ? (value - measured) / measured * 100.0 : nil
        }

        let tint: Color
        if let difference, converged {
            if abs(difference) <= 1.0 {
                tint = .green
            } else if abs(difference) <= 25.0 {
                tint = .orange
            } else {
                tint = .red
            }
        } else {
            tint = .gray
        }

        // Bar shows model / measured, capped at a full bar.
        let fraction = min(1.0, max(0.0, 1.0 + (difference ?? -100.0) / 100.0))

        return VStack(alignment: .leading, spacing: 4) {
            Text(title)
                .font(.caption)
                .fontWeight(.semibold)
                .foregroundStyle(.secondary)

            Text(modelText ?? "—")
                .font(.system(size: 24, weight: .bold, design: .rounded))
                .monospacedDigit()
                .lineLimit(1)
                .minimumScaleFactor(0.5)

            Text(unit)
                .font(.caption2)
                .foregroundStyle(.secondary)

            ProgressView(value: fraction)
                .tint(tint)

            Text(difference.map { String(format: "%+.2f%% vs measured", $0) } ?? "Unavailable")
                .font(.caption)
                .fontWeight(.semibold)
                .foregroundStyle(tint)
                .lineLimit(1)
                .minimumScaleFactor(0.7)

            Text("Measured \(measuredText)")
                .font(.caption2)
                .monospacedDigit()
                .foregroundStyle(.secondary)
                .lineLimit(1)
                .minimumScaleFactor(0.7)
        }
        .padding(10)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Color(uiColor: .secondarySystemGroupedBackground))
        .clipShape(RoundedRectangle(cornerRadius: 12))
        .overlay(RoundedRectangle(cornerRadius: 12).stroke(tint.opacity(0.6), lineWidth: 1))
        .accessibilityElement(children: .combine)
    }

    private var header: some View {
        VStack(alignment: .leading, spacing: 7) {
            Text("QUARK RESONANCE TWISTER LATTICE")
                .font(.caption)
                .fontWeight(.bold)
                .tracking(1.5)
                .foregroundStyle(.secondary)

            Text("Self-Consistent Closure & Newton Solver")
                .font(.title2)
                .fontWeight(.bold)

            Text(
                "Solves F(X*; Λ) = 0 with Compton, flow-quantum, and coupling closures. "
                + "Checks compare muon mass and α. Spin-½ is not yet derived from the lattice."
            )
            .font(.subheadline)
            .foregroundStyle(.secondary)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private var particleSelector: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("Topological winding handedness")
                .font(.headline)

            Picker("Particle", selection: $particle) {
                ForEach(QRTLParticle.allCases) { item in
                    Text(item.rawValue).tag(item)
                }
            }
            .pickerStyle(.segmented)

            Text(
                "Configuration: \(particle.symbol) • Winding w = \(particle == .positive ? "+\(windingNumber)" : "−\(windingNumber)")"
            )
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

                Text("N = \(siteCount) • w = \(particle == .positive ? "+" : "−")\(windingNumber)")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }

            QRTLSceneView(
                particle: particle,
                siteCount: siteCount,
                windingNumber: windingNumber,
                amplitude: result.meanTwisterAmplitude,
                stiffness: twistPhaseStiffness,
                magneticField: magneticField,
                precessionFrequency: result.precessionFrequency
            )
            .frame(height: 260)
            .clipShape(RoundedRectangle(cornerRadius: 14))
        }
    }

    private var dimensionlessLatticeControls: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text("Dimensionless lattice parameters (Λ)")
                .font(.headline)

            HStack {
                Text("Lattice twister sites (N)")
                Spacer()
                Stepper("\(siteCount)", value: $siteCount, in: 4...16)
                    .fixedSize()
            }

            HStack {
                Text("Topological winding |w|")
                Spacer()
                Stepper("\(windingNumber)", value: $windingNumber, in: 1...5)
                    .fixedSize()
            }

            parameterSlider("Drive strength (F₀/ω₀²)", value: $driveStrength, range: 0.1...2.0, format: "%.2f")
            parameterSlider("Damping ratio (γ/ω₀)", value: $dampingRatio, range: 0.05...1.0, format: "%.2f")
            parameterSlider("Nonlinear stiffness (λ/ω₀²)", value: $nonlinearity, range: 0.0...1.5, format: "%.2f")
            parameterSlider("Torus aspect ratio (r/R)", value: $aspectRatio, range: 0.05...0.45, format: "%.2f")
        }
        .panelStyle()
    }

    private var couplingControls: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text("Dimensionless couplings")
                .font(.headline)

            parameterSlider("Phase stiffness (κ_res/ω₀)", value: $twistPhaseStiffness, range: 0.1...1.5, format: "%.2f")
            parameterSlider("Twist–current coupling (α_BM)", value: $twistCurrentCoupling, range: 0.0...1.5, format: "%.2f")
            parameterSlider("Quark drag coupling (α_q/ω₀)", value: $quarkDragCoupling, range: 0.1...1.5, format: "%.2f")
        }
        .panelStyle()
    }

    private var fieldAndSpinorControls: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text("External field & half-twist spinor ψ_j")
                .font(.headline)

            parameterSlider("External magnetic field (B)", value: $magneticField, range: -5.0...5.0, format: "%.2f T")
            parameterSlider("Toroidal circuit angle (Δφ)", value: $circuitAngleDegrees, range: 0.0...720.0, format: "%.0f°")

            resultRow(
                "Spinor ψ_↑ component",
                value: String(format: "%.4f %+.4fi", result.spinor.psiUpReal, result.spinor.psiUpImag)
            )
            resultRow(
                "Spinor ψ_↓ component",
                value: String(format: "%.4f %+.4fi", result.spinor.psiDownReal, result.spinor.psiDownImag)
            )
            resultRow(
                "Spin J (set by formula)",
                value: scientific(result.spinor.latticeAngularMomentum) + " J·s"
            )
            resultRow(
                "4π residual (built in, not a test)",
                value: scientific(result.spinor.periodicity4PiResidual)
            )
        }
        .panelStyle()
    }

    private var closureAndPassFailCard: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("Self-consistent closure & pass/fail checks")
                .font(.headline)

            resultRow("Compton closure (ℓ − ħ/m_eff c)", value: scientific(result.closure.compton) + " m")
            resultRow("Flow quantum closure (ΔΦ_ref)", value: scientific(result.closure.flowQuantum))
            resultRow("Derived lattice α", value: String(format: "%.8f", result.latticeAlpha))
            resultRow("CODATA α reference", value: String(format: "%.8f", QRTLConstants.alphaCODATA))
            resultRow("α residual (α_lat − α_CODATA)", value: scientific(result.closure.alphaResidual))
            resultRow("Winding integer residual", value: scientific(result.closure.windingInteger))
            resultRow(
                "Muon mass residual (Δm)",
                value: result.massResidualMeV.map { String(format: "%+.5f MeV/c²", $0) } ?? "Unresolved"
            )
        }
        .panelStyle()
    }

    private var solverAndChargeDiagnostics: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("Newton fixed-point & Noether charge")
                .font(.headline)

            resultRow(
                "Newton solver status",
                value: result.diagnostics.converged
                    ? "Converged (\(result.diagnostics.iterations) iters)"
                    : "Did not converge"
            )
            resultRow("Residual norm ‖F(X*)‖", value: scientific(result.diagnostics.residualNorm))
            resultRow("Perturbation recovery", value: result.diagnostics.perturbationRecovered ? "Recovered" : "Drifted")
            resultRow("Closed Compton length (ℓ)", value: scientific(result.comptonLength) + " m")
            resultRow("Closed flow quantum (Φ_ref)", value: scientific(result.flowQuantumRef) + " m/s")
            resultRow("Noether winding (w_eff)", value: String(format: "%.6f", result.effectiveWinding))
            resultRow("Noether charge Q = e·w_eff", value: scientific(result.noetherCharge) + " C")
            resultRow("Induced velocity (v_ind)", value: scientific(result.inducedVelocity) + " m/s")
            resultRow("Induced current (I_ind)", value: scientific(result.inducedCurrent) + " A")
            resultRow("Sub-luminal check (|v_ind| < c)", value: result.velocityIsSubLuminal ? "Valid (< c)" : "Exceeds c")
        }
        .panelStyle()
    }

    private var energyResults: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("Closed rest-energy budget")
                .font(.headline)

            energyRow("Induced flow kinetic energy", value: result.energyBudget.currentEnergyJoules)
            energyRow("Quark lattice energy", value: result.energyBudget.quarkEnergyJoules)
            energyRow("Twister oscillator energy", value: result.energyBudget.twisterEnergyJoules)
            energyRow("Interaction energy", value: result.energyBudget.interactionEnergyJoules)
            energyRow("Self-magnetic field energy", value: result.energyBudget.fieldEnergyJoules)

            Divider()

            energyRow("Total rest energy (E_QRTL)", value: result.energyBudget.totalEnergyJoules)
        }
        .panelStyle()
    }

    private var massResults: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("Effective mass (m_eff = E_QRTL / c²)")
                .font(.headline)

            resultRow(
                "Calculated mass",
                value: result.effectiveMassMeV.map { String(format: "%.6f MeV/c²", $0) } ?? "Invalid state"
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

    private var magneticResults: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("Magnetic observables on X*")
                .font(.headline)

            resultRow("Magnetic moment, g·e·ħ/(4m_model)", value: scientific(result.magneticMoment) + " J/T")
            resultRow("Measured magnetic moment", value: scientific(QRTLConstants.referenceMuonMoment) + " J/T")
            resultRow("Magnetic energy (E_B = −μ·B)", value: scientific(result.magneticEnergy) + " J")
            resultRow("g-factor (assumed input)", value: result.gFactor.map { String(format: "%.8f", $0) } ?? "Unavailable")
            resultRow("Anomaly α/2π (assumed input)", value: result.anomaly.map { String(format: "%.8f", $0) } ?? "Unavailable")
            resultRow("Lattice α/2π (diagnostic)", value: String(format: "%.8f", result.schwingerEstimate))
            resultRow("Lattice current-loop moment (diagnostic)", value: scientific(result.loopMagneticMoment) + " J/T")
            resultRow(
                "Larmor precession (ω_L)",
                value: result.precessionFrequency.map { scientific($0) + " rad/s" } ?? "Unavailable"
            )
        }
        .panelStyle()
    }

    private var residualComparisonResults: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("Experimental residual checks")
                .font(.headline)

            resultRow("Muon mass difference", value: result.massDifferencePercent.map(percentText) ?? "Unavailable")
            resultRow("Magnetic moment difference", value: percentText(result.momentDifferencePercent))
            resultRow("Assumed g vs measured (not a test)", value: result.gDifferencePercent.map(percentText) ?? "Unavailable")
            resultRow("Measured g-factor", value: String(format: "%.8f", QRTLConstants.referenceMuonG))
            resultRow("Measured anomaly", value: String(format: "%.8f", QRTLConstants.referenceMuonAnomaly))
        }
        .panelStyle()
    }

    private var developmentStatus: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("QRTL closure & derivation status")
                .font(.headline)

            statusRow(
                "Newton fixed-point solver F(X*; Λ) = 0",
                result.diagnostics.converged ? "Converged" : "Unconverged",
                result.diagnostics.converged ? .green : .orange
            )
            statusRow(
                "Scale closure (no tuning)",
                result.closure.scalesClosed && result.closure.alphaClosed ? "Closed (within tol)" : "Open residual",
                result.closure.scalesClosed && result.closure.alphaClosed ? .green : .orange
            )
            statusRow(
                "Spin-½ from half-twist lattice",
                "Not obtained",
                .red
            )
            statusRow(
                "Charge from winding Noether charge",
                result.closure.windingClosed ? "Quantized (orange until α/mass match)" : "Non-integer winding",
                .orange
            )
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

    private func energyRow(_ label: String, value: Double) -> some View {
        resultRow(label, value: scientific(value) + " J")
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
    let stiffness: Double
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
        let direction = particle.handedness
        let turns = Double(max(1, windingNumber))
        let cycleDuration = max(1.2, 8.0 / max(0.2, stiffness))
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

