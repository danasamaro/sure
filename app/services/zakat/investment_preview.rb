require "bigdecimal"
require_relative "rules/shafii"
require_relative "amount_breakdown"
require_relative "../../models/zakat/currency_converter"

module Zakat
  # Read-only current account snapshot; never used to satisfy dated assessments.
  class InvestmentPreview
    Entry = Struct.new(:row, :assumed, :amount, :reason, :currency, :ownership_assumed, :balance, :fraction, :estimate, :rate, keyword_init: true)
    attr_reader :entries, :totals, :mode

    def initialize(rows, mode: :investment)
      raise ArgumentError, "Invalid preview mode" unless %i[investment confirmed].include?(mode)
      @mode = mode
      @entries = rows.map { |row| entry_for(row) }
      @totals = @entries.select { |entry| !entry.amount.nil? }.group_by(&:currency).sort.to_h.transform_values do |entries|
        wealth = entries.sum(BigDecimal("0"), &:amount)
        rate = Rules::Shafii.new.rate
        digits = precision_for(entries.first.currency)
        allocated = AmountBreakdown.allocate(entries.map(&:amount), rate: rate, digits: digits)
        entries.zip(allocated).each { |entry, amount| entry.estimate = amount }
        { wealth: wealth, estimate: allocated.sum(BigDecimal("0")), count: entries.size }
      end
    end

    private
      def precision_for(currency)
        return CurrencyConverter::MINOR_UNITS[currency] if CurrencyConverter::MINOR_UNITS.key?(currency)
        return unless defined?(Money::Currency)
        Money::Currency.new(currency).default_precision
      rescue ArgumentError
        nil
      end

      def entry_for(row)
        account = row.account
        currency = account.currency.to_s.upcase
        confirmed = row.asset&.evidence_status == "confirmed"
        reason = row.respond_to?(:reason) ? row.reason : nil
        disputed = row.asset&.evidence_status == "disputed" || row.ownership&.evidence_status == "disputed"
        eligible = confirmed && (row.status == :zakatable || reason == "unknown_ownership")
        # Include saved unsupported investment kinds only as explicit hypothetical values.
        unresolved = confirmed && row.status == :needs_review && reason == "needs_review"
        assumed = mode == :investment && (!confirmed || unresolved) && !disputed
        entry = Entry.new(row: row, assumed: assumed, currency: currency, ownership_assumed: false)
        unless account.classification == "asset"
          entry.reason = row.status == :not_deductible ? "Excluded liability under selected draft rules" : "Liability or unknown account classification — not calculated"
          return entry
        end
        personal_or_property = row.asset.respond_to?(:purpose) && row.asset.purpose == "personal_use"
        property_type = account.respond_to?(:accountable_type) && %w[Property Vehicle].include?(account.accountable_type)
        if assumed && (personal_or_property || property_type)
          entry.assumed = false
          entry.reason = "Property or vehicle use requires review — not assumed to be investment"
          return entry
        end
        unless !disputed && (assumed || eligible)
          entry.reason = if disputed
            "Disputed evidence — not calculated"
          elsif reason == "negative_balance" || reason == "invalid_current_balance"
            "Missing or negative current balance — not calculated"
          elsif confirmed && row.status == :exempt
            "Exempt under selected draft rules"
          elsif confirmed && row.status == :needs_review
            "Needs review — not calculated"
          else
            "Category not confirmed — not calculated"
          end
          return entry
        end
        unless /\A[A-Z]{3}\z/.match?(currency) && precision_for(currency).is_a?(Integer)
          entry.reason = "Missing or invalid currency"
          return entry
        end
        balance = BigDecimal(account.balance.to_s, exception: false)
        unless balance&.finite? && balance >= 0
          entry.reason = "Missing or invalid balance"
          return entry
        end
        if row.ownership&.evidence_status == "confirmed"
          fraction = BigDecimal(row.ownership.fraction.to_s, exception: false)
        elsif mode == :investment
          fraction = BigDecimal("1")
          entry.ownership_assumed = true
        else
          entry.reason = "Ownership not confirmed"
          return entry
        end
        unless fraction&.finite? && fraction.between?(0, 1)
          entry.reason = "Invalid ownership"
          return entry
        end
        entry.balance = balance
        entry.fraction = fraction
        entry.rate = Rules::Shafii.new.rate
        entry.amount = balance * fraction
        entry.reason = assumed ? "Hypothetical investment" : "Existing zakatable classification"
        entry
      end
  end
end
