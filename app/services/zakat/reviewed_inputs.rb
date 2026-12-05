require 'json'
require 'date'

module Zakat
  # Operator-managed file, never request parameters. No production values shipped.
  class ReviewedInputs
    def initialize(path: ENV['ZAKAT_REVIEWED_INPUTS_FILE'])
      @data = path.to_s.empty? ? {} : JSON.parse(File.read(path))
    end

    def aggregation(version, date)
      row = @data['aggregation']
      return unless version && row && row['rule_digest'] == version.artifact_digest &&
        reviewed?(row) && row['method'] == 'combine_monetary_wealth_exact_date' && active?(row, date)
      row.fetch('version')
    end

    def months(country)
      Array(@data['months']).filter_map do |row|
        next unless row['country'] == country && reviewed?(row)
        OfficialHijriCalendar::MonthStart.new(country: country, year: row.fetch('year'),
          month: row.fetch('month'), date: Date.iso8601(row.fetch('date')), source: row.fetch('source'))
      end
    end

    private

    def reviewed?(row)
      row['status'] == 'approved' && %w[reviewer reviewed_at source].all? { |k| row[k].is_a?(String) && !row[k].strip.empty? } &&
        Date.iso8601(row['reviewed_at']) <= Date.current
    end

    def active?(row, date)
      Date.iso8601(row.fetch('effective_from')) <= date &&
        (!row['effective_to'] || date < Date.iso8601(row['effective_to']))
    end
  end
end
