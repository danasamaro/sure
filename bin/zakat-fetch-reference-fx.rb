# Read-only export of official quotes for operator review; never approves rates.
require_relative '../app/services/zakat/reference_fx'
begin
  fixing = Zakat::ReferenceFx.fetch
  rows = fixing.rates.keys.permutation(2).map do |from,to|
    {from: from, to: to, date: fixing.date.iso8601,
      rate: fixing.convert(1,from,to,as_of:fixing.date).round(18).to_s('F'),
      source: Zakat::ReferenceFx::URL, fixing: fixing.published_at.iso8601,
      status: 'draft', reviewer: nil, reviewed_at: nil}
  end
  puts JSON.pretty_generate({rates:rows})
rescue StandardError => e
  warn "Reference FX unavailable: #{e.class}"
  exit 1
end
