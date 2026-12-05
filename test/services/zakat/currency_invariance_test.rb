require "test_helper"

class ZakatCurrencyInvarianceTest < ActiveSupport::TestCase
  test "zakat remains economically equivalent across base currencies" do
    date = Date.new(2026, 6, 1)
    start = date - 355

    calendar = Zakat::OfficialHijriCalendar.new(
      country: "PS",
      month_starts: [
        [1446, 1, start],
        [1446, 2, start + 30],
        [1447, 1, date],
        [1447, 2, date + 30]
      ].map do |y, m, d|
        Zakat::OfficialHijriCalendar::MonthStart.new(
          country: "PS", year: y, month: m,
          date: d, source: "TEST_ONLY"
        )
      end
    )

    rates = {
      "ILS" => BigDecimal("1"),
      "USD" => BigDecimal("3.60"),
      "JOD" => BigDecimal("5.08")
    }

    lookup = ->(from, to, day) do
      {
        from: from,
        to: to,
        date: day,
        rate: rates.fetch(from).div(rates.fetch(to), 40),
        source: "TEST_ONLY"
      }
    end

    converter = Zakat::CurrencyConverter.new(
      rate_lookup: lookup
    )

    engine = Zakat::Calculator.new(
      calendar: calendar,
      converter: converter,
      aggregation_policy: "TEST_ONLY"
    )

    assets = Zakat::DemoScenario.call[:demo_inputs]

    threshold = {
      unit: "published_threshold",
      currency: "ILS",
      amount: "30600",
      source_ref: "TEST_ONLY"
    }

    expected = {
      "ILS" => "1529.00",
      "USD" => "424.72",
      "JOD" => "300.984"
    }

    expected.each do |currency, due|
      history = (start..date).map do |day|
        observation = engine.daily_observation(
          assets: assets,
          date: day,
          currency: currency,
          threshold: threshold
        )

        assert_not_nil observation
        observation.acquisition = :none
        observation
      end

      result = engine.call(
        assets: assets,
        date: date,
        currency: currency,
        threshold: threshold,
        history: history,
        history_starts_at_crossing: true
      )

      assert_equal "completed", result[:status]
      assert_equal true, result[:nisab_met]
      assert_equal true, result[:hawl_completed]
      assert_equal BigDecimal(due), result[:zakat_due]

      assert_in_delta 61160,
        result[:zakatable_wealth] * rates[currency], 0.000001

      assert_in_delta 30600,
        result[:nisab] * rates[currency], 0.000001

      assert_in_delta 1529,
        result[:due_unrounded] * rates[currency], 0.000001

      assert_in_delta 1529,
        result[:zakat_due] * rates[currency], 0.02

      assert_equal 3, result[:included_count]
      assert_equal 1, result[:excluded_count]
      assert_equal 0, result[:unresolved_count]

      puts "#{currency}: #{result[:zakat_due].to_s('F')} | Hawl completed | Nisab met"
    end
  end
end
