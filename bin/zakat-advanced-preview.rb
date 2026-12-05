require 'json'
require_relative '../app/services/zakat/advanced_valuation'
begin
  data = JSON.parse(File.read(ARGV.fetch(0)))
  puts JSON.pretty_generate(Zakat::AdvancedValuation.call(method: data.fetch('method'), inputs: data.fetch('inputs')))
rescue ArgumentError, KeyError, IndexError, SystemCallError, JSON::ParserError => e
  warn "Not calculated: #{e.message}"
  exit 1
end
