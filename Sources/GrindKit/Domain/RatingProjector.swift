import Foundation

public struct RatingProjection: Sendable, Equatable {
    public let slope: Double          // rating gained per contest
    public let rSquared: Double
    public let currentRating: Double
    public let nextThreshold: Int     // 1900 / 2100 / 2400
    /// Contests to reach `nextThreshold`, or nil if the trend is flat/negative.
    public let contestsToThreshold: Int?
}

/// The projector refuses to invent confidence (§8.4).
public enum RatingSignal: Sendable, Equatable {
    case projection(RatingProjection)
    case notEnoughSignal(reason: String)
}

/// Fits a simple linear regression over recent contests and reports an honest
/// ETA to the next milestone — or declines when the data is too thin/noisy.
public struct RatingProjector: Sendable {
    public var thresholds: [Int]
    public var window: Int
    public var minContests: Int
    public var minRSquared: Double

    public init(
        thresholds: [Int] = [1900, 2100, 2400],
        window: Int = 10,
        minContests: Int = 6,
        minRSquared: Double = 0.3
    ) {
        self.thresholds = thresholds
        self.window = window
        self.minContests = minContests
        self.minRSquared = minRSquared
    }

    public func project(history: [ContestHistoryEntry], attendedCount: Int) -> RatingSignal {
        let attended = history.filter(\.attended).suffix(window)
        guard attendedCount >= minContests, attended.count >= minContests else {
            return .notEnoughSignal(reason: "Need \(minContests)+ contests")
        }

        let ys = attended.map(\.rating)
        let xs = (0 ..< ys.count).map(Double.init)
        let fit = Self.linearRegression(xs: xs, ys: ys)

        guard fit.rSquared >= minRSquared else {
            return .notEnoughSignal(reason: "Trend too noisy")
        }
        guard let current = ys.last else {
            return .notEnoughSignal(reason: "No rating")
        }

        let next = thresholds.first { Double($0) > current } ?? (thresholds.last ?? Int(current))
        let remaining = Double(next) - current
        let eta = fit.slope > 0 ? Int(ceil(remaining / fit.slope)) : nil

        return .projection(RatingProjection(
            slope: fit.slope, rSquared: fit.rSquared,
            currentRating: current, nextThreshold: next, contestsToThreshold: eta
        ))
    }

    /// Ordinary least squares. Returns slope, intercept and R².
    static func linearRegression(
        xs: [Double], ys: [Double]
    ) -> (slope: Double, intercept: Double, rSquared: Double) {
        let n = Double(xs.count)
        guard n > 1 else { return (0, ys.first ?? 0, 0) }
        let sumX = xs.reduce(0, +)
        let sumY = ys.reduce(0, +)
        let meanX = sumX / n
        let meanY = sumY / n

        var sxx = 0.0, sxy = 0.0, syy = 0.0
        for (x, y) in zip(xs, ys) {
            sxx += (x - meanX) * (x - meanX)
            sxy += (x - meanX) * (y - meanY)
            syy += (y - meanY) * (y - meanY)
        }
        guard sxx > 0 else { return (0, meanY, 0) }
        let slope = sxy / sxx
        let intercept = meanY - slope * meanX
        let rSquared = syy > 0 ? (sxy * sxy) / (sxx * syy) : 0
        return (slope, intercept, rSquared)
    }
}
