require "bigdecimal"

module Zakat
  # Allocate the rounded group total by largest remainder. Stable ties use the
  # supplied order. No row is silently rounded into a different group/currency.
  module AmountBreakdown
    module_function
    def allocate(values, rate:, digits:)
      scale = 10 ** digits
      raw = values.map { |v| v * rate * scale }
      units = raw.map(&:floor)
      target = raw.sum(BigDecimal("0")).round(0, :half_up).to_i
      order = raw.each_index.sort_by { |i| [-(raw[i] - units[i]), i] }
      order.first(target - units.sum).each { |i| units[i] += 1 }
      units.map { |v| BigDecimal(v.to_s) / scale }
    end
  end
end
