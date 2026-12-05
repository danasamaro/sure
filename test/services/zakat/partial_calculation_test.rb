require "minitest/autorun"
require_relative "../../../app/services/zakat/calculator"
require_relative "../../../app/services/zakat/official_hijri_calendar"
require_relative "../../../app/services/zakat/investment_preview"

class ZakatPartialCalculationTest < Minitest::Test
  AccountStub = Struct.new(:classification, :balance, :currency)
  Evidence = Struct.new(:evidence_status, :fraction)
  Row = Struct.new(:account, :asset, :ownership, :status)

  def setup
    @date = Date.new(2026, 6, 1)
    @asset = { id: "confirmed", kind: "bank_account", balance: "9950", fraction: "1", currency: "USD" }
    @threshold = { unit: "published_threshold", amount: 8000, currency: "USD", source_ref: "TEST_ONLY" }
    @calendar = Zakat::OfficialHijriCalendar.new(country: "PS", month_starts: [])
  end

  def calculate(assets, threshold: @threshold, history: [], currency: "USD", policy: nil)
    converter = Zakat::CurrencyConverter.new(rate_lookup: ->(*args) { nil })
    Zakat::Calculator.new(calendar: @calendar, converter: converter, aggregation_policy: policy).call(
      assets: assets, date: @date, currency: currency, threshold: threshold, history: history)
  end

  def test_partial_valuation_keeps_amount_without_claiming_due_or_nisab
    result = calculate([@asset, { id: "unknown", problem: "unconfirmed_category" }])
    assert_equal 9950, result[:confirmed_subtotal]
    assert_equal BigDecimal("248.75"), result[:illustrative_subtotal_estimate]
    assert_equal 1, result[:included_count]
    assert_equal 1, result[:unresolved_count]
    assert_nil result[:zakatable_wealth]
    assert_nil result[:nisab_met]
    assert_nil result[:zakat_due]
    assert_equal "needs_review", result[:status]
  end

  def test_no_counted_assets_does_not_display_false_zero
    result = calculate([{ id: "unknown", problem: "unconfirmed_category" }])
    assert_nil result[:confirmed_subtotal]
    assert_nil result[:illustrative_subtotal_estimate]
    assert_nil result[:zakat_due]
  end

  def test_missing_rate_or_policy_never_mixes_original_currencies
    foreign = @asset.merge(id: "foreign", currency: "JOD", balance: 10_000)
    [nil, "TEST_ONLY"].each do |policy|
      result = calculate([@asset, foreign], policy: policy)
      assert_equal 9950, result[:confirmed_subtotal]
      assert_equal 1, result[:unresolved_count]
      assert_nil result[:zakat_due]
      assert_nil result[:nisab_met]
    end
  end

  def test_missing_nisab_keeps_subtotal_but_no_payable_amount
    result = calculate([@asset], threshold: nil)
    assert_equal 9950, result[:confirmed_subtotal]
    assert_equal 9950, result[:zakatable_wealth]
    assert_nil result[:estimated_zakat]
    assert_nil result[:zakat_due]
    assert_includes result[:reasons], "missing_nisab"
  end

  def test_transfer_review_is_not_bypassed_when_below_nisab
    history = [Zakat::HawlCalculator::Observation.new(date: @date, wealth: 500, nisab: 8000, acquisition: :uncertain_transfer)]
    result = calculate([@asset.merge(balance: 500)], history: history)
    assert_includes result[:reasons], "transfer_requires_review"
    assert_nil result[:zakat_due]
  end

  def preview_row(balance, currency: "USD", classification: "asset", status: :zakatable, confirmed: true, share: "1")
    Row.new(AccountStub.new(classification, balance, currency), confirmed ? Evidence.new("confirmed") : nil,
      share.nil? ? nil : Evidence.new("confirmed", share), status)
  end

  def test_confirmed_preview_does_not_assume_missing_ownership_or_categories
    rows = [preview_row(9950), preview_row(1000, share: nil), preview_row(3000, confirmed: false),
      preview_row(4000, status: :exempt), preview_row(5000, classification: "liability"),
      preview_row(1000, currency: "JOD", share: "0.5"), preview_row(nil), preview_row(1000, status: :needs_review)]
    confirmed = Zakat::InvestmentPreview.new(rows, mode: :confirmed)
    assert_equal 9950, confirmed.totals["USD"][:wealth]
    assert_equal BigDecimal("248.75"), confirmed.totals["USD"][:estimate]
    assert_equal 500, confirmed.totals["JOD"][:wealth]
    assert_equal 1, confirmed.totals["USD"][:count]
    assert_nil confirmed.entries[1].amount
    assert_nil confirmed.entries[2].amount
    assert_nil confirmed.entries[6].amount
    assert_nil confirmed.entries[7].amount
    hypothetical = Zakat::InvestmentPreview.new(rows)
    assert_equal 13_950, hypothetical.totals["USD"][:wealth]
    assert hypothetical.entries[1].ownership_assumed
    assert hypothetical.entries[2].assumed
    assert_nil hypothetical.entries[3].amount
    assert_nil hypothetical.entries[4].amount
    assert_nil hypothetical.entries[7].amount
  end

  def test_preview_rejects_invalid_balances_shares_and_currency
    rows = [preview_row(-10), preview_row("NaN"), preview_row(10, share: "1.01"),
      preview_row(10, share: "NaN"), preview_row(10, currency: ""), preview_row(10, share: "0")]
    preview = Zakat::InvestmentPreview.new(rows, mode: :confirmed)
    assert_equal 0, preview.totals["USD"][:wealth]
    assert_equal 1, preview.totals["USD"][:count]
    assert preview.entries[0..4].all? { |e| e.amount.nil? }
  end
end
