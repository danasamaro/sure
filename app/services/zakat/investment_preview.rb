module Zakat
  # A read-only scenario, never an assessment or confirmed classification.
  class InvestmentPreview
    Entry = Struct.new(:row, :assumed, :amount, :reason, keyword_init: true)
    attr_reader :entries, :totals

    def initialize(rows)
      @entries = rows.map { |row| entry_for(row) }
      @totals = @entries.select { |entry| entry.amount }.group_by { |entry| entry.row.account.currency }.transform_values do |entries|
        wealth = entries.sum(BigDecimal("0"), &:amount)
        { wealth: wealth, estimate: wealth * Rules::Shafii.new.rate }
      end
    end

    private
      def entry_for(row)
        account = row.account
        assumed = row.asset&.evidence_status != "confirmed"
        return Entry.new(row: row, assumed: false, reason: "Liability or unknown account classification") unless account.classification == "asset"
        return Entry.new(row: row, assumed: false, reason: "Existing classification preserved") unless assumed || row.status == :zakatable
        balance = BigDecimal(account.balance.to_s, exception: false)
        return Entry.new(row: row, assumed: assumed, reason: "Missing or invalid balance") unless balance&.finite? && balance >= 0
        fraction = row.ownership&.evidence_status == "confirmed" ? row.ownership.fraction : BigDecimal("1")
        return Entry.new(row: row, assumed: assumed, reason: "Invalid ownership") unless fraction&.between?(0, 1)
        Entry.new(row: row, assumed: assumed, amount: balance * fraction,
          reason: assumed ? "Hypothetical investment" : "Existing zakatable classification")
      end
  end
end
