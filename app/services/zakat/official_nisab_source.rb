require "net/http"
require "nokogiri"
require "date"
require "bigdecimal"
require "uri"

module Zakat
  class OfficialNisabSource
    INDEX_URL = "https://www.darifta.ps/majles/jenesearchdes.php".freeze

    def self.call(date: Date.current)
      Rails.cache.fetch(
        "zakat/official_nisab/v1/#{date.iso8601}",
        expires_in: 6.hours,
        skip_nil: true
      ) do
        decision = fetch_latest(date: date)
        decision && enrich(decision, date: date)
      end
    end

    def self.fetch_latest(date:)
      uri = URI(INDEX_URL)

      response = Net::HTTP.start(
        uri.host, uri.port,
        use_ssl: true,
        open_timeout: 5,
        read_timeout: 8
      ) do |http|
        http.get(uri.request_uri)
      end

      return nil unless response.is_a?(Net::HTTPSuccess)

      parse(response.body, date: date)
    rescue StandardError => e
      Rails.logger.warn(
        "Official Nisab discovery failed: #{e.class}"
      )
      nil
    end


    NEWS_URL = "https://www.darifta.ps/news/jenesearcnews.php".freeze

    def self.enrich(decision, date:)
      url = NEWS_URL + "?" + URI.encode_www_form(
        searchtermh: "نصاب",
        do: "query"
      )

      html = fetch_html(url)
      return decision unless html

      doc = Nokogiri::HTML(html)
      year = decision[:published_on].year

      links = doc.css("a").filter_map do |a|
        title = a.text.strip
        href = a["href"].to_s

        next unless title.include?("نصاب زكاة المال")
        next unless title.match?(/(?<![0-9])#{year}(?![0-9])/)
        next unless href.start_with?("shownew.php?")

        URI.join(url, href).to_s
      end.uniq

      return decision unless links.one?

      article_url = links.first
      article = fetch_html(article_url)
      return decision unless article

      extracted = extract_amount(article, date: date)

      return decision unless extracted
      return decision if extracted[:news_published_on] < decision[:published_on]
      return decision unless extracted[:news_published_on].year == year

      decision.merge(
        extracted,
        news_source: article_url,
        status: "extracted_candidate",
        verified: false
      )
    rescue StandardError => e
      Rails.logger.warn("Official Nisab extraction failed: #{e.class}")
      decision
    end

    def self.extract_amount(html, date:)
      doc = Nokogiri::HTML(html)
      doc.css("script, style").remove

      lines = doc.text.lines.map(&:strip).reject(&:empty?)

      dates = lines.filter_map do |line|
        Date.iso8601(line) if line.match?(/\A\d{4}-\d{2}-\d{2}\z/)
      end.uniq

      return nil unless dates.one?
      return nil if dates.first > date

      text = lines.join(" ")
        .tr("٠١٢٣٤٥٦٧٨٩", "0123456789")
        .delete("\u0640")
        .gsub(/[\u064B-\u065F]/, "")
        .gsub(/\s+/, " ")

      amounts = text.scan(
        /قدر\s+نصاب\s+زكاة\s+المال\s+ب\s*\(\s*([\d,٬]+)\s+دينار\s+أردني\s*\)/
      ).flatten.map do |value|
        BigDecimal(value.delete(",٬"))
      end.uniq

      return nil unless amounts.one?
      return nil unless amounts.first.finite? && amounts.first.positive?

      {
        amount: amounts.first,
        currency: "JOD",
        news_published_on: dates.first,
        adjustable: text.include?("يخضع هذا التقدير للتعديل")
      }
    rescue ArgumentError
      nil
    end

    def self.fetch_html(url)
      uri = URI(url)

      return nil unless uri.scheme == "https"
      return nil unless uri.host == "www.darifta.ps"

      response = Net::HTTP.start(
        uri.host, uri.port,
        use_ssl: true,
        open_timeout: 4,
        read_timeout: 5
      ) do |http|
        http.get(uri.request_uri)
      end

      response.is_a?(Net::HTTPSuccess) ? response.body : nil
    end

    def self.parse(html, date:)
      doc = Nokogiri::HTML(html)

      candidates = doc.css("tr").filter_map do |row|
        title = row.text.gsub(/\s+/, " ").strip

        next unless title.include?("نصاب")
        next unless title.include?("زكاة المال")

        published = title[/\d{4}-\d{2}-\d{2}/]
        next unless published

        published_on = Date.iso8601(published)
        next if published_on > date

        link = row.css("a").find do |a|
          a["href"].to_s.match?(
            /\Ashow\.php\?id=\d+\z/
          )
        end

        next unless link

        {
          title: title,
          published_on: published_on,
          source: URI.join(INDEX_URL, link["href"]).to_s,
          country: "PS",
          authority: "Palestinian Dar Al-Ifta",
          status: "candidate",
          verified: false
        }
      end

      candidates.max_by { |row| row[:published_on] }
    end
  end
end
