import Foundation

private let hourlyParams = "wind_speed_10m,cloud_cover,cloud_cover_low,cloud_cover_mid,cloud_cover_high,relative_humidity_2m,precipitation,wind_gusts_10m"
private let retryAttempts = 2
private let retryBaseDelayMs: UInt64 = 500
/// A longer `Retry-After` fails at once rather than keep the forecast loading.
private let maxRetryAfterSeconds = 10.0
/// Only a dropped or stalled connection can succeed a moment later. Offline cannot.
private let transientErrors: Set<URLError.Code> = [.timedOut, .networkConnectionLost, .cannotConnectToHost]

enum WeatherServiceError: Error, LocalizedError {
    case requestFailed(Int)
    case noData
    case networkError(String)

    var errorDescription: String? {
        switch self {
        case .requestFailed(let code): return "Weather request failed (\(code))"
        case .noData: return "Weather forecast is unavailable"
        case .networkError(let msg): return msg
        }
    }
}

// MARK: - Open-Meteo API Response

private struct OpenMeteoResponse: Decodable {
    var timezone: String?
    var utc_offset_seconds: Int?
    var hourly: OpenMeteoHourly

    /// Values are optional: Open-Meteo returns `null` for hours a model doesn't cover.
    struct OpenMeteoHourly: Decodable {
        var time: [Double?]
        var wind_speed_10m: [Double?]
        var cloud_cover: [Double?]
        var cloud_cover_low: [Double?]
        var cloud_cover_mid: [Double?]
        var cloud_cover_high: [Double?]
        var relative_humidity_2m: [Double?]
        /// Neither is needed for a score, so a missing one does not drop the hour.
        var precipitation: [Double?]?
        var wind_gusts_10m: [Double?]?
    }
}

enum WeatherService {
    /// A stalled link gives up after 15 s rather than the default 60 s.
    static let session: URLSession = {
        let configuration = URLSessionConfiguration.default
        configuration.timeoutIntervalForRequest = 15
        return URLSession(configuration: configuration)
    }()

    /// Fetch the 8-day hourly forecast from Open-Meteo (ALGORITHM.md → "Weather Data Source"):
    /// `timezone=auto` + `timeformat=unixtime`, so the response carries the location's IANA time
    /// zone and its hourly times need no parsing. `forecast_days=8` starts at local today
    /// and covers the seventh night to its end. The coordinates are sent at 2 decimals, about 1 km:
    /// the weather needs no more, and the exact spot stays on the device. The forecast keeps the
    /// requested ones.
    static func fetchForecast(
        latitude: Double, longitude: Double, days: Int = 8, session: URLSession = WeatherService.session
    ) async throws -> WeatherForecast {
        var components = URLComponents(string: "https://api.open-meteo.com/v1/forecast")
        components?.queryItems = [
            URLQueryItem(name: "latitude", value: String(format: "%.2f", latitude)),
            URLQueryItem(name: "longitude", value: String(format: "%.2f", longitude)),
            URLQueryItem(name: "hourly", value: hourlyParams),
            URLQueryItem(name: "timezone", value: "auto"),
            URLQueryItem(name: "timeformat", value: "unixtime"),
            URLQueryItem(name: "forecast_days", value: String(max(1, min(16, days)))),
        ]

        guard let url = components?.url else {
            throw WeatherServiceError.networkError("Invalid URL")
        }

        let data = try await fetchWithRetry(url: url, session: session)
        try Task.checkCancellation()
        return try decodeForecast(data, latitude: latitude, longitude: longitude)
    }

