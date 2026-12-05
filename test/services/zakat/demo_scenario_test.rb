require "test_helper"

class ZakatDemoScenarioTest < ActiveSupport::TestCase
  test "synthetic demo calculates expected zakat" do
    result = Zakat::DemoScenario.call

    assert_equal "completed", result[:status]
    assert_equal 61160, result[:zakatable_wealth]
    assert_equal 30600, result[:nisab]
    assert_equal 1529, result[:zakat_due]
    assert_equal 4, result[:items].size

    vehicle = result[:items].find do |item|
      item[:asset_key] == "Personal vehicle"
    end

    assert_not_nil vehicle
    assert_equal "excluded", vehicle[:classification]
  end
end
