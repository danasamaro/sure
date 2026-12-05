require "minitest/autorun"
require_relative "../../../app/services/zakat/calculator"
require_relative "../../../app/services/zakat/history_reader"

class ZakatHistoryReaderTest < Minitest::Test
  Account = Struct.new(:id, :currency)
  Classification = Struct.new(:kind, :details, :effective_from, :effective_to)
  Ownership = Struct.new(:fraction, :effective_from, :effective_to)
  Balance = Struct.new(:end_balance)

  def test_preserves_missing_days_and_reconstructs_confirmed_ownership
    date = Date.new(2026, 6, 1)
    account = Account.new("cash", "ILS")
    reader = Zakat::HistoryReader.new(converter: Zakat::CurrencyConverter.new, date: date, currency: "ILS",
      classifier: Zakat::RuleClassifier.new(rules: Zakat::Rules::Shafii.new), aggregation_policy: nil)
    result = reader.call(accounts: [account],
      asset_records: { "cash" => [Classification.new("cash", {}, date - 4, nil)] },
      ownerships: { "cash" => [Ownership.new(BigDecimal("0.5"), date - 4, nil)] },
      balances: { ["cash", date - 3, "ILS"] => [Balance.new(40_000)], ["cash", date - 2, "ILS"] => [Balance.new(80_000)],
        ["cash", date, "ILS"] => [Balance.new(80_000)] },
      threshold: ->(_day) { 30_600 })
    assert_equal [20_000, 40_000, nil, 40_000], result[:history].map(&:wealth)
    assert_equal :unknown, result[:history][1].acquisition
    assert_equal false, result[:history_starts_at_crossing]
  end
end
