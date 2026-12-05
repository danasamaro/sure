require "minitest/autorun"
require_relative "../../../app/services/zakat/auto_classification"
require_relative "../../../app/services/zakat/asset_compatibility"

class ZakatAutoClassificationUnitTest < Minitest::Test
  Auto = Zakat::AutoClassification
  Compatibility = Zakat::AssetCompatibility

  def test_every_suggestion_is_compatible
    Compatibility::KINDS.each_key do |type|
      [nil, "cash", "checking", "savings", "money_market", "hsa", "cd", "unknown"].each do |subtype|
        kind, purpose = Auto.suggest(type: type, subtype: subtype)
        assert Compatibility.valid?(type: type, kind: kind, purpose: purpose), "#{type}/#{subtype}: #{kind}/#{purpose}"
      end
    end
  end

  def test_cash_checking_and_savings_are_distinguished
    assert_equal ["cash", "investment"], Auto.suggest(type: "Depository", subtype: "cash")
    assert_equal ["bank_account", "investment"], Auto.suggest(type: "Depository", subtype: "checking")
    assert_equal ["savings_account", "investment"], Auto.suggest(type: "Depository", subtype: "savings")
  end

  def test_uncertain_assets_are_not_automatically_exempt_or_monetary
    assert_equal "other_vehicle", Auto.suggest(type: "Vehicle").first
    assert_equal "other_property", Auto.suggest(type: "Property").first
    assert_equal "other_asset", Auto.suggest(type: "OtherAsset").first
    assert_equal "other_investment", Auto.suggest(type: "Investment").first
    assert_equal "restricted_cash", Auto.suggest(type: "Depository", subtype: "hsa").first
    assert_equal "other_debt", Auto.suggest(type: "Loan").first
    assert_nil Auto.suggest(type: "Unknown")
  end
end
