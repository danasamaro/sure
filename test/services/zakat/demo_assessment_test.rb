require "minitest/autorun"
require_relative "../../../app/services/zakat/demo_assessment"

class ZakatDemoAssessmentTest < Minitest::Test
  EXPECTED = {
    "completed" => [ "completed", 1000 ],
    "below_threshold" => [ "below_nisab", 0 ],
    "exact_threshold" => [ "completed", 770 ],
    "tracking" => [ "tracking", 0 ],
    "interrupted" => [ "tracking", 0 ],
    "internal_transfer" => [ "completed", 1000 ],
    "new_money" => [ "needs_review", nil, "acquisition_requires_review" ],
    "pending_transfer" => [ "needs_review", nil, "transfer_requires_review" ],
    "missing_fx" => [ "needs_review", nil, "missing_exchange_rate" ],
    "missing_history" => [ "needs_review", nil, "incomplete_daily_history" ],
    "missing_calendar" => [ "needs_review", nil, "official_calendar_unavailable" ],
    "unknown_ownership" => [ "needs_review", nil, "unknown_ownership" ],
    "unsupported_asset" => [ "needs_review", nil, "review_crypto_policy" ],
    "short_month" => [ "needs_review", nil, "anniversary_day_requires_policy" ]
  }.freeze

  EXPECTED.each do |scenario, (status, due, reason)|
    define_method("test_#{scenario}") do
      result = Zakat::DemoAssessment.new.call(scenario)
      assert_equal status, result[:status]
      due.nil? ? assert_nil(result[:zakat_due]) : assert_equal(due, result[:zakat_due])
      assert_equal Array(reason), result[:reasons]
    end
  end

  def test_completed_retains_currency_provenance
    result = Zakat::DemoAssessment.new.call("completed")
    assert_equal 30_800, result[:nisab]
    assert_equal 36_000, result[:items].find { |item| item[:asset_key] == "usd_account" }[:attributed_amount]
    assert_equal "TEST_ONLY", result.dig(:nisab_evidence, :fx, :fx_source)
  end

  def test_interruption_restarts_hawl_after_recovery
    assert_equal Zakat::DemoAssessment::START + 4, Zakat::DemoAssessment.new.call("interrupted")[:hawl_start]
  end
end
