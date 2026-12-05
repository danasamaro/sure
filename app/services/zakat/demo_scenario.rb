require_relative "calculator"
require_relative "official_hijri_calendar"

module Zakat
  class DemoScenario
    def self.call
      date = Date.new(2026, 6, 1)
      start = date - 355
      calendar = Zakat::OfficialHijriCalendar.new(country: "PS", month_starts: [
        [1446, 1, start], [1446, 2, start + 30], [1447, 1, date], [1447, 2, date + 30]
      ].map { |y, m, d| Zakat::OfficialHijriCalendar::MonthStart.new(country: "PS", year: y, month: m, date: d, source: "TEST_ONLY") })
      assets = [
        {id: "ILS bank", kind: "bank_account", currency: "ILS", balance: "15000", fraction: "1"},
        {id: "USD bank", kind: "bank_account", currency: "USD", balance: "10000", fraction: "1"},
        {id: "JOD shared savings", kind: "savings_account", currency: "JOD", balance: "4000", fraction: "0.5"},
        {id: "Personal vehicle", kind: "personal_car", currency: "ILS", balance: "50000", fraction: "1"}
      ]
      lookup = ->(from, to, day) do
        rate = {"USD" => "3.60", "JOD" => "5.08"}[from]
        {from: from, to: to, date: day, rate: rate, source: "TEST_ONLY"} if rate && to == "ILS"
      end
      engine = Zakat::Calculator.new(calendar: calendar, converter: Zakat::CurrencyConverter.new(rate_lookup: lookup), aggregation_policy: "TEST_ONLY")
      threshold = {unit: "published_threshold", currency: "ILS", amount: "30600", source_ref: "TEST_ONLY"}
      history = (start..date).map { |day| Zakat::HawlCalculator::Observation.new(date: day, wealth: 61160, nisab: 30600, acquisition: :none) }
      result = engine.call(assets: assets, date: date, currency: "ILS", threshold: threshold, history: history, history_starts_at_crossing: true)
      raise "Demo assertion failed" unless result[:status] == "completed" && result[:zakat_due] == 1529
      result.merge(
        demo_inputs: assets,
        demo_rates: {
          "ILS" => "1",
          "USD" => "3.60",
          "JOD" => "5.08"
        },
        demo_date: date,
        demo_hawl_start: start,
        demo_hawl_days: (date - start).to_i,
        demo_rate: "2.5%",
        demo_reasons: {
          "ILS bank" => "Eligible cash savings",
          "USD bank" => "Eligible cash converted to ILS",
          "JOD shared savings" => "Only the owned share is included",
          "Personal vehicle" => "Exempt personal-use vehicle"
        }
      )
    end
  end
end
