require 'bigdecimal'
require 'date'

module Zakat
  # Valuation proposals only: not a fatwa, not an approved classification,
  # not an input to the payable engine. Monetary values must be decimal strings.
  class AdvancedValuation
    def self.allowed_methods(type)
      { 'OtherAsset' => %w[physical_gold], 'Investment' => %w[trade_shares long_term_shares investment_fund retirement_cash], 'Crypto' => %w[crypto_market_value], 'Property' => %w[trade_property], 'Vehicle' => %w[trade_vehicle] }.fetch(type, [])
    end

    def self.call(method:, inputs:)
      new.call(method: method, inputs: inputs)
    end

    def call(method:, inputs:)
      raise ArgumentError, 'Expected input object' unless inputs.is_a?(Hash)
      i = inputs.transform_keys(&:to_sym)
      share = number(i.fetch(:ownership_percent), max: 100) / 100
      currency = i.fetch(:currency)
      raise ArgumentError, 'Unsupported currency' unless %w[ILS JOD USD EUR GBP].include?(currency)
      date = Date.iso8601(i.fetch(:valuation_date))
      raise ArgumentError, 'Valuation source required' if i.fetch(:source).to_s.strip.empty?
      weight = nil
      case method.to_s
      when 'physical_gold'
        weight = number(i.fetch(:net_metal_grams)) * number(i.fetch(:karat), min: 1, max: 24) / 24 * share
        base = weight * number(i.fetch(:fine_gold_price_per_gram), positive: true)
        formula = 'net metal grams × karat / 24 × ownership × fine gold price per gram'
      when 'trade_shares', 'trade_property', 'trade_vehicle'
        confirm(i, :trade_intent_at_acquisition)
        confirm(i, :market_value_verified)
        confirm(i, :no_duplicate_valuation)
        confirm(i, :company_zakat_not_paid) if method.to_s == 'trade_shares'
        base = number(i.fetch(:market_value)) * share
        formula = 'verified market value × ownership'
      when 'long_term_shares', 'investment_fund'
        confirm(i, :underlying_assets_verified)
        confirm(i, :company_zakat_not_paid)
        confirm(i, :no_duplicate_valuation)
        base = number(i.fetch(:attributable_zakatable_assets)) * share
        formula = 'verified attributable eligible underlying assets × ownership'
      when 'retirement_cash'
        confirm(i, :complete_ownership_verified)
        confirm(i, :cash_component_verified)
        confirm(i, :no_duplicate_valuation)
        base = number(i.fetch(:owned_cash_before_share)) * share
        formula = 'verified owned cash component × ownership'
      when 'crypto_market_value'
        confirm(i, :ownership_verified)
        confirm(i, :market_value_verified)
        confirm(i, :no_duplicate_valuation)
        base = number(i.fetch(:market_value)) * share
        formula = 'verified market value × ownership (hypothetical only; crypto ruling unresolved)'
      else
        raise ArgumentError, 'Unsupported valuation method'
      end
      { status: 'draft_estimate', method: method.to_s, currency: currency, valuation_date: date.iso8601,
        source: i[:source], owned_fine_gold_grams: weight&.to_s('F'), owned_value: base.to_s('F'),
        illustration_unrounded: (base * BigDecimal('0.025')).to_s('F'), formula: formula,
        zakat_due: nil, requirements: ['applicable approved rule', 'Nisab and Hawl evidence', 'aggregation policy where applicable', 'review of source data'] }
    rescue KeyError, TypeError => e
      raise ArgumentError, "Missing or invalid evidence: #{e.message}"
    end

    private

    def confirm(inputs, key)
      raise ArgumentError, "Requires #{key}" unless inputs[key] == true
    end

    def number(value, min: 0, max: nil, positive: false)
      raise ArgumentError, 'Use decimal strings or integers' unless value.is_a?(String) || value.is_a?(Integer) || value.is_a?(BigDecimal)
      d = BigDecimal(value.to_s, exception: false)
      raise ArgumentError, 'Invalid numeric evidence' unless d&.finite? && d >= min && (!max || d <= max) && (!positive || d.positive?)
      d
    end
  end
end
