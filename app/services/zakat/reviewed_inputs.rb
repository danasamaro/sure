require 'json'
require 'date'
require 'digest'
require 'bigdecimal'

module Zakat
  # Operator-managed file, never request parameters. No production values shipped.
  class ReviewedInputs
    attr_reader :invalid

    def initialize(path: ENV['ZAKAT_REVIEWED_INPUTS_FILE'])
      @data = path.to_s.empty? ? {} : JSON.parse(File.read(path))
      raise ArgumentError, "Expected a JSON object" unless @data.is_a?(Hash)
      %w[months rates hawl_reviews].each do |key|
        next unless @data.key?(key)
        raise ArgumentError, "#{key} must be an array of objects" unless @data[key].is_a?(Array) && @data[key].all? { |row| row.is_a?(Hash) }
      end
      raise ArgumentError, "aggregation must be an object" if @data.key?("aggregation") && !@data["aggregation"].is_a?(Hash)
      @invalid = false
    rescue SystemCallError, JSON::ParserError, ArgumentError
      @data = {}
      @invalid = true
    end

    def aggregation(version, date)
      row = @data['aggregation']
      return unless version && row && row['rule_digest'] == version.artifact_digest &&
        reviewed?(row) && row['method'] == 'combine_monetary_wealth_exact_date' && active?(row, date)
      value = row.fetch('version')
      value if value.is_a?(String) && !value.strip.empty?
    rescue ArgumentError, KeyError, TypeError, NoMethodError
      @invalid = true
      nil
    end

    def months(country)
      Array(@data['months']).filter_map do |row|
        next unless row['country'] == country && reviewed?(row)
        OfficialHijriCalendar::MonthStart.new(country: country, year: row.fetch('year'),
          month: row.fetch('month'), date: Date.iso8601(row.fetch('date')), source: row.fetch('source'))
      end
    rescue ArgumentError, KeyError, TypeError, NoMethodError
      @invalid = true
      []
    end

    # Only exact, directed, sourced rates explicitly reviewed by the operator.
    def rate(from, to, date)
      rows = Array(@data['rates']).select do |row|
        row['from'] == from && row['to'] == to && row['date'] == date.iso8601
      end
      return unless rows.one? && reviewed?(rows.first)
      row = rows.first
      value = BigDecimal(row.fetch('rate').to_s, exception: false)
      return unless value&.finite? && value.positive?
      { from: from, to: to, date: date, rate: value, source: row.fetch('source') }
    rescue ArgumentError, KeyError, TypeError, NoMethodError
      @invalid = true
      nil
    end

    # Bind an operator review to the exact dated inputs, not just the total.
    # None is permitted only for a reviewed day with no new independent wealth,
    # with verified complete account coverage. Otherwise Hawl stays unresolved.
    def self.acquisition_digest(profile_id:, date:, currency:, version:, policy:, record:, assets:, observation:)
      Digest::SHA256.hexdigest(JSON.generate([profile_id.to_s, date.iso8601, currency,
        version.artifact_digest, policy.id.to_s, record.id.to_s,
        assets.sort_by { |asset| asset.fetch(:id).to_s }, observation.wealth.to_s("F"), observation.nisab.to_s("F")]))
    end

    def acquisition(profile_id:, date:, currency:, version:, policy:, record:, assets:, observation:)
      rows = Array(@data['hawl_reviews']).select do |r|
        r['profile_id'] == profile_id.to_s && r['date'] == date.iso8601 && r['currency'] == currency
      end
      return unless rows.one?
      row = rows.first
      return unless reviewed?(row) && row['complete_account_coverage'] == true && row['rule_digest'] == version.artifact_digest
      expected = self.class.acquisition_digest(profile_id: profile_id, date: date, currency: currency,
        version: version, policy: policy, record: record, assets: assets, observation: observation)
      return unless row['input_digest'] == expected
      case row['acquisition']
      when 'none' then :none
      when 'uncertain_transfer' then :uncertain_transfer
      end
    rescue ArgumentError, KeyError, TypeError, NoMethodError
      @invalid = true
      nil
    end

    private

    def reviewed?(row)
      row['status'] == 'approved' && %w[reviewer reviewed_at source].all? { |k| row[k].is_a?(String) && !row[k].strip.empty? } &&
        Date.iso8601(row['reviewed_at']) <= (Date.respond_to?(:current) ? Date.current : Date.today)
    end

    def active?(row, date)
      Date.iso8601(row.fetch('effective_from')) <= date &&
        (!row['effective_to'] || date < Date.iso8601(row['effective_to']))
    end
  end
end
