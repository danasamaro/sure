require "test_helper"

class ZakatOfficialNisabSourceTest < ActiveSupport::TestCase
  test "extracts official Nisab amounts dynamically" do
    [7000, 5600, 8200].each do |amount|
      html = <<~HTML
        <html><meta charset="UTF-8"><body>
        <p>2026-02-23</p>
        <p>وقدّر نصاب زكاة المال بـ(#{amount} دينار أردني)</p>
        <p>ويخضع هذا التقدير للتعديل</p>
        </body></html>
      HTML

      result = Zakat::OfficialNisabSource.extract_amount(
        html, date: Date.new(2026, 12, 5)
      )

      assert_not_nil result
      assert_equal BigDecimal(amount.to_s), result[:amount]
      assert_equal "JOD", result[:currency]
      assert_equal true, result[:adjustable]
    end
  end

  test "rejects future announcements" do
    html = '<meta charset="UTF-8"><p>2027-02-23</p>
      <p>وقدّر نصاب زكاة المال بـ(8000 دينار أردني)</p>'

    assert_nil Zakat::OfficialNisabSource.extract_amount(
      html, date: Date.new(2026, 12, 5)
    )
  end

  test "rejects conflicting amounts" do
    html = '<meta charset="UTF-8"><p>2026-02-23</p>
      <p>وقدّر نصاب زكاة المال بـ(7000 دينار أردني)</p>
      <p>وقدّر نصاب زكاة المال بـ(8000 دينار أردني)</p>'

    assert_nil Zakat::OfficialNisabSource.extract_amount(
      html, date: Date.new(2026, 12, 5)
    )
  end

  test "rejects missing amounts" do
    html = '<meta charset="UTF-8"><p>2026-02-23</p>
      <p>نصاب زكاة المال</p>'

    assert_nil Zakat::OfficialNisabSource.extract_amount(
      html, date: Date.new(2026, 12, 5)
    )
  end
end
