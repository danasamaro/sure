module Zakat
  class HistoryReader
    LOOKBACK_DAYS = 370

    def initialize(converter:, classifier:, date:, currency:, aggregation_policy:)
      @converter = converter
      @classifier = classifier
      @date = date
      @currency = currency
      @aggregation_policy = aggregation_policy
    end

    def call(accounts:, asset_records:, ownerships:, balances:, threshold:)
      last_wealth = nil
      days = ((@date - LOOKBACK_DAYS)..@date).map do |date|
        wealth = sum(accounts, asset_records, ownerships, balances, date)
        nisab = threshold.call(date)
        acquisition = last_wealth && wealth && wealth > last_wealth ? :unknown : :none
        last_wealth = wealth
        HawlCalculator::Observation.new(date: date, wealth: wealth, nisab: nisab, acquisition: acquisition)
      end
      # A verified below-threshold observation provides a fresh boundary. A gap
      # after that boundary must remain visible to the calculator.
      start = days.index { |day| day.wealth && day.nisab && day.wealth < day.nisab }
      { history: start ? days.drop(start) : days, history_starts_at_crossing: false }
    end

    private

      def sum(accounts, assets, ownerships, balances, date)
        total = BigDecimal("0")
        accounts.each do |account|
          asset = dated(assets, account.id, date)
          return unless asset

          status = @classifier.call(kind: asset.kind, permissible_personal_use: asset.details["permissible_personal_use"])[:status]
          next if %i[exempt not_deductible].include?(status)
          return unless status == :zakatable

          share = dated(ownerships, account.id, date)&.fraction
          return unless share&.between?(0, 1)
          next if share.zero?

          matches = balances.fetch([ account.id, date, account.currency ], [])
          amount = matches.first&.end_balance if matches.one?
          return unless amount && !amount.negative?

          total += @converter.convert(amount: amount * share, from: account.currency, to: @currency,
            date: date, purpose: :aggregation, aggregation_policy: @aggregation_policy).amount
        end
        total
      rescue CurrencyConverter::MissingRate, CurrencyConverter::AggregationPolicyRequired, ArgumentError
        nil
      end

      def dated(index, id, date)
        matches = index.fetch(id, []).select do |record|
          record.effective_from <= date && (!record.effective_to || date < record.effective_to)
        end
        matches.first if matches.one?
      end
  end
end
