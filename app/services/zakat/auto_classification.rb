module Zakat
  # Suggestions describe Sure account types, never infer personal use, gold purity,
  # legal ownership, or a religious ruling from account names.
  module AutoClassification
    module_function

    def suggest(type:, subtype: nil)
      case type.to_s
      when "Depository"
        case subtype.to_s
        when "cash" then ["cash", "investment"]
        when "savings", "money_market" then ["savings_account", "investment"]
        when "hsa", "cd" then ["restricted_cash", "investment"]
        when "checking", "" then ["bank_account", "investment"]
        else ["restricted_cash", "investment"]
        end
      when "Investment" then ["other_investment", "investment"]
      when "Crypto" then ["cryptocurrency", "investment"]
      when "Vehicle" then ["other_vehicle", "investment"]
      when "Property" then ["other_property", "investment"]
      when "OtherAsset" then ["other_asset", "investment"]
      when "CreditCard" then ["credit_card_debt", "other"]
      when "Loan" then ["other_debt", "other"]
      when "OtherLiability" then ["other_debt", "other"]
      end
    end
  end
end
