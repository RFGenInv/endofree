import Foundation

/// Air the ball has to fly through. Density is the only thing the trajectory
/// integrator actually needs, but it swings carry by 20+ feet between a cold
/// sea-level cage and a warm afternoon in Denver, so it is worth getting right.
struct Atmosphere: Codable, Hashable {
    /// Field elevation, feet above sea level.
    var altitudeFeet: Double = 0
    /// Air temperature, °F.
    var temperatureF: Double = 70
    /// Relative humidity, percent. Humid air is *less* dense than dry air,
    /// because water vapour is lighter than the nitrogen it displaces.
    var relativeHumidity: Double = 50

    static let standard = Atmosphere()

    /// Air density, kg/m³, via the barometric formula plus a vapour-pressure
    /// correction. Dry and moist partial pressures are summed separately
    /// because they have different specific gas constants.
    var densityKgPerM3: Double {
        let altitudeM = altitudeFeet * 0.3048
        let tempC = (temperatureF - 32) * 5.0 / 9.0
        let tempK = tempC + 273.15

        // Pressure at altitude, Pa (ISA troposphere).
        let seaLevelPa = 101_325.0
        let pressurePa = seaLevelPa * pow(1 - 2.25577e-5 * altitudeM, 5.25588)

        // Saturation vapour pressure (Tetens), hPa -> Pa.
        let satHPa = 6.1078 * pow(10, 7.5 * tempC / (tempC + 237.3))
        let vapourPa = max(0, min(100, relativeHumidity)) / 100 * satHPa * 100
        let dryPa = max(0, pressurePa - vapourPa)

        let rDry = 287.058, rVapour = 461.495
        return dryPa / (rDry * tempK) + vapourPa / (rVapour * tempK)
    }

    /// Density relative to a standard 70°F sea-level day. Handy for showing the
    /// user *why* the same swing carried further today.
    var densityRatio: Double { densityKgPerM3 / Atmosphere.standard.densityKgPerM3 }
}
