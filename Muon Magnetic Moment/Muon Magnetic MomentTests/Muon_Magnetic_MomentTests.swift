import XCTest
@testable import Muon_Magnetic_Moment

final class QRTLMuonMassAndMagneticPotentialTests: XCTestCase {

    private let referenceMuonMassMeV = 105.6583755
    private let referenceMuonMomentJPerT = 4.4904483e-26
    private let elementaryChargeC = 1.602176634e-19
    private let hbarJs = 1.054571817e-34
    private let speedOfLightMpS = 299792458.0
    private let joulesPerMeV = 1.602176634e-13

    private func assertRelativelyEqual(
        _ a: Double, _ b: Double, tolerance: Double,
        file: StaticString = #filePath, line: UInt = #line
    ) {
        let denom = max(abs(b), 1.0e-100)
        let relError = abs(a - b) / denom
        XCTAssertLessThanOrEqual(
            relError, tolerance,
            "Expected \(a) ≈ \(b) within relative tolerance \(tolerance) (got \(relError))",
            file: file, line: line
        )
    }

    func testPositiveMuonMassAndMagneticPotential() throws {
        var params = QRTLParameters()
        params.magneticField = 2.5

        let result = QRTLModel.calculate(parameters: params, particle: .positive)

        XCTAssertTrue(result.diagnostics.converged, "Newton solver should converge")
        XCTAssertTrue(result.velocityIsSubLuminal, "Induced velocity must be sub-luminal")

        let modelMassMeV = try XCTUnwrap(result.effectiveMassMeV)
        let modelMassKg = try XCTUnwrap(result.effectiveMassKg)
        let massResidualMeV = try XCTUnwrap(result.massResidualMeV)
        let massDiffPct = try XCTUnwrap(result.massDifferencePercent)

        XCTAssertTrue(modelMassMeV.isFinite && modelMassMeV > 0)

        let expectedKg = (modelMassMeV * joulesPerMeV) / (speedOfLightMpS * speedOfLightMpS)
        assertRelativelyEqual(modelMassKg, expectedKg, tolerance: 1.0e-12)

        assertRelativelyEqual(massResidualMeV, modelMassMeV - referenceMuonMassMeV, tolerance: 1.0e-9)
        assertRelativelyEqual(
            massDiffPct,
            abs(modelMassMeV - referenceMuonMassMeV) / referenceMuonMassMeV * 100.0,
            tolerance: 1.0e-9
        )

        let gFactor = try XCTUnwrap(result.gFactor)
        let expectedMoment = gFactor * elementaryChargeC * hbarJs / (4.0 * modelMassKg)

        XCTAssertGreaterThan(result.magneticMoment, 0.0)
        assertRelativelyEqual(result.magneticMoment, expectedMoment, tolerance: 1.0e-12)
        XCTAssertGreaterThan(referenceMuonMomentJPerT, 0.0)

        let expectedEnergy = -result.magneticMoment * params.magneticField
        assertRelativelyEqual(result.magneticEnergy, expectedEnergy, tolerance: 1.0e-12)
        XCTAssertLessThan(result.magneticEnergy, 0.0)
    }

    func testNegativeMuonSignFlipAndMagneticPotentialScaling() throws {
        let fieldA = 1.5
        let fieldB = -3.0

        var paramsA = QRTLParameters()
        paramsA.magneticField = fieldA
        var paramsB = QRTLParameters()
        paramsB.magneticField = fieldB

        let posResult = QRTLModel.calculate(parameters: paramsA, particle: .positive)
        let negResultA = QRTLModel.calculate(parameters: paramsA, particle: .negative)
        let negResultB = QRTLModel.calculate(parameters: paramsB, particle: .negative)

        let posMassMeV = try XCTUnwrap(posResult.effectiveMassMeV)
        let negMassMeVA = try XCTUnwrap(negResultA.effectiveMassMeV)

        assertRelativelyEqual(negMassMeVA, posMassMeV, tolerance: 1.0e-9)
        assertRelativelyEqual(negResultA.magneticMoment, -posResult.magneticMoment, tolerance: 1.0e-12)

        assertRelativelyEqual(negResultA.magneticEnergy, -negResultA.magneticMoment * fieldA, tolerance: 1.0e-12)
        assertRelativelyEqual(negResultB.magneticEnergy, -negResultB.magneticMoment * fieldB, tolerance: 1.0e-12)
        assertRelativelyEqual(
            negResultB.magneticEnergy / negResultA.magneticEnergy,
            fieldB / fieldA,
            tolerance: 1.0e-12
        )
    }
}
