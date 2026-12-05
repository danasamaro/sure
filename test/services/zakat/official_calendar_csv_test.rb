require "minitest/autorun"
require "tempfile"
require_relative "../../../app/services/zakat/official_calendar_csv"

class ZakatOfficialCalendarCsvTest < Minitest::Test
  HEADER = "country,year,month,date,source\n"
  ROW = "PS,1447,12,2026-05-18,https://www.darifta.ps/news/shownew.php?id=test\n"

  def test_import_keeps_the_source_reference
    with_csv(ROW) do |path|
      record = Zakat::OfficialCalendarCsv.load(path).first
      assert_equal Date.new(2026, 5, 18), record.date
      assert_equal "PS", record.country
      assert_match(/darifta\.ps/, record.source)
    end
  end

  def test_rejects_duplicates_and_unexpected_hosts
    with_csv(ROW * 2) { |path| assert_raises(ArgumentError) { Zakat::OfficialCalendarCsv.load(path) } }
    with_csv(ROW.sub("darifta.ps", "example.com")) do |path|
      assert_raises(ArgumentError) { Zakat::OfficialCalendarCsv.load(path) }
    end
  end

  def test_published_palestine_boundaries_resolve_a_real_anniversary
    records = Zakat::OfficialCalendarCsv.load(Zakat::OfficialCalendarCsv::DEFAULT_PATH)
    assert_equal 4, records.size
    calendar = Zakat::OfficialHijriCalendar.new(country: "PS", month_starts: records)
    result = calendar.anniversary(Date.new(2025, 6, 1))
    assert_equal :confirmed, result.status
    assert_equal Date.new(2026, 5, 22), result.date
  end

  private

    def with_csv(body)
      Tempfile.create(["months", ".csv"]) do |file|
        file.write(HEADER + body)
        file.flush
        yield file.path
      end
    end
end
