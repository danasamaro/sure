require 'minitest/autorun'
require_relative '../../../app/services/zakat/advanced_valuation'
class AdvancedValuationTest < Minitest::Test
  def base
    { ownership_percent: '50', currency: 'ILS', valuation_date: '2026-12-04', source: 'synthetic fixture' }
  end
  def calc(method, **inputs)
    Zakat::AdvancedValuation.call(method: method, inputs: base.merge(inputs))
  end
  def test_gold_fine_weight
    r = calc('physical_gold', net_metal_grams: '200', karat: '21', fine_gold_price_per_gram: '300')
    assert_equal '87.5', r[:owned_fine_gold_grams]
    assert_equal '26250.0', r[:owned_value]
    assert_equal '656.25', r[:illustration_unrounded]
    assert_nil r[:zakat_due]
  end
  def test_trading
    r = calc('trade_shares', market_value: '10000', trade_intent_at_acquisition: true, market_value_verified: true, no_duplicate_valuation: true, company_zakat_not_paid: true)
    assert_equal '125.0', r[:illustration_unrounded]
    assert_nil r[:zakat_due]
  end
  def test_long_term_underlying_only
    r = calc('long_term_shares', attributable_zakatable_assets: '2000', underlying_assets_verified: true, company_zakat_not_paid: true, no_duplicate_valuation: true)
    assert_equal '25.0', r[:illustration_unrounded]
  end
  def test_retirement_cash_only
    r = calc('retirement_cash', owned_cash_before_share: '1000', complete_ownership_verified: true, cash_component_verified: true, no_duplicate_valuation: true)
    assert_equal '12.5', r[:illustration_unrounded]
    assert_nil r[:zakat_due]
  end
  def test_crypto_never_due
    r = calc('crypto_market_value', market_value: '1000', ownership_verified: true, market_value_verified: true, no_duplicate_valuation: true)
    assert_equal 'draft_estimate', r[:status]
    assert_nil r[:zakat_due]
  end
  def test_invalid_inputs
    assert_raises(ArgumentError) { calc('physical_gold', net_metal_grams: '200', karat: '25', fine_gold_price_per_gram: '300') }
    assert_raises(ArgumentError) { calc('trade_shares', market_value: '10000') }
    assert_raises(ArgumentError) { calc('retirement_cash', owned_cash_before_share: '-100', complete_ownership_verified: true, cash_component_verified: true, no_duplicate_valuation: true) }
    assert_raises(ArgumentError) { calc('crypto_market_value', market_value: 'NaN', ownership_verified: true, market_value_verified: true, no_duplicate_valuation: true) }
    assert_raises(ArgumentError) { calc('physical_gold', net_metal_grams: '200', karat: '21', fine_gold_price_per_gram: '300', ownership_percent: '101') }
  end
end
