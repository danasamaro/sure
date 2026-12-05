require "net/http"
require "json"
require "bigdecimal"
require "time"

module Zakat
  class ReferenceGold
    ENDPOINT = "https://api.gold-api.com/price/XAU".freeze
    GRAMS_PER_OUNCE = BigDecimal("31.1034768")
    NISAB_GRAMS = BigDecimal("85")
    MAX_AGE = 4 * 24 * 60 * 60

    def self.call
      Rails.cache.fetch("zakat/reference_gold/v1",
        expires_in: 15.minutes, skip_nil: true) do
        fetch_quote
      end
    end

    def self.fetch_quote
      uri = URI(ENDPOINT)

      response = Net::HTTP.start(
        uri.host, uri.port,
        use_ssl: true,
        open_timeout: 4,
        read_timeout: 5
      ) do |http|
        http.get(uri.request_uri)
      end

      return nil unless response.is_a?(Net::HTTPSuccess)

      data = JSON.parse(response.body, decimal_class: BigDecimal)

      return nil unless data["symbol"] == "XAU"
      return nil unless data["currency"] == "USD"

      price = BigDecimal(data.fetch("price").to_s)
      updated_at = Time.iso8601(data.fetch("updatedAt"))

      return nil unless price.finite? && price.positive?
      return nil if updated_at > Time.current + 5.minutes
      return nil if Time.current - updated_at > MAX_AGE

      per_gram = price / GRAMS_PER_OUNCE

      {
        currency: "USD",
        price_per_ounce: price,
        price_per_gram: per_gram,
        nisab: per_gram * NISAB_GRAMS,
        updated_at: updated_at,
        source: ENDPOINT,
        verified: false
      }
    rescue StandardError => e
      Rails.logger.warn("Zakat gold quote unavailable: #{e.class}")
      nil
    end
  end
end
