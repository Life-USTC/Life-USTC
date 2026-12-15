import XCTest
@testable import Life_USTC

final class ServerWeatherTests: XCTestCase {
    private let english = Locale(identifier: "en_US")
    private let chinese = Locale(identifier: "zh_Hans_CN")

    func testCampusForecastUsesLocalizedLabelsWithoutChangingProviderData() throws {
        let data = Data(#"""
        {
          "location": {"key":"ustc-main","name":"本部","adcode":"340100"},
          "fetchedAt":"2026-12-13T12:40:10Z", "providers":["amap","open-meteo"],
          "current":{"temperature":null,"windDirection":"北","condition":{"text":"雨夹雪","icon":"unknown"}},
          "hourly":[{"at":"2026-12-13T13:00:00Z","temperature":1,"condition":{"text":"小雨","icon":"wmo-51"}}],
          "daily":[{"date":"2026-12-14","temperatureHigh":6,"temperatureLow":0,
                    "condition":{"text":"雨夹雪","icon":"unknown"}}],
          "alerts":[{"title":"寒潮预警","content":"请注意保暖"}]
        }
        """#.utf8)
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        let snapshot = try decoder.decode(ServerWeatherSnapshot.self, from: data)
        let hour = try XCTUnwrap(snapshot.hourly.first?.condition)
        let day = try XCTUnwrap(snapshot.daily.first?.condition)
        XCTAssertEqual(snapshot.current.condition.displayText(locale: english), "Sleet")
        XCTAssertEqual(snapshot.current.windDirectionLabel(locale: english), "N")
        XCTAssertEqual(hour.displayText(locale: english), "Light drizzle")
        XCTAssertEqual(day.displayText(locale: english), "Sleet")
        XCTAssertEqual(snapshot.current.windDirectionLabel(locale: chinese), "北")
        XCTAssertEqual(snapshot.current.condition.displayText(locale: chinese), "雨夹雪")
        XCTAssertEqual(hour.displayText(locale: chinese), "小雨")
        XCTAssertEqual(day.displayText(locale: chinese), "雨夹雪")
        XCTAssertNil(snapshot.current.temperature)
        XCTAssertEqual(snapshot.alerts.first?.title, "寒潮预警")
        XCTAssertEqual(snapshot.alerts.first?.content, "请注意保暖")
    }

    func testWeatherCodesDisambiguateKnownLabelsAndKeepUnfamiliarDescriptions() {
        let cases = [
            ("晴", "wmo-0", "Clear"),
            ("多云", "wmo-2", "Partly cloudy"),
            ("多云", "cloudy", "Cloudy"),
            ("小雨", "rain", "Light rain"),
            ("小雨", "wmo-53", "Drizzle"),
            ("小雨", "wmo-55", "Heavy drizzle"),
            ("雷雨伴冰雹", "wmo-99", "Heavy thunderstorms with hail"),
            ("局部强对流", "new-code", "局部强对流"),
            ("Partly cloudy", "partly-cloudy", "Partly cloudy"),
        ]
        for (text, code, expected) in cases {
            let condition = ServerWeatherSnapshot.Condition(text: text, icon: code)
            XCTAssertEqual(condition.displayText(locale: english), expected)
            XCTAssertEqual(condition.displayText(locale: chinese), text)
        }
    }

    func testWindDirectionRetainsMissingAndUnknownReadings() throws {
        let cases: [(String?, String?)] = [
            (nil, nil), ("西北", "NW"), ("旋转不定", "Variable"), ("东北偏东", "东北偏东"), ("East", "East"),
        ]
        for (text, expected) in cases {
            var current: [String: Any] = ["condition": ["text": "晴", "icon": "wmo-0"]]
            current["windDirection"] = text
            let data = try JSONSerialization.data(withJSONObject: current)
            let value = try JSONDecoder().decode(ServerWeatherSnapshot.Current.self, from: data)
            XCTAssertEqual(value.windDirectionLabel(locale: english), expected)
            XCTAssertEqual(value.windDirectionLabel(locale: chinese), text)
        }
    }
}
