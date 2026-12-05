require "minitest/autorun"
require_relative "../../../app/services/zakat/calculator"

class ZakatAssetRuleCatalogTest < Minitest::Test
  def test_reviewed_for_research_does_not_mean_calculation_is_approved
    classifier = Zakat::RuleClassifier.new
    Zakat::AssetRuleCatalog::REVIEW_REASONS.each do |kind, reason|
      assert_equal({ category: kind, status: :needs_review, reason: reason }, classifier.call(kind: kind))
    end
    assert_equal "review_unknown_asset", classifier.call(kind: "unrecognized")[:reason]
  end

  def test_current_rules_still_determine_supported_and_exempt_categories
    classifier = Zakat::RuleClassifier.new
    assert_equal :zakatable, classifier.call(kind: "cash")[:status]
    assert_equal :exempt, classifier.call(kind: "personal_car")[:status]
    assert_equal :exempt, classifier.call(kind: "personal_jewelry", permissible_personal_use: true)[:status]
    assert_equal :not_deductible, classifier.call(kind: "credit_card_debt")[:status]
  end

  def test_share_and_rental_categories_block_the_amount_for_distinct_reasons
    calculator = Zakat::Calculator.new(calendar: nil)
    assets = %w[stocks rental_property].map { |kind| { id: kind, kind: kind } }
    result = calculator.call(assets: assets, date: Date.new(2026, 5, 22), currency: "ILS", threshold: nil)
    assert_nil result[:zakat_due]
    assert_equal %w[review_share_basis review_rental_income], result[:reasons]
  end
end
