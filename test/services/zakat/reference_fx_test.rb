require 'minitest/autorun'
require_relative '../../../app/services/zakat/reference_fx'
class ZakatReferenceFxTest < Minitest::Test
  def payload
    {exchangeRates: {'USD'=>'3.2910','EUR'=>'3.5587','JOD'=>'4.6423','GBP'=>'4.2617'}.map { |c,r| {key:c,currentExchangeRate:r,unit:1,lastUpdate:'2026-12-04T10:22:05Z'} }}
  end
  def fixing = Zakat::ReferenceFx.new(JSON.generate(payload))
  def test_reference_conversion
    f = fixing
    day = Date.new(2026,12,5)
    assert_equal Date.new(2026,12,4), f.date
    assert_equal BigDecimal('329.10'), f.convert('100','USD','ILS',as_of:day)
    assert_equal BigDecimal('1'), f.convert('1','GBP','GBP',as_of:day)
    assert_equal BigDecimal('100'), f.convert('464.23','ILS','JOD',as_of:day)
    r = f.summarize({'USD'=>{wealth:'216636.06'},'EUR'=>{wealth:'29773'}},currency:'ILS',as_of:day)
    assert_equal BigDecimal('818902.44856'), r[:wealth]
    assert_equal BigDecimal('20472.56'), r[:estimate]
  end
  def test_rejects_future_stale_and_unknown_currency
    assert_raises(ArgumentError) { fixing.convert(1,'USD','ILS',as_of:Date.new(2026,12,3)) }
    assert_raises(ArgumentError) { fixing.convert(1,'USD','ILS',as_of:Date.new(2026,12,8)) }
    assert_raises(KeyError) { fixing.convert(1,'CAD','ILS',as_of:Date.new(2026,12,5)) }
  end
  def test_rejects_invalid_fixing
    p = payload; p[:exchangeRates].pop
    assert_raises(ArgumentError) { Zakat::ReferenceFx.new(JSON.generate(p)) }
    p = payload; p[:exchangeRates][0][:currentExchangeRate] = '0'
    assert_raises(ArgumentError) { Zakat::ReferenceFx.new(JSON.generate(p)) }
    p = payload; p[:exchangeRates][0][:lastUpdate] = '2026-12-03T10:22:05Z'
    assert_raises(ArgumentError) { Zakat::ReferenceFx.new(JSON.generate(p)) }
  end
end
