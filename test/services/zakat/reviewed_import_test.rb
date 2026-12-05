
require "test_helper"
require "rake"
require "tempfile"
require "json"

class ZakatReviewedImportTest < ActiveSupport::TestCase
  Runner = Zakat::AssessmentRunner

  setup do
    raise "Unsafe database" unless Rails.env.test? &&
      ActiveRecord::Base.connection.select_value(
        "SELECT current_database()"
      ) == "sure_zakat_test"

    unless Rake::Task.task_defined?("zakat:import_reviewed")
      Rails.application.load_tasks
    end

    @manifest = {
      "rule" => {
        "artifact_digest" =>
          Zakat::Rules::Shafii.artifact_digest,
        "source_refs" => ["TEST_ONLY"],
        "effective_from" => "2025-01-01",
        "reviewed_at" => "2025-01-01T00:00:00Z",
        "status" => "approved",
        "reviewer" => "TEST_ONLY",
        "review_reference" => "TEST_ONLY"
      },
      "policies" => [
        {
          "policy_key" => "import_test",
          "version" => "1",
          "basis" => "authority_published",
          "country" => "PS",
          "source_key" => "TEST_ONLY",
          "effective_from" => "2025-01-01",
          "date_policy" => "test",
          "reviewed_at" => "2025-01-01T00:00:00Z",
          "status" => "approved",
          "reviewer" => "TEST_ONLY",
          "review_reference" => "TEST_ONLY",
          "nisabs" => [
            {
              "effective_from" => "2025-01-01",
              "currency" => "ILS",
              "amount" => "30600",
              "unit" => "published_threshold",
              "source_ref" => "TEST_ONLY",
              "source_version" => "1",
              "status" => "verified",
              "verified_at" => "2025-01-01T00:00:00Z",
              "reviewer" => "TEST_ONLY",
              "review_reference" => "TEST_ONLY"
            }
          ]
        }
      ]
    }
  end

  test "imports rule policy and nisab records" do
    assert_difference [
      -> { Runner::Version.count },
      -> { Runner::Policy.count },
      -> { Runner::Nisab.count }
    ], 1 do
      import_manifest
    end

    version = Runner::Version.find_by!(
      madhhab: "shafii",
      version: Zakat::Rules::Shafii::VERSION
    )

    assert_equal "approved", version.status

    policy = Runner::Policy.find_by!(
      rule_version_id: version.id,
      policy_key: "import_test"
    )

    assert_equal "approved", policy.status

    nisab = Runner::Nisab.find_by!(
      policy_id: policy.id
    )

    assert_equal 30_600, nisab.amount
    assert_equal "ILS", nisab.currency
    assert_equal "verified", nisab.status
  end

  test "repeated imports do not create duplicates" do
    import_manifest

    assert_no_difference [
      -> { Runner::Version.count },
      -> { Runner::Policy.count },
      -> { Runner::Nisab.count }
    ] do
      import_manifest
    end
  end

  test "rejects incorrect rule digest" do
    @manifest["rule"]["artifact_digest"] = "0" * 64

    assert_no_difference -> { Runner::Version.count } do
      error = assert_raises(ArgumentError) do
        import_manifest
      end

      assert_match "Rule digest mismatch", error.message
    end
  end

  test "rejects missing review evidence" do
    @manifest["rule"].delete("reviewer")

    assert_no_difference -> { Runner::Version.count } do
      error = assert_raises(ArgumentError) do
        import_manifest
      end

      assert_match "Missing reviewer", error.message
    end
  end

  test "rejects unsupported currency and rolls back import" do
    @manifest["policies"][0]["nisabs"][0]["currency"] = "CHF"

    assert_no_difference [
      -> { Runner::Version.count },
      -> { Runner::Policy.count },
      -> { Runner::Nisab.count }
    ] do
      ActiveRecord::Base.transaction(requires_new: true) do
        error = assert_raises(ArgumentError) do
          import_manifest
        end

        assert_match "Unsupported currency", error.message

        raise ActiveRecord::Rollback
      end
    end
  end

  test "does not overwrite existing nisab records" do
    import_manifest

    @manifest["policies"][0]["nisabs"][0]["amount"] = "99999"

    assert_raises(ArgumentError) do
      import_manifest
    end

    policy = Runner::Policy.find_by!(
      policy_key: "import_test"
    )

    nisab = Runner::Nisab.find_by!(
      policy_id: policy.id
    )

    assert_equal 30_600, nisab.amount
  end

  private

    def import_manifest
      previous = ENV["ZAKAT_IMPORT_FILE"]

      Tempfile.create(["zakat-test", ".json"]) do |file|
        file.write(JSON.generate(@manifest))
        file.flush

        ENV["ZAKAT_IMPORT_FILE"] = file.path

        task = Rake::Task["zakat:import_reviewed"]
        task.reenable
        task.invoke
      end
    ensure
      ENV["ZAKAT_IMPORT_FILE"] = previous
    end
end
