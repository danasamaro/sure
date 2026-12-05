require 'minitest/autorun'
require 'date'
require_relative '../../../app/services/zakat/hawl_calculator'
require_relative '../../../app/services/zakat/hawl_history_provider'
class ZakatHawlHistoryProviderTest < Minitest::Test
  Record = Struct.new(:attributes)
  class Engine
    def daily_observation(assets:, date:, currency:, threshold:)
      return unless assets
      Zakat::HawlCalculator::Observation.new(date: date, wealth: assets, nisab: 100, acquisition: :unknown)
    end
  end
  def test_stops_at_proven_shortfall
    date = Date.new(2026, 12, 5)
    provider = Zakat::HawlHistoryProvider.new(snapshot: ->(day) { day == date - 2 ? 50 : 150 },
      approvals: ->(_) { [true, true, Record.new({})] }, engine_for: ->(*_) { Engine.new }, currency: 'ILS')
    # Plain Ruby stand-in for ActiveSupport's symbolization.
    Hash.class_eval { def symbolize_keys = self } unless {}.respond_to?(:symbolize_keys)
    result = provider.call(date: date)
    assert_equal [date-2,date-1,date], result[:history].map(&:date)
    assert_equal false, result[:history_starts_at_crossing]
    assert_equal %i[none unknown none], result[:history].map(&:acquisition)
  end
end
