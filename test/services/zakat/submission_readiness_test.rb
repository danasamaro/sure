require "minitest/autorun"
require_relative "../../../app/services/zakat/calculator"
require_relative "../../../app/services/zakat/official_hijri_calendar"
require_relative "../../../app/services/zakat/investment_preview"

class ZakatSubmissionReadinessTest < Minitest::Test
  def setup
    @date = Date.new(2026, 6, 1)
    @start = @date - 355
    @months = [[1446, 1, @start], [1446, 2, @start + 30], [1447, 1, @date], [1447, 2, @date + 30]].map do |year, month, day|
      Zakat::OfficialHijriCalendar::MonthStart.new(country: "PS", year: year, month: month, date: day, source: "TEST_ONLY")
    end
    @calendar = Zakat::OfficialHijriCalendar.new(country: "PS", month_starts: @months)
    @threshold = {unit: "published_threshold", currency: "ILS", amount: "30600", source_ref: "TEST_ONLY"}
    @assets = [asset("ils", "ILS", "15000"), asset("usd", "USD", "10000"), asset("jod", "JOD", "4000", "0.5"), asset("car", "ILS", "50000").merge(kind: "personal_car")]
  end

  def asset(id, currency, balance, fraction = "1")
    {id: id, kind: "bank_account", currency: currency, balance: balance, fraction: fraction}
  end

  def calculate(assets: @assets, policy: nil, history: [], threshold: @threshold)
    lookup = ->(from, to, day) do
      rate = {"USD" => "3.60", "JOD" => "5.08"}[from]
      {from: from, to: to, date: day, source: "TEST_ONLY", rate: rate} if rate && to == "ILS"
    end
    Zakat::Calculator.new(calendar: @calendar, converter: Zakat::CurrencyConverter.new(rate_lookup: lookup), aggregation_policy: policy).call(
      assets: assets, date: @date, currency: "ILS", threshold: threshold, history: history, history_starts_at_crossing: true)
  end

  def history
    (@start..@date).map { |day| Zakat::HawlCalculator::Observation.new(date: day, wealth: 61160, nisab: 30600, acquisition: :none) }
  end

  def test_complete_synthetic_scenario
    result = calculate(policy: "TEST_ONLY", history: history)
    assert_equal "completed", result[:status]
    assert_equal 61160, result[:zakatable_wealth]
    assert_equal 1529, result[:zakat_due]
    assert_equal 3, result[:included_count]
    assert_equal 1, result[:excluded_count]
    assert_equal 1529, result[:items].filter_map { |i| i.dig(:evidence, :estimate_amount) }.sum { |v| BigDecimal(v) }
    assert_empty result[:unconverted_groups]
  end

  def test_missing_approval_keeps_original_groups_separate
    result = calculate
    assert_equal "needs_review", result[:status]
    assert_nil result[:zakat_due]
    assert_nil result[:nisab_met]
    assert_equal 30600, result[:nisab]
    assert_equal 15000, result[:confirmed_subtotal]
    assert_equal({wealth: "10000.0", estimate: "250.0", count: 1}, result[:unconverted_groups]["USD"])
    assert_equal({wealth: "2000.0", estimate: "50.0", count: 1}, result[:unconverted_groups]["JOD"])
  end

  def test_unconverted_rounding_reconciles
    result = calculate(assets: [asset("a", "USD", "0.20"), asset("b", "USD", "0.20")])
    group = result[:unconverted_groups]["USD"]
    assert_equal BigDecimal("0.01"), BigDecimal(group[:estimate])
    assert_equal BigDecimal(group[:estimate]), result[:items].sum { |i| BigDecimal(i[:evidence][:original_rate_illustration]) }
    assert_nil result[:zakat_due]
  end

  def test_unknown_kind_does_not_block_partial_estimate_or_get_zero
    result = calculate(assets: @assets + [asset("unknown", "ILS", "10000").merge(kind: "stocks")], policy: "TEST_ONLY", history: history)
    assert_equal 61160, result[:confirmed_subtotal]
    assert_equal 1529, result[:illustrative_subtotal_estimate]
    assert_nil result[:zakat_due]
    assert_nil result[:items].last.dig(:evidence, :estimate_amount)
  end

  def test_missing_history_is_not_a_completed_hawl
    result = calculate(policy: "TEST_ONLY")
    assert_nil result[:zakat_due]
    assert_includes result[:reasons], "incomplete_daily_history"
  end

  def test_hypothetical_does_not_assume_unknown_residential_property
    account = Struct.new(:classification, :balance, :currency, :accountable_type).new("asset", 350000, "USD", "Property")
    category = Struct.new(:evidence_status, :purpose).new("confirmed", "investment")
    ownership = Struct.new(:evidence_status, :fraction).new("confirmed", 1)
    row = Struct.new(:account, :asset, :ownership, :status, :reason).new(account, category, ownership, :needs_review, "needs_review")
    preview = Zakat::InvestmentPreview.new([row])
    assert_nil preview.entries.first.estimate
    assert_empty preview.totals
  end
end
