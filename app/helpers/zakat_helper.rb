module ZakatHelper
  REASONS = {
    "confirm_auto" => "Review the suggestions and confirm the missing ownership percentages before saving",
    "stale_auto_preview" => "Accounts or settings changed; reopen Auto Classify All and review again",
    "select_assets" => "Select at least one account (maximum 500).",
    "confirm_bulk" => "Confirm replacement of selected classifications and ownership.",
    "invalid_ownership" => "Enter an ownership percentage between 0 and 100.",
    "unsupported_kind" => "Choose a category compatible with the selected account type.",
    "transfer_requires_review" => "A transfer or acquisition requires review before a final calculation.",
    "invalid_reviewed_inputs" => "The operator’s reviewed input file is invalid or unavailable. Contact the administrator; no final amount is available.",
    "incompatible_asset_classification" => "Category or purpose does not match this account type. Review the asset and save a compatible category or Needs review.",
    "zakatable" => "Eligible category under the selected rules; valuation and conditions still required",
    "exempt" => "Excluded: exempt under the selected rules",
    "not_deductible" => "Excluded: debts are not deducted under the selected rules",
    "not_owned" => "Excluded: ownership share is zero",
    "unknown_ownership" => "Ownership share is unknown — enter your ownership percentage",
    "unconfirmed_category" => "Zakat category not confirmed — classify this asset",
    "gold_valuation_requires_review" => "Physical gold requires verified fine weight, purity, valuation and an applicable gold aggregation/Hawl rule; not calculated",
    "needs_review" => "Needs review: no approved rule for this asset kind",
    "negative_balance" => "Negative balance — not counted; review whether it represents a liability",
    "invalid_current_balance" => "Current balance is missing or invalid",
    "invalid_valuation_input" => "Valuation inputs are invalid; review the data and policy",
    "invalid_balance" => "Balance for the valuation date is missing or invalid",
    "unsupported_currency" => "Currency is not supported by the calculation engine",
    "missing_exchange_rate" => "Exchange rate for the valuation date is unavailable",
    "aggregation_policy_required" => "Mixing currencies needs an approved aggregation policy (not yet configured)",
    "missing_accounts" => "No accounts available to assess",
    "missing_nisab" => "No verified Nisab value for this date",
    "unapproved_rules" => "The rule set has not been approved by the team",
    "missing_or_ambiguous_policy" => "No single approved Nisab policy matches your settings",
    "incomplete_daily_history" => "Daily balance history for the Hawl is not available",
    "history_mismatch" => "Hawl history does not match the current valuation",
    "unknown_crossing_date" => "The date wealth reached Nisab is unknown",
    "acquisition_requires_review" => "Wealth acquired during the Hawl needs review",
    "official_calendar_unavailable" => "Official Hijri calendar data is unavailable",
    "anniversary_day_requires_policy" => "Hijri anniversary day needs a policy decision",
    "past_due_valuation_required" => "Hawl completed earlier; a valuation on the due date is required",
    "missing_balance_or_nisab" => "Balance or Nisab missing in Hawl history",
    "unsupported_hawl_policy" => "Hawl policy is not supported",
    "below_nisab" => "Wealth is below Nisab",
    "tracking" => "Hawl in progress",
    "completed" => "Hawl completed"
  }.freeze

  def zakat_reason(code) = REASONS.fetch(code.to_s, code.to_s.humanize)

  def zakat_money(amount, currency)
    return "—" if amount.nil?
    digits = Zakat::CurrencyConverter::MINOR_UNITS[currency.to_s]
    digits ? Money.new(amount, currency).format(precision: digits) : Money.new(amount, currency).format
  rescue StandardError
    "#{amount.to_d.to_s('F')} #{currency}"
  end

  def zakat_option_label(option)
    label = { "shafii" => "Shafi’i", "hanafi" => "Hanafi", "maliki" => "Maliki", "hanbali" => "Hanbali" }.fetch(option.key.to_s) do
      option.key.to_s.match?(/\A[A-Z]{3}\z/) ? option.key : option.key.to_s.humanize
    end
    option.supported ? label : "#{label} (Coming soon)"
  end
end
