module Zakat
  # Daily end-of-day evidence; never infer ownership or acquisition from current balances.
  class HawlHistoryProvider
    def initialize(snapshot:, approvals:, engine_for:, currency:, lookback: 400)
      @snapshot, @approvals, @engine_for, @currency, @lookback = snapshot, approvals, engine_for, currency, lookback
    end

    def call(date:)
      observations = []
      date.downto(date - @lookback) do |day|
        version, policy, record = @approvals.call(day)
        break unless version && policy && record
        result = @engine_for.call(day, version).daily_observation(assets: @snapshot.call(day),
          date: day, currency: @currency, threshold: record.attributes.symbolize_keys)
        break unless result
        observations.unshift(result)
        # Only the most recent proved crossing is relevant to this cycle.
        break if result.wealth < result.nisab
      end
      history = observations.each_with_index.map do |observation, index|
        previous = observations[index - 1] if index.positive?
        acquisition = previous && observation.wealth > previous.wealth ? :unknown : :none
        observation.class.new(**observation.to_h.merge(acquisition: acquisition))
      end
      { history: history, history_starts_at_crossing: false }
    end
  end
end