    static func decodeForecast(_ data: Data, latitude: Double, longitude: Double) throws -> WeatherForecast {
        let response: OpenMeteoResponse
        do {
            response = try JSONDecoder().decode(OpenMeteoResponse.self, from: data)
        } catch {
            // An unreadable body is a missing forecast, not a message for the user.
            throw WeatherServiceError.noData
        }
        let raw = response.hourly
        // The hours start at local midnight, but the values are those of whole hours in UTC. Where the two
        // differ, Open-Meteo leaves the half hour or 45 minutes out of the times.
        let shift = Double((response.utc_offset_seconds ?? 0) % 3600)

        // Keep only hours where every value a score needs is present.
        var hourly = WeatherForecast.HourlyForecast(
            time: [], windSpeed10m: [], cloudCover: [], cloudCoverLow: [],
            cloudCoverMid: [], cloudCoverHigh: [], relativeHumidity2m: []
        )
        var gusts: [Double?] = []
        var precipitation: [Double?] = []
        for index in raw.time.indices {
            guard let time = raw.time[index],
                  let wind = raw.wind_speed_10m[safe: index] ?? nil, wind >= 0,
                  let cloud = raw.cloud_cover[safe: index] ?? nil,
                  let low = raw.cloud_cover_low[safe: index] ?? nil,
                  let mid = raw.cloud_cover_mid[safe: index] ?? nil,
                  let high = raw.cloud_cover_high[safe: index] ?? nil,
                  let humidity = raw.relative_humidity_2m[safe: index] ?? nil,
                  [cloud, low, mid, high, humidity].allSatisfy({ (0...100).contains($0) }) else { continue }
            hourly.time.append(time.truncatingRemainder(dividingBy: 3600) == 0 ? time : time + shift)
            hourly.windSpeed10m.append(wind)
            hourly.cloudCover.append(Int(cloud.rounded()))
            hourly.cloudCoverLow.append(Int(low.rounded()))
            hourly.cloudCoverMid.append(Int(mid.rounded()))
            hourly.cloudCoverHigh.append(Int(high.rounded()))
            hourly.relativeHumidity2m.append(Int(humidity.rounded()))
            gusts.append((raw.wind_gusts_10m?[safe: index] ?? nil).flatMap { $0 >= 0 ? $0 : nil })
            precipitation.append((raw.precipitation?[safe: index] ?? nil).flatMap { $0 >= 0 ? $0 : nil })
        }
        hourly.windGusts10m = gusts
        hourly.precipitation = precipitation

        guard !hourly.time.isEmpty else {
            throw WeatherServiceError.noData
        }

        // A missing zone must not persist the device zone as the forecast's location.
        let timezone = response.timezone.flatMap { TimeZone(identifier: $0)?.identifier } ?? ""

        return WeatherForecast(
            latitude: latitude,
            longitude: longitude,
            timezone: timezone,
            hourly: hourly,
            fetchedAt: Date().timeIntervalSince1970
        )
    }

    private static func fetchWithRetry(url: URL, session: URLSession) async throws -> Data {
        var lastError: Error = WeatherServiceError.networkError("Weather request failed")
        var retryAfter = 0.0

        for attempt in 0...retryAttempts {
            try Task.checkCancellation()
            if attempt > 0 {
                let delayMs = retryBaseDelayMs * UInt64(pow(2, Double(attempt - 1)))
                try await Task.sleep(for: .seconds(max(Double(delayMs) / 1000, retryAfter)))
            }

            let data: Data
            let response: URLResponse
            do {
                (data, response) = try await session.data(from: url)
            } catch let error as URLError where error.code == .cancelled {
                throw CancellationError()
            } catch is CancellationError {
                throw CancellationError()
            } catch {
                lastError = WeatherServiceError.networkError(error.localizedDescription)
                guard let code = (error as? URLError)?.code, transientErrors.contains(code) else { throw lastError }
                retryAfter = 0
                continue
            }

            guard let httpResponse = response as? HTTPURLResponse else {
                lastError = WeatherServiceError.networkError("Invalid response")
                continue
            }

            if httpResponse.statusCode == 200 {
                return data
            }

            lastError = WeatherServiceError.requestFailed(httpResponse.statusCode)
            // Retry timeouts and server errors, and a rate limit only when it says how long to wait.
            // Client errors (400 etc.) won't succeed on retry.
            let status = httpResponse.statusCode
            let wait = retryAfterSeconds(httpResponse)
            guard status == 408 || (500...599).contains(status) || (status == 429 && wait != nil),
                  (wait ?? 0) <= maxRetryAfterSeconds else { throw lastError }
            retryAfter = wait ?? 0
        }

        throw lastError
    }

    /// `Retry-After` in seconds, given as a number of seconds or as an HTTP date.
    static func retryAfterSeconds(_ response: HTTPURLResponse, now: Date = Date()) -> Double? {
        guard let value = response.value(forHTTPHeaderField: "Retry-After")?
            .trimmingCharacters(in: .whitespaces) else { return nil }
        if let seconds = Int(value) { return seconds >= 0 ? Double(seconds) : nil }
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.calendar = Calendar(identifier: .gregorian)
        formatter.timeZone = TimeZone(identifier: "GMT")
        formatter.dateFormat = "EEE, dd MMM yyyy HH:mm:ss zzz"
        return formatter.date(from: value).map { max(0, $0.timeIntervalSince(now)) }
    }
}

private extension Array {
    subscript(safe index: Int) -> Element? {
        indices.contains(index) ? self[index] : nil
    }
}
