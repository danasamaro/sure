module Zakat
  # Explicit categories for cases that need more evidence or an approved rule.
  # Keeping the reason here does not enable the category in the rule engine.
  module AssetRuleCatalog
    REVIEW_REASONS = {
      "restricted_deposit" => "review_deposit_terms",
      "rental_property" => "review_rental_income",
      "rental_vehicle" => "review_rental_income",
      "resale_property" => "review_trade_intent",
      "resale_vehicle" => "review_trade_intent",
      "trade_inventory" => "review_trade_intent",
      "stocks" => "review_share_basis",
      "investment_fund" => "review_fund_composition",
      "crypto" => "review_crypto_policy",
      "receivable" => "review_receivable_terms",
      "silver" => "review_silver_policy",
      "pension" => "review_pension_access",
      "other_asset" => "review_unknown_asset",
      "other_liability" => "review_liability_terms",
      "personal_jewelry" => "review_jewelry_eligibility"
    }.freeze

    DEFAULT_REASON = "review_unknown_asset".freeze

    def self.review_reason(kind)
      REVIEW_REASONS.fetch(kind, DEFAULT_REASON)
    end
  end
end
