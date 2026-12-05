module ZakatHelper
  def zakat_money(amount, currency = "ILS")
    return t("zakat.index.unavailable") if amount.nil? || currency.blank?
amount = BigDecimal(amount) if amount.is_a?(String)
    format_money(Money.new(amount, currency))
  end
end
