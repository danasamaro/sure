# Generate DRAFT directed quotes from one dated ILS representative fixing.
# CSV columns: date,currency,ils_per_unit,source,fixing. No network or DB writes.
require 'csv'
require 'json'
require 'date'
require 'bigdecimal'
begin
  currencies = %w[ILS USD JOD EUR GBP]
  rows = CSV.read(ARGV.fetch(0), headers: true).map(&:to_h)
  raise ArgumentError, 'No FX rows' if rows.empty?
  result = rows.group_by { |r| Date.iso8601(r.fetch('date')) }.flat_map do |date, group|
    raise ArgumentError, 'Mixed or missing fixing provenance' unless group.map { |r| [r['source'], r['fixing']] }.uniq.one? && %w[source fixing].all? { |k| !group.first[k].to_s.strip.empty? }
    rates = {'ILS' => BigDecimal('1')}
    group.each do |r|
      c = r.fetch('currency')
      raise ArgumentError, 'Unsupported or duplicate currency' unless currencies.include?(c) && !rates.key?(c)
      v = BigDecimal(r.fetch('ils_per_unit').to_s, exception: false)
      raise ArgumentError, 'Invalid rate' unless v&.finite? && v.positive?
      rates[c] = v
    end
    rates.keys.permutation(2).map do |from,to|
      {from: from, to: to, date: date.iso8601, rate: (rates[from] / rates[to]).round(18).to_s('F'), source: group.first['source'], fixing: group.first['fixing'], status: 'draft', reviewer: nil, reviewed_at: nil}
    end
  end
  puts JSON.pretty_generate({rates: result})
rescue ArgumentError, KeyError, IndexError, SystemCallError, CSV::MalformedCSVError => e
  warn "Not generated: #{e.message}"
  exit 1
end
