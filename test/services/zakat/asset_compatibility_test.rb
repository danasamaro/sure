require "minitest/autorun"
require_relative "../../../app/services/zakat/asset_compatibility"

class ZakatAssetCompatibilityTest < Minitest::Test
  def valid(type, kind, purpose, jewelry = false)
    Zakat::AssetCompatibility.valid?(type: type, kind: kind, purpose: purpose, jewelry: jewelry)
  end
  def test_vehicle_cannot_be_cash_or_investment_personal_car
    refute valid("Vehicle", "cash", "investment")
    refute valid("Vehicle", "personal_car", "investment")
    assert valid("Vehicle", "personal_car", "personal_use")
  end
  def test_jewelry_is_conditional
    refute valid("Depository", "bank_account", "savings", true)
    assert valid("OtherAsset", "personal_jewelry", "personal_use", true)
  end
  def test_unsupported_investments_remain_unresolved
    assert_includes Zakat::AssetCompatibility.kinds("Investment"), "stocks"
    assert valid("Investment", "stocks", "investment")
    refute valid("Crypto", "cash", "investment")
    refute valid("Loan", "cash", "savings")
  end
  def test_expanded_categories_and_purposes
    assert valid("OtherAsset", "investment_gold", "investment")
    assert valid("OtherAsset", "silver", "savings")
    assert valid("OtherAsset", "investment_jewelry", "trading")
    assert valid("Property", "rental_property", "rental_income")
    assert valid("Crypto", "stablecoin", "savings")
    assert valid("OtherLiability", "other_debt", "other")
    refute valid("OtherAsset", "investment_gold", "personal_use")
    refute valid("Crypto", "stablecoin", "investment", true)
    refute valid("Investment", "stocks", nil)
  end
  def test_monetary_and_debt_categories
    assert valid("Depository", "bank_account", nil)
    assert valid("Depository", "savings_account", "savings")
    assert valid("CreditCard", "credit_card_debt", nil)
    refute valid("Property", "personal_house", nil)
  end
end
