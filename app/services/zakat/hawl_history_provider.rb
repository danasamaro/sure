module Zakat
  # Daily end-of-day evidence; never infer ownership or acquisition from current balances.
  class HawlHistoryProvider
    def initialize(snapshot:, approvals:, engine_for:, currency:, lookback: 400, acquisition_review: nil)
      @snapshot, @approvals, @engine_for, @currency, @lookback = snapshot, approvals, engine_for, currency, lookback
      @acquisition_review = acquisition_review
    end

    def call(date:)
      observations = []
      missing_acquisition_review = false
      date.downto(date - @lookback) do |day|
        version, policy, record = @approvals.call(day)
        break unless version && policy && record
        assets = @snapshot.call(day)
        result = @engine_for.call(day, version).daily_observation(assets: assets,
          date: day, currency: @currency, threshold: record.attributes.symbolize_keys)
        break unless result
        if @acquisition_review
          reviewed = @acquisition_review.call(day, version, policy, record, assets, result)
          # A crossing needs complete account coverage on both sides, including the below-Nisab day.
          unless %i[none uncertain_transfer].include?(reviewed)
            missing_acquisition_review = true
            break
          end
          result.acquisition = reviewed
        end
        observations.unshift(result)
        # Only the most recent proved crossing is relevant to this cycle.
        break if result.wealth < result.nisab
      end
      result = { history: observations, history_starts_at_crossing: false }
      result[:missing_acquisition_review] = true if missing_acquisition_review
      result
    end
  end
end
