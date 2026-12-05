require "test_helper"

class ZakatCapabilitiesTest < ActiveSupport::TestCase
  test "all four madhhabs listed, only shafii supported" do
    assert_equal %w[hanafi shafii maliki hanbali].sort, Zakat::Capabilities.madhhabs.map(&:key).sort
    assert_equal [ "shafii" ], Zakat::Capabilities.madhhabs.select(&:supported).map(&:key)
  end

  test "only ILS JOD USD are supported currencies" do
    assert_equal %w[ILS JOD USD], Zakat::Capabilities.currencies.select(&:supported).map(&:key).sort
  end

  test "profile settings reject unsupported options" do
    user = users(:empty)
    r = Zakat::ProfileSettings.new(user: user).update(madhhab: "hanafi", base_currency: "EUR", country: "x")
    assert_equal %i[unsupported_madhhab unsupported_currency invalid_country], r.errors
  end
end
