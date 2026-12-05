require 'json'
require 'net/http'
require 'date'
require 'time'
require 'bigdecimal'
module Zakat
  # Reference estimates only; never satisfies the approved payable-rate gate.
  class ReferenceFx
    URL = 'https://www.boi.org.il/PublicApi/GetExchangeRates'.freeze
    CURRENCIES = %w[ILS USD JOD EUR GBP].freeze
    def self.fetch
      uri = URI(URL)
      response = Net::HTTP.start(uri.host, uri.port, use_ssl: true, open_timeout: 3, read_timeout: 3) { |h| h.get(uri.request_uri, {'Accept'=>'application/json'}) }
      raise ArgumentError, 'Reference FX unavailable' unless response.is_a?(Net::HTTPSuccess)
      new(response.body)
    end
    attr_reader :date, :published_at, :rates
    def initialize(json)
      rows = JSON.parse(json, decimal_class: BigDecimal).fetch('exchangeRates')
      @rates = {'ILS'=>BigDecimal('1')}
      times = []
      rows.each do |r|
        c = r.fetch('key')
        next unless CURRENCIES.include?(c) && c != 'ILS'
        raise ArgumentError, 'Duplicate quote' if @rates.key?(c)
        value = BigDecimal(r.fetch('currentExchangeRate').to_s)
        unit = BigDecimal(r.fetch('unit').to_s)
        raise ArgumentError, 'Invalid quote' unless value.finite? && value.positive? && unit.finite? && unit.positive?
        @rates[c] = value / unit
        times << Time.iso8601(r.fetch('lastUpdate')).utc
      end
      raise ArgumentError, 'Incomplete or mixed fixing' unless @rates.keys.sort == CURRENCIES.sort && times.uniq.one?
      @published_at = times.first
      @date = @published_at.to_date
    end
    def convert(amount, from, to, as_of:)
      raise ArgumentError, 'Stale or future fixing' unless (as_of - date).between?(0, 3)
      v = BigDecimal(amount.to_s)
      raise ArgumentError, 'Invalid amount' unless v.finite? && v >= 0
      v * rates.fetch(from) / rates.fetch(to)
    end
    def summarize(totals, currency:, as_of:)
      raise ArgumentError, "No eligible balances" if totals.empty?
      rows = totals.map do |from, total|
        wealth = BigDecimal(total.fetch(:wealth).to_s)
        converted = convert(wealth, from, currency, as_of: as_of)
        {from: from, wealth: wealth, rate: convert(1, from, currency, as_of: as_of), converted: converted}
      end
      wealth = rows.sum(BigDecimal('0')) { |row| row[:converted] }
      {rows: rows, currency: currency, wealth: wealth, estimate: (wealth * BigDecimal('0.025')).round(currency == 'JOD' ? 3 : 2, BigDecimal::ROUND_HALF_UP), date: date, published_at: published_at}
    end
  end
end
