require 'minitest/autorun'
require 'tempfile'
require 'open3'
require 'json'
require 'rbconfig'
class FxCandidatesTest < Minitest::Test
  def generate(rows)
    Tempfile.create(['fx', '.csv']) do |file|
      file.write("date,currency,ils_per_unit,source,fixing\n" + rows)
      file.flush
      Open3.capture3(RbConfig.ruby, File.expand_path('../../../bin/zakat-fx-candidates.rb', __dir__), file.path)
    end
  end
  def test_cross_rate_and_draft
    out, err, status = generate("2026-12-04,USD,4,synthetic,close\n2026-12-04,JOD,5,synthetic,close\n")
    assert status.success?, err
    rows = JSON.parse(out).fetch('rates')
    assert_equal 6, rows.size
    assert_equal '0.8', rows.find { |r| r['from'] == 'USD' && r['to'] == 'JOD' }['rate']
    assert rows.all? { |r| r['status'] == 'draft' && r['reviewer'].nil? }
  end
  def test_duplicate_rejected
    _, _, status = generate("2026-12-04,USD,4,synthetic,close\n2026-12-04,USD,5,synthetic,close\n")
    refute status.success?
  end
  def test_mixed_source_rejected
    _, _, status = generate("2026-12-04,USD,4,source1,close\n2026-12-04,JOD,5,source2,close\n")
    refute status.success?
  end
end
