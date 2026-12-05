module ZakatHelper
  REASONS = {
    "incompatible_asset_classification" => "Category or purpose does not match this account type. Review the asset and save a compatible category or Needs review.",
    "zakatable" => "Counted: confirmed owned monetary balance",
    "exempt" => "Excluded: exempt under the selected rules",
    "not_deductible" => "Excluded: debts are not deducted under the selected rules",
    "not_owned" => "Excluded: ownership share is zero",
    "unknown_ownership" => "Ownership share is unknown — enter your ownership percentage",
    "unconfirmed_category" => "Zakat category not confirmed — classify this asset",
    "needs_review" => "Needs review: no approved rule for this asset kind",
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

  def zakat_money(amount, currency = "ILS")
    return t("zakat.index.unavailable") if amount.nil? || currency.blank?
    amount = BigDecimal(amount) if amount.is_a?(String)
    format_money(Money.new(amount, currency))
  end

  def zakat_option_label(option)
    label = { "shafii" => "Shafi’i", "hanafi" => "Hanafi", "maliki" => "Maliki", "hanbali" => "Hanbali" }.fetch(option.key.to_s) do
      option.key.to_s.match?(/\A[A-Z]{3}\z/) ? option.key : option.key.to_s.humanize
    end
    option.supported ? label : "#{label} (Coming soon)"
  end
end
