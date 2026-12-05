require_relative "calculator"
require_relative "official_hijri_calendar"
require_relative "hawl_transfer_review"

module Zakat
  class DemoAssessment
    SCENARIOS = %w[completed below_threshold exact_threshold tracking interrupted internal_transfer new_money
      pending_transfer missing_fx missing_history missing_calendar unknown_ownership unsupported_asset
      short_month].freeze
    SOURCE = "TEST_ONLY".freeze
    START = Date.new(2025, 6, 1)
    ANNIVERSARY = START + 355
    THRESHOLD = { unit: "published_threshold", currency: "JOD", amount: "7000", source_ref: SOURCE }.freeze
    NISAB_ILS = 30_800
    RATES = { "USD" => "3.60", "JOD" => "4.40" }.freeze

    Entry = Struct.new(:entryable_id, :entryable, :account_id, :date, :currency, :amount)
    Transaction = Struct.new(:entry, :pending) do
      def pending? = pending
      def transfer? = true
    end
    Transfer = Struct.new(:inflow_transaction, :outflow_transaction, :confirmed) do
      def confirmed? = confirmed
    end

    def call(scenario)
      raise ArgumentError, "Unknown demo scenario" unless SCENARIOS.include?(scenario)

      date = scenario == "tracking" ? ANNIVERSARY - 1 : ANNIVERSARY
      start = scenario == "short_month" ? START + 29 : START
      assets, total = portfolio(scenario)
      days = (start..date).map do |day|
        HawlCalculator::Observation.new(date: day, wealth: total, nisab: NISAB_ILS, acquisition: :none)
      end
      configure_history(days, scenario)

      converter = CurrencyConverter.new(rate_lookup: ->(from, to, day) {
        rate = RATES[from] if to == "ILS" && day == date && !(scenario == "missing_fx" && from == "USD")
        { from: from, to: to, date: day, rate: rate, source: SOURCE } if rate
      })
      calendar = OfficialHijriCalendar.new(country: "PS", month_starts: calendar_records(scenario))
      result = Calculator.new(calendar: calendar, converter: converter, aggregation_policy: SOURCE).call(
        assets: assets, date: date, currency: "ILS", threshold: THRESHOLD, history: days,
        history_starts_at_crossing: true)
      result.merge(scenario: scenario)
    end

    private

      def portfolio(scenario)
        cash = { id: "cash", kind: "cash", fraction: "1", currency: "ILS", balance: 40_000 }
        case scenario
        when "completed", "missing_fx"
          [ [ cash.merge(balance: 4000), cash.merge(id: "usd_account", kind: "bank_account", currency: "USD", balance: 10_000) ], 40_000 ]
        when "below_threshold"
          [ [ cash.merge(balance: 30_799) ], 30_799 ]
        when "exact_threshold"
          [ [ cash.merge(balance: NISAB_ILS) ], NISAB_ILS ]
        when "unknown_ownership"
          [ [ cash.merge(fraction: nil) ], 40_000 ]
        when "unsupported_asset"
          [ [ cash, cash.merge(id: "crypto", kind: "crypto", balance: 5000) ], 40_000 ]
        when "internal_transfer", "pending_transfer"
          [ [ cash.merge(balance: 39_000), cash.merge(id: "savings", kind: "savings_account", balance: 1000) ], 40_000 ]
        else
          [ [ cash ], 40_000 ]
        end
      end

      def configure_history(days, scenario)
        case scenario
        when "interrupted"
          days[3].wealth = 20_000
        when "missing_history"
          days.delete_at(3)
        when "new_money"
          days.take(10).each { |day| day.wealth = 39_000 }
          days[10].acquisition = :independent
        when "internal_transfer", "pending_transfer"
          days.replace(transfer_history(days, confirmed: scenario == "internal_transfer"))
        end
      end

      def transfer_history(days, confirmed:)
        date = days[10].date
        debit = Entry.new(1, nil, "cash", date, "ILS", 1000)
        credit = Entry.new(2, nil, "savings", date, "ILS", -1000)
        debit.entryable = Transaction.new(debit, !confirmed)
        credit.entryable = Transaction.new(credit, !confirmed)
        transfer = Transfer.new(credit.entryable, debit.entryable, confirmed)
        HawlTransferReview.new(entries: [ debit, credit ], transfers: { 1 => [ transfer ], 2 => [ transfer ] },
          eligible_share: ->(_entry) { 1 }).annotate(days)
      end

      def calendar_records(scenario)
        return [] if scenario == "missing_calendar"

        boundaries = [ [ 1446, 12, START ], [ 1447, 1, START + 30 ],
          [ 1447, 12, ANNIVERSARY ], [ 1448, 1, ANNIVERSARY + 29 ] ]
        boundaries.map do |year, month, date|
          OfficialHijriCalendar::MonthStart.new(country: "PS", year: year, month: month, date: date, source: SOURCE)
        end
      end
  end
end
