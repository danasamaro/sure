# Synthetic demonstration. No Rails, network, database, or production approvals.
require_relative "../app/services/zakat/calculator"
require_relative "../app/services/zakat/official_hijri_calendar"
require "json"
abort "This command accepts no input; it is a synthetic demonstration only." unless ARGV.empty?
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
abort "Demo assertion failed" unless result[:status] == "completed" && result[:zakat_due] == 1529
puts "SYNTHETIC DEMO ONLY — no actual Zakat obligation or approved production data."
result[:items].each do |item|
  puts "#{item[:asset_key]}: #{item[:classification]} | owned ILS #{item[:attributed_amount]&.to_s('F') || '—'} | estimate ILS #{item.dig(:evidence, :estimate_amount) || '—'}"
end
puts "Eligible wealth: #{result[:zakatable_wealth].to_s('F')} ILS"
puts "Synthetic Nisab: #{result[:nisab].to_s('F')} ILS"
puts "Synthetic Hawl: #{result[:status]}"
puts "Synthetic due: #{result[:zakat_due].to_s('F')} ILS (expected 1529.00)"
partial = engine.call(assets: assets + [{id: 'Unreviewed investment', kind: 'stocks', currency: 'ILS', balance: '10000', fraction: '1'}], date: date, currency: 'ILS', threshold: threshold, history: history, history_starts_at_crossing: true)
abort "Partial safeguard failed" unless partial[:zakat_due].nil? && partial[:illustrative_subtotal_estimate] == 1529
puts "With an unsupported asset: partial estimate #{partial[:illustrative_subtotal_estimate].to_s('F')} ILS; final due not determined."
