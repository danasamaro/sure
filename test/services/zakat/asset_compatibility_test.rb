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
    assert_empty Zakat::AssetCompatibility.kinds("Investment")
    refute valid("Crypto", "cash", "investment")
    refute valid("Loan", "cash", "savings")
  end
  def test_monetary_and_debt_categories
    assert valid("Depository", "bank_account", nil)
    assert valid("Depository", "savings_account", "savings")
    assert valid("CreditCard", "credit_card_debt", nil)
    refute valid("Property", "personal_house", nil)
  end
end
