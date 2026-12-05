require_relative 'rules/shafii'
require_relative 'asset_rule_catalog'
module Zakat
  class RuleClassifier
    CURRENCIES = %w[ILS JOD USD].freeze
    def initialize(rules: Rules::Shafii.new)
      @rules = rules
    end
    # Explicit zakat category, not an inferred Sure account type.
    def call(kind:, permissible_personal_use: nil)
      category = kind.to_s
      status = @rules.classify(category, permissible_personal_use: permissible_personal_use)
      result = { category: category, status: status }
      result[:reason] = AssetRuleCatalog.review_reason(category) if status == :needs_review
      result
    end
  end
end

