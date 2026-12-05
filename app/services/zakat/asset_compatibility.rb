module Zakat
  # Conservative compatibility policy, not a new fiqh rule. Unsupported products stay unresolved.
  module AssetCompatibility
    KINDS = {
      "Depository" => %w[cash bank_account savings_account],
      "Vehicle" => %w[personal_car], "Property" => %w[personal_house],
      "OtherAsset" => %w[cash investment_gold personal_jewelry],
      "CreditCard" => %w[credit_card_debt], "Loan" => %w[personal_loan_payable]
    }.freeze
    PURPOSES = {
      "cash" => %w[personal_use savings investment other],
      "bank_account" => %w[personal_use savings investment other],
      "savings_account" => %w[savings investment],
      "investment_gold" => %w[investment savings],
      "personal_car" => %w[personal_use], "personal_house" => %w[personal_use],
      "personal_jewelry" => %w[personal_use],
      "credit_card_debt" => %w[personal_use other], "personal_loan_payable" => %w[personal_use other]
    }.freeze
    module_function
    def kinds(type) = KINDS.fetch(type.to_s, [])
    def valid?(type:, kind:, purpose:, jewelry: false)
      return false unless kinds(type).include?(kind)
      return false if jewelry && kind != "personal_jewelry"
      return false if %w[personal_car personal_house personal_jewelry investment_gold].include?(kind) && purpose.to_s.empty?
      purpose.to_s.empty? || PURPOSES.fetch(kind).include?(purpose)
    end
  end
end
