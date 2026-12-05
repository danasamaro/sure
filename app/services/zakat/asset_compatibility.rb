module Zakat
  # Descriptive categories are not new fiqh rules. Unimplemented kinds remain unresolved.
  module AssetCompatibility
    KINDS = {
      "Depository" => %w[cash bank_account savings_account restricted_cash],
      "Vehicle" => %w[personal_car trade_vehicle other_vehicle],
      "Property" => %w[personal_house rental_property trade_property other_property],
      "OtherAsset" => %w[cash investment_gold personal_jewelry silver investment_jewelry other_asset],
      "Investment" => %w[stocks investment_funds retirement_account bonds other_investment],
      "Crypto" => %w[cryptocurrency stablecoin other_crypto],
      "CreditCard" => %w[credit_card_debt],
      "Loan" => %w[personal_loan_payable mortgage other_debt],
      "OtherLiability" => %w[other_debt]
    }.freeze
    PURPOSES = {
      "cash" => %w[personal_use savings investment other],
      "bank_account" => %w[personal_use savings investment other],
      "savings_account" => %w[savings investment],
      "restricted_cash" => %w[savings investment other],
      "investment_gold" => %w[investment savings],
      "personal_car" => %w[personal_use], "personal_house" => %w[personal_use],
      "personal_jewelry" => %w[personal_use],
      "credit_card_debt" => %w[personal_use other], "personal_loan_payable" => %w[personal_use other],
      "silver" => %w[personal_use savings investment trading other],
      "investment_jewelry" => %w[investment trading],
      "stocks" => %w[investment trading], "investment_funds" => %w[investment savings],
      "retirement_account" => %w[investment savings], "bonds" => %w[investment savings],
      "other_investment" => %w[investment trading other],
      "cryptocurrency" => %w[investment savings trading other], "stablecoin" => %w[investment savings trading other],
      "other_crypto" => %w[investment trading other], "trade_vehicle" => %w[trading],
      "other_vehicle" => %w[investment rental_income other], "rental_property" => %w[rental_income investment],
      "trade_property" => %w[trading], "other_property" => %w[investment other],
      "mortgage" => %w[personal_use investment other], "other_debt" => %w[personal_use investment other],
      "other_asset" => %w[personal_use savings investment trading rental_income other]
    }.freeze
    OPTIONAL_PURPOSE = %w[cash bank_account savings_account credit_card_debt personal_loan_payable].freeze
    LABELS = { "investment_gold" => "Gold (investment / savings)", "personal_jewelry" => "Personal jewelry (gold / silver)",
      "personal_car" => "Personal vehicle", "personal_house" => "Personal property" }.freeze
    module_function
    def kinds(type) = KINDS.fetch(type.to_s, [])
    def label(kind) = LABELS.fetch(kind) { kind.tr('_', ' ').capitalize }
    def valid?(type:, kind:, purpose:, jewelry: false)
      return false unless kinds(type).include?(kind)
      return false if jewelry && kind != "personal_jewelry"
      return OPTIONAL_PURPOSE.include?(kind) if purpose.to_s.empty?
      PURPOSES.fetch(kind).include?(purpose)
    end
  end
end
