require "test_helper"

class Zakat::InvestmentPreviewTest < ActiveSupport::TestCase
  AccountStub = Struct.new(:classification, :balance, :currency)
  Evidence = Struct.new(:evidence_status, :fraction)

  test "assumes unclassified assets but preserves confirmed exemptions and excludes liabilities" do
    rows = [
      row("asset", 1000, "USD"),
      row("asset", 500, "USD", :exempt, Evidence.new("confirmed")),
      row("liability", 300, "USD"),
      row("asset", 200, "JOD", :zakatable, Evidence.new("confirmed"), Evidence.new("confirmed", BigDecimal("0.5")))
    ]
    preview = Zakat::InvestmentPreview.new(rows)
    assert_equal BigDecimal("25"), preview.totals["USD"][:estimate]
    assert_equal BigDecimal("2.5"), preview.totals["JOD"][:estimate]
    assert_nil preview.entries[1].amount
    assert_nil preview.entries[2].amount
  end

  private
    def row(type, balance, currency, status = :needs_review, asset = nil, ownership = nil)
      Zakat::AssetOverview::Row.new(account: AccountStub.new(type, balance, currency), status: status, asset: asset, ownership: ownership)
    end
end
