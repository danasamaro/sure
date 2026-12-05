require 'minitest/autorun'
require 'tempfile'
require_relative '../../../app/services/zakat/calculator'
require_relative '../../../app/services/zakat/official_hijri_calendar'
require_relative '../../../app/services/zakat/hawl_history_provider'
require_relative '../../../app/services/zakat/review_packet'

class ZakatFinalReadinessTest < Minitest::Test
  def setup
    @day = Date.new(2026, 12, 4)
    @calendar = Zakat::OfficialHijriCalendar.new(country: 'PS', month_starts: [])
  end

  def test_gold_cannot_be_assumed_to_be_cash
    assets = [{id: 'gold', kind: 'investment_gold', currency: 'USD', balance: '10000', fraction: '1'},
      {id: 'cash', kind: 'cash', currency: 'USD', balance: '2000', fraction: '1'}]
    result = Zakat::Calculator.new(calendar: @calendar).call(assets: assets, date: @day, currency: 'USD', threshold: nil)
    assert_equal 'gold_valuation_requires_review', result[:items].first[:reason_code]
    assert_equal 2000, result[:confirmed_subtotal]
    assert_equal 50, result[:illustrative_subtotal_estimate]
    assert_nil result[:zakat_due]
  end

  def test_malformed_review_file_fails_closed
    [{rates: {}}, {months: [false]}, {aggregation: []}, {hawl_reviews: [1]}].each do |data|
      Tempfile.create('zakat') do |file|
        file.write(JSON.generate(data)); file.flush
        assert Zakat::ReviewedInputs.new(path: file.path).invalid
      end
    end
  end

  def test_crossing_requires_reviewed_coverage_on_below_nisab_day
    record = Struct.new(:attributes).new({})
    engine = Object.new
    def engine.daily_observation(assets:, date:, **)
      Zakat::HawlCalculator::Observation.new(date: date, wealth: assets, nisab: 100, acquisition: :unknown)
    end
    Hash.class_eval { def symbolize_keys = self } unless {}.respond_to?(:symbolize_keys)
    provider = Zakat::HawlHistoryProvider.new(snapshot: ->(day) { day == @day - 1 ? 50 : 150 },
      approvals: ->(_) { [true,true,record] }, engine_for: ->(*) { engine }, currency: 'USD',
      acquisition_review: ->(day, *) { :none if day == @day })
    result = provider.call(date: @day)
    assert_equal [@day], result[:history].map(&:date)
    refute result[:history_starts_at_crossing]
    hawl = Zakat::HawlCalculator.new(rules: Zakat::Rules::Shafii.new, calendar: @calendar).calculate(history: result[:history], as_of: @day)
    assert_equal :unknown_crossing_date, hawl.reason
  end

  def test_review_packet_never_approves_missing_inputs
    profile = Struct.new(:id,:country,:base_currency).new('p','PS','USD')
    packet = Zakat::ReviewPacket.new(profile: profile, snapshot: ->(_) { [] }, approvals: ->(_) { [] }, engine_for: ->(*) { flunk })
    data = packet.build(from: @day, to: @day)
    assert_equal ['approved_rule','approved_nisab_policy','verified_nisab'], data[:days].first[:missing]
    refute data[:days].first.key?(:hawl_review_candidate)
    assert_raises(ArgumentError) { packet.build(from: @day-401,to: @day) }
  end
end
