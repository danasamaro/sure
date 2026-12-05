require "csv"
require "uri"
require_relative "official_hijri_calendar"

module Zakat
  # Server-managed files only. An operator verifies the announcement before adding a row.
  class OfficialCalendarCsv
    DEFAULT_PATH = "config/zakat/palestine_month_starts.csv".freeze
    HEADERS = %w[country year month date source].freeze
    HOSTS = %w[darifta.ps www.darifta.ps].freeze

    def self.load(path)
      return [] if path.nil? || path.empty?

      table = CSV.read(path, headers: true, encoding: "bom|utf-8")
      raise ArgumentError, "Invalid Zakat calendar columns" unless table.headers == HEADERS

      seen = {}
      table.map do |row|
        country, year, month, date, source = row.fields
        uri = URI.parse(source.to_s)
        key = [ country, Integer(year, 10), Integer(month, 10) ]
        unless country == "PS" && uri.scheme == "https" && HOSTS.include?(uri.host) &&
            uri.userinfo.nil? && uri.path.start_with?("/news/") && !seen[key]
          raise ArgumentError, "Invalid or duplicate Palestinian calendar record"
        end
        seen[key] = true
        unless key[1].positive? && (1..12).cover?(key[2])
          raise ArgumentError, "Invalid Hijri year or month"
        end
        OfficialHijriCalendar::MonthStart.new(country: country, year: key[1], month: key[2],
          date: Date.iso8601(date), source: source)
      end
    end
  end
end
