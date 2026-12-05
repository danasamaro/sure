require "minitest/autorun"
require "date"
require "tempfile"
require_relative "../../../app/services/zakat/calculator"
require_relative "../../../app/services/zakat/official_hijri_calendar"
require_relative "../../../app/services/zakat/investment_preview"
require_relative "../../../app/services/zakat/reviewed_inputs"
require_relative "../../../app/services/zakat/hawl_history_provider"

class ZakatDetailedBreakdownTest < Minitest::Test
  Account = Struct.new(:classification, :balance, :currency)
  Evidence = Struct.new(:evidence_status, :fraction)
  Row = Struct.new(:account, :asset, :ownership, :status, :reason)
  Version = Struct.new(:artifact_digest)
  Record = Struct.new(:id)

  def setup
    @date = Date.new(2026, 6, 1)
    @calendar = Zakat::OfficialHijriCalendar.new(country: "PS", month_starts: [])
    @asset = { id: "bank", kind: "bank_account", currency: "USD", balance: "9950", fraction: "1" }
  end

  def calculate(assets, currency: "USD", policy: nil, lookup: ->(*) { nil })
    Zakat::Calculator.new(calendar: @calendar, converter: Zakat::CurrencyConverter.new(rate_lookup: lookup),
      aggregation_policy: policy).call(assets: assets, date: @date, currency: currency, threshold: nil)
  end

  def test_per_asset_estimates_and_original_currency_when_fx_missing
    assets = [@asset, @asset.merge(id: "eur", currency: "EUR", balance: "29773"),
      @asset.merge(id: "gbp", currency: "GBP", balance: "55476.41"), @asset.merge(id: "unknown", kind: "stocks")]
    result = calculate(assets)
    assert_equal BigDecimal("248.75"), result[:illustrative_subtotal_estimate]
    assert_equal "248.75", result[:items][0].dig(:evidence, :estimate_amount)
    assert_equal "744.33", result[:items][1].dig(:evidence, :original_rate_illustration)
    assert_equal "1386.91", result[:items][2].dig(:evidence, :original_rate_illustration)
    assert_nil result[:items][3].dig(:evidence, :estimate_amount)
    assert_nil result[:zakat_due]
  end

  def test_rounding_sums_to_group_total_and_stable_order
    values = [BigDecimal("20000.20"), BigDecimal("20000.20")]
    allocated = Zakat::AmountBreakdown.allocate(values, rate: BigDecimal("0.025"), digits: 2)
    assert_equal [BigDecimal("500.01"), BigDecimal("500")], allocated
    assert_equal BigDecimal("1000.01"), allocated.sum
    assert_equal [BigDecimal("0.001"), BigDecimal("0")], Zakat::AmountBreakdown.allocate(
      [BigDecimal("0.02"), BigDecimal("0.02")], rate: BigDecimal("0.025"), digits: 3)
  end

  def test_five_currency_conversion_and_missing_rate
    assets = [@asset.merge(balance: 10_000), @asset.merge(id: "jod", currency: "JOD", balance: 4000, fraction: "0.5"),
      @asset.merge(id: "ils", currency: "ILS", balance: 15_000), @asset.merge(id: "eur", currency: "EUR", balance: 1000),
      @asset.merge(id: "gbp", currency: "GBP", balance: 1000)]
    lookup = ->(from, to, _) { {"USD" => "3.60", "JOD" => "5.08", "EUR" => "4", "GBP" => "4.5"}[from] if to == "ILS" }
    result = calculate(assets, currency: "ILS", policy: "TEST_ONLY", lookup: lookup)
    assert_equal 69_660, result[:confirmed_subtotal]
    assert_equal BigDecimal("1741.5"), result[:illustrative_subtotal_estimate]
    assert_equal result[:illustrative_subtotal_estimate], result[:items].sum { |i| BigDecimal(i.dig(:evidence, :estimate_amount)) }
    assert_nil result[:zakat_due]
  end

  def test_liabilities_negative_and_unsupported_are_not_counted
    assets = [@asset, @asset.merge(id: "negative", balance: -100), @asset.merge(id: "mortgage", kind: "mortgage"),
      @asset.merge(id: "debt", kind: "other_debt"), @asset.merge(id: "fund", kind: "retirement_account")]
    result = calculate(assets)
    assert_equal 2, result[:excluded_count]
    assert_equal 2, result[:unresolved_count]
    assert_equal "negative_balance", result[:items][1][:reason_code]
    assert_nil result[:items][1][:attributed_amount]
    assert_nil result[:zakat_due]
  end

  def row(balance, status, reason, currency: "USD", share: "1", classification: "asset")
    Row.new(Account.new(classification, balance, currency), Evidence.new("confirmed"), Evidence.new("confirmed", share), status, reason)
  end

  def test_current_preview_uses_group_rounding_and_does_not_count_unresolved_in_confirmed_mode
    rows = [row("9950", :zakatable, "zakatable"), row("204793.37", :zakatable, "zakatable"),
      row("1875.19", :zakatable, "zakatable"), row("17.50", :zakatable, "zakatable"),
      row(1000, :needs_review, "needs_review"), row(2000, :exempt, "exempt"),
      row(-100, :needs_review, "negative_balance"), row(500, :not_deductible, "not_deductible", classification: "liability")]
    confirmed = Zakat::InvestmentPreview.new(rows, mode: :confirmed)
    assert_equal BigDecimal("216636.06"), confirmed.totals["USD"][:wealth]
    assert_equal BigDecimal("5415.90"), confirmed.totals["USD"][:estimate]
    assert_equal confirmed.totals["USD"][:estimate], confirmed.entries.filter_map(&:estimate).sum
    assert confirmed.entries.last(4).all? { |e| e.estimate.nil? }
    scenario = Zakat::InvestmentPreview.new(rows)
    assert scenario.entries[4].assumed
    assert_equal 25, scenario.entries[4].estimate
    assert scenario.entries.last(3).all? { |e| e.estimate.nil? }
  end

  def test_review_requires_exact_input_and_complete_account_coverage
    version, policy, record = Version.new("a" * 64), Record.new("policy"), Record.new("nisab")
    observation = Zakat::HawlCalculator::Observation.new(date: @date, wealth: BigDecimal("9950"), nisab: BigDecimal("8000"), acquisition: :unknown)
    args = { profile_id: "test", date: @date, currency: "USD", version: version, policy: policy, record: record, assets: [@asset], observation: observation }
    digest = Zakat::ReviewedInputs.acquisition_digest(**args)
    row = { profile_id: "test", date: @date.iso8601, currency: "USD", rule_digest: version.artifact_digest,
      status: "approved", reviewer: "TEST_ONLY", reviewed_at: "2026-06-01", source: "TEST_ONLY", complete_account_coverage: true,
      input_digest: digest, acquisition: "none" }
    # ReviewedInputs uses Date.current in Rails; stand-alone test uses same date API.
    Date.define_singleton_method(:current) { Date.today } unless Date.respond_to?(:current)
    Tempfile.create("reviewed-inputs") do |file|
      file.write(JSON.generate(hawl_reviews: [row])); file.flush
      review = Zakat::ReviewedInputs.new(path: file.path)
      assert_equal :none, review.acquisition(**args)
      assert_nil review.acquisition(**args.merge(assets: [@asset.merge(balance: "9951")]))
      assert_nil review.acquisition(**args.merge(profile_id: "different"))
    end
  end

  def test_reviewed_rate_is_exact_and_sourced
    Date.define_singleton_method(:current) { Date.today } unless Date.respond_to?(:current)
    row = { from: "EUR", to: "USD", date: @date.iso8601, rate: "1.2", status: "approved",
      reviewer: "TEST_ONLY", reviewed_at: "2026-06-01", source: "TEST_ONLY" }
    Tempfile.create("reviewed-rates") do |file|
      file.write(JSON.generate(rates: [row])); file.flush
      inputs = Zakat::ReviewedInputs.new(path: file.path)
      assert_equal BigDecimal("1.2"), inputs.rate("EUR", "USD", @date)[:rate]
      assert_nil inputs.rate("USD", "EUR", @date)
      assert_nil inputs.rate("EUR", "USD", @date - 1)
    end
  end

end
