
require "test_helper"

class ZakatAssessmentRunnerTest < ActiveSupport::TestCase
  Runner = Zakat::AssessmentRunner

  setup do
    @user = users(:empty)

    Current.stubs(:user).returns(@user)
    Current.stubs(:true_user).returns(@user)
    Current.stubs(:family).returns(@user.family)

    @date = Date.new(2026, 6, 1)

    @profile = Runner::Profile.create!(
      family_id: @user.family_id,
      user_id: @user.id,
      madhhab: "shafii",
      country: "PS",
      base_currency: "ILS",
      preferred_policy_key: "test"
    )

    account = @user.family.accounts.create!(
      owner: @user,
      accountable: Depository.new,
      name: "Test only",
      currency: "ILS",
      balance: 40_000
    )

    @user.stubs(:accessible_accounts).returns(
      Account.where(id: account.id)
    )

    @balance = Balance.create!(
      account: account,
      date: @date,
      currency: "ILS",
      balance: 40_000,
      start_cash_balance: 40_000,
      flows_factor: 1
    )

    subject = {
      family_id: @user.family_id,
      profile_id: @profile.id,
      account_id: account.id,
      evidence_status: "confirmed",
      evidence_source: "TEST_ONLY",
      effective_from: @date - 400
    }

    Runner::Asset.create!(
      **subject,
      kind: "bank_account"
    )

    Runner::Ownership.create!(
      **subject,
      fraction: "1",
      confirmed_at: Time.current
    )

    @runner = Runner.new
  end

  test "unapproved rules cannot yield a payable amount and retries are idempotent" do
    row = @runner.call(date: @date)

    assert_equal "incomplete", row.status
    assert_includes row.reason_codes, "unapproved_rules"
    assert_nil row.due_amount

    assert_equal row.id, @runner.call(date: @date).id

    assert_equal 1,
      Runner::Event.where(profile_id: @profile.id).count

    assert_equal 40_000,
      Runner::Item.find_by!(assessment_id: row.id).attributed_amount
  end

  test "approved fixture reads exact balances and links revisions" do
    approve_fixture

    reviewed_inputs = Zakat::ReviewedInputs.new
    reviewed_inputs.stubs(:acquisition).returns(:none)
    @runner = Runner.new(reviewed_inputs: reviewed_inputs)

    row = @runner.call(date: @date)

    assert_nil row.due_amount
    assert_equal "incomplete", row.status
    assert_includes row.reason_codes, "unknown_crossing_date"

    @balance.update!(
      start_cash_balance: 20_000,
      balance: 20_000
    )

    below = @runner.call(date: @date)

    assert_equal row.id, below.supersedes_id
    assert_equal 2, below.revision
    assert_equal "complete", below.status
    assert_equal 0, below.due_amount
    assert_equal 20_000, below.zakatable_total

    @balance.update!(
      start_cash_balance: 40_000,
      balance: 40_000
    )

    assert_equal 3, @runner.call(date: @date).revision
  end

  test "verified anniversary saves the full amount and evidence" do
    approve_fixture

    start = @date - 355

    months = [
      [1446, 1, start],
      [1446, 2, start + 30],
      [1447, 1, @date],
      [1447, 2, @date + 30]
    ]

    records = months.map do |year, month, day|
      Zakat::OfficialHijriCalendar::MonthStart.new(
        country: "PS",
        year: year,
        month: month,
        date: day,
        source: "TEST_ONLY"
      )
    end

    row = Runner.new(month_starts: records).call(date: @date) do |id, date, currency|

      assert_equal [
        @profile.id,
        @date,
        "ILS"
      ], [
        id,
        date,
        currency
      ]

      history = (start..date).map do |day|
        Zakat::HawlCalculator::Observation.new(
          date: day,
          wealth: 40_000,
          nisab: 30_600,
          acquisition: :none
        )
      end

      {
        history: history,
        history_starts_at_crossing: true
      }
    end

    assert_equal 1000, row.reload.due_amount
    assert_equal "completed", row.evidence["status"]
    assert_equal 356, row.evidence["history"].size
  end

  test "access revocation removes the account from the new snapshot" do
    @user.stubs(:accessible_accounts).returns(Account.none)

    row = @runner.call(date: @date)

    assert_includes row.reason_codes, "missing_accounts"

    assert_empty Runner::Item.where(
      assessment_id: row.id
    )
  end

  test "impersonation is denied before writing" do
    Current.stubs(:true_user).returns(nil)

    assert_raises(ActiveRecord::RecordNotFound) do
      @runner.call(date: @date)
    end
  end

  test "audit failure rolls back assessment and items" do
    Runner::Event.stubs(:create!).raises(
      ActiveRecord::RecordInvalid
    )

    assert_no_difference [
      -> { Runner::Assessment.count },
      -> { Runner::Item.count }
    ] do

      assert_raises(ActiveRecord::RecordInvalid) do
        @runner.call(date: @date)
      end

    end
  end
  test "historical balances detect crossing but require acquisition review" do
    approve_fixture

    start = @date - 355
    account = @balance.account

    ((start - 1)...@date).each do |day|
      amount = day < start ? 20_000 : 40_000

      Balance.create!(
        account: account,
        date: day,
        currency: "ILS",
        balance: amount,
        start_cash_balance: amount,
        flows_factor: 1
      )
    end

    row = @runner.call(date: @date)

    assert_equal "incomplete", row.status
    assert_nil row.due_amount

    assert_includes row.reason_codes,
      "incomplete_daily_history"

    assert_equal 40_000, row.zakatable_total
    assert_equal 30_600, row.nisab_amount
    assert_empty row.evidence["history"]

    reviewed_inputs = Zakat::ReviewedInputs.new
    reviewed_inputs.stubs(:acquisition).returns(:none)

    reviewed_runner = Runner.new(reviewed_inputs: reviewed_inputs)
    reviewed_row = reviewed_runner.call(date: @date)

    assert_equal 357, reviewed_row.evidence["history"].size
    assert_equal start.iso8601, reviewed_row.evidence["hawl_start"]

    refute_includes reviewed_row.reason_codes, "incomplete_daily_history"
    refute_includes reviewed_row.reason_codes, "unknown_crossing_date"
  end

  test "missing historical balances prevent payable zakat" do
    approve_fixture

    reviewed_inputs = Zakat::ReviewedInputs.new
    reviewed_inputs.stubs(:acquisition).returns(:none)
    @runner = Runner.new(reviewed_inputs: reviewed_inputs)

    account = @balance.account

    Balance.create!(
      account: account,
      date: @date - 2,
      currency: "ILS",
      balance: 20_000,
      start_cash_balance: 20_000,
      flows_factor: 1
    )

    row = @runner.call(date: @date)

    assert_equal "incomplete", row.status
    assert_nil row.due_amount

    assert_includes row.reason_codes,
      "unknown_crossing_date"

    assert_equal 1, row.evidence["history"].size
  end

  test "multi currency assessment calculates and persists correct zakat" do
    approve_fixture

    @balance.update!(
      balance: 15_000,
      start_cash_balance: 15_000
    )

    accounts = [@balance.account.id]

    assets = [
      ["USD Bank Account", "USD", 10_000, "bank_account"],
      ["JOD Savings", "JOD", 2_000, "savings_account"],
      ["Personal Car", "ILS", 50_000, "personal_car"]
    ]

    assets.each do |name, currency, amount, kind|
      account = @user.family.accounts.create!(
        owner: @user,
        accountable: kind == "personal_car" ? Vehicle.new : Depository.new,
        name: name,
        currency: currency,
        balance: amount
      )

      accounts << account.id

      Balance.create!(
        account: account,
        date: @date,
        currency: currency,
        balance: amount,
        start_cash_balance: amount,
        flows_factor: 1
      )

      subject = {
        family_id: @user.family_id,
        profile_id: @profile.id,
        account_id: account.id,
        evidence_status: "confirmed",
        evidence_source: "TEST_ONLY",
        effective_from: @date - 400
      }

      Runner::Asset.create!(
        **subject,
        kind: kind,
        purpose: kind == "personal_car" ? "personal_use" : nil
      )

      Runner::Ownership.create!(
        **subject,
        fraction: "1",
        confirmed_at: Time.current
      )
    end

    @user.stubs(:accessible_accounts).returns(
      Account.where(id: accounts)
    )

    ExchangeRate.find_or_initialize_by(
      from_currency: "USD",
      to_currency: "ILS",
      date: @date
    ).update!(rate: "3.60")

    ExchangeRate.find_or_initialize_by(
      from_currency: "JOD",
      to_currency: "ILS",
      date: @date
    ).update!(rate: "5.08")

    start = @date - 355

    months = [
      [1446, 1, start],
      [1446, 2, start + 30],
      [1447, 1, @date],
      [1447, 2, @date + 30]
    ]

    records = months.map do |year, month, day|
      Zakat::OfficialHijriCalendar::MonthStart.new(
        country: "PS",
        year: year,
        month: month,
        date: day,
        source: "TEST_ONLY"
      )
    end

    runner = Runner.new(
      month_starts: records,
      aggregation_policy: "TEST_ONLY"
    )

    row = runner.call(date: @date) do
      history = (start..@date).map do |day|
        Zakat::HawlCalculator::Observation.new(
          date: day,
          wealth: 61_160,
          nisab: 30_600,
          acquisition: :none
        )
      end

      {
        history: history,
        history_starts_at_crossing: true
      }
    end

    assert_equal "complete", row.status
    assert_equal "ILS", row.base_currency
    assert_equal 61_160, row.zakatable_total
    assert_equal 30_600, row.nisab_amount
    assert_equal 1529, row.due_amount
    assert_equal "completed", row.evidence["status"]

    items = Runner::Item.where(
      assessment_id: row.id
    )

    assert_equal 4, items.count
    assert_equal 3, items.where(
      classification: "included"
    ).count

    assert_equal 1, items.where(
      classification: "excluded"
    ).count

    usd = items.find_by!(
      source_currency: "USD"
    )

    assert_equal 10_000, usd.source_balance
    assert_equal BigDecimal("3.60"), usd.fx_rate
    assert_equal 36_000, usd.attributed_amount
    assert_equal @date, usd.fx_date

    jod = items.find_by!(
      source_currency: "JOD"
    )

    assert_equal 2_000, jod.source_balance
    assert_equal BigDecimal("5.08"), jod.fx_rate
    assert_equal 10_160, jod.attributed_amount

    assert_equal 1529, row.reload.due_amount
  end

  test "missing exchange rate blocks payable zakat" do
    approve_fixture

    account = @user.family.accounts.create!(
      owner: @user,
      accountable: Depository.new,
      name: "USD Test Account",
      currency: "USD",
      balance: 10_000
    )

    @user.stubs(:accessible_accounts).returns(
      Account.where(id: [@balance.account.id, account.id])
    )

    Balance.create!(
      account: account,
      date: @date,
      currency: "USD",
      balance: 10_000,
      start_cash_balance: 10_000,
      flows_factor: 1
    )

    subject = {
      family_id: @user.family_id,
      profile_id: @profile.id,
      account_id: account.id,
      evidence_status: "confirmed",
      evidence_source: "TEST_ONLY",
      effective_from: @date - 400
    }

    Runner::Asset.create!(
      **subject,
      kind: "bank_account"
    )

    Runner::Ownership.create!(
      **subject,
      fraction: "1",
      confirmed_at: Time.current
    )

    ExchangeRate.where(
      from_currency: "USD",
      to_currency: "ILS",
      date: @date
    ).delete_all

    row = Runner.new(
      aggregation_policy: "TEST_ONLY"
    ).call(date: @date)

    assert_equal "incomplete", row.status
    assert_nil row.due_amount

    assert_includes row.reason_codes,
      "missing_exchange_rate"

    item = Runner::Item.find_by!(
      assessment_id: row.id,
      account_id: account.id
    )

    assert_equal "unresolved", item.classification
    assert_nil item.attributed_amount
  end

  test "assessment detects unmatched transfer from database" do
    approve_fixture

    reviewed_inputs = Zakat::ReviewedInputs.new
    reviewed_inputs.stubs(:acquisition).returns(:none)

    runner = Runner.new(reviewed_inputs: reviewed_inputs)

    before_transfer = runner.call(date: @date)

    refute_includes before_transfer.reason_codes,
      "transfer_requires_review"

    entry = Entry.create!(
      account: @balance.account,
      date: @date,
      name: "Unmatched transfer test",
      amount: -1000,
      currency: "ILS",
      entryable: Transaction.new(kind: "funds_movement")
    )

    assert entry.entryable.transfer?

    result = runner.call(date: @date)

    assert_equal "incomplete", result.status
    assert_nil result.due_amount

    assert_includes result.reason_codes,
      "transfer_requires_review"

    assert_equal 40_000, result.zakatable_total
    assert_equal 30_600, result.nisab_amount
  end

  test "confirmed internal transfer preserves wealth without transfer review" do
    approve_fixture

    second = @user.family.accounts.create!(
      owner: @user,
      accountable: Depository.new,
      name: "Second Zakat Bank",
      currency: "ILS",
      balance: 10_000
    )

    @user.stubs(:accessible_accounts).returns(
      Account.where(id: [@balance.account_id, second.id])
    )

    Balance.create!(
      account: second,
      date: @date,
      currency: "ILS",
      balance: 10_000,
      start_cash_balance: 10_000,
      flows_factor: 1
    )

    subject = {
      family_id: @user.family_id,
      profile_id: @profile.id,
      account_id: second.id,
      evidence_status: "confirmed",
      evidence_source: "TEST_ONLY",
      effective_from: @date - 400
    }

    Runner::Asset.create!(
      **subject,
      kind: "bank_account"
    )

    Runner::Ownership.create!(
      **subject,
      fraction: "1",
      confirmed_at: Time.current
    )

    outgoing = Entry.create!(
      account: @balance.account,
      date: @date,
      name: "Internal transfer out",
      amount: 1000,
      currency: "ILS",
      entryable: Transaction.new(kind: "funds_movement")
    )

    incoming = Entry.create!(
      account: second,
      date: @date,
      name: "Internal transfer in",
      amount: -1000,
      currency: "ILS",
      entryable: Transaction.new(kind: "funds_movement")
    )

    transfer = Transfer.create!(
      inflow_transaction: incoming.entryable,
      outflow_transaction: outgoing.entryable,
      status: "pending"
    )

    reviewed_inputs = Zakat::ReviewedInputs.new
    reviewed_inputs.stubs(:acquisition).returns(:none)

    runner = Runner.new(reviewed_inputs: reviewed_inputs)

    pending_result = runner.call(date: @date)

    assert_includes pending_result.reason_codes,
      "transfer_requires_review"

    assert_nil pending_result.due_amount

    transfer.confirm!

    assert transfer.reload.confirmed?

    result = runner.call(date: @date)

    assert_equal 50_000, result.zakatable_total
    assert_equal 30_600, result.nisab_amount

    refute_includes result.reason_codes,
      "transfer_requires_review"

    refute_includes result.reason_codes,
      "acquisition_requires_review"

    assert_equal "none",
      result.evidence["history"].last["acquisition"]

    assert_equal pending_result.id, result.supersedes_id
  end

  test "new unverified income requires acquisition review" do
    approve_fixture

    inputs = Zakat::ReviewedInputs.new
    inputs.stubs(:acquisition).returns(:none)

    runner = Runner.new(reviewed_inputs: inputs)

    Entry.create!(
      account: @balance.account,
      date: @date,
      name: "Salary payment",
      amount: -5000,
      currency: "ILS",
      entryable: Transaction.new(kind: "standard")
    )

    result = runner.call(date: @date)

    assert_equal "incomplete", result.status
    assert_nil result.due_amount
    assert_includes result.reason_codes, "acquisition_requires_review"
    refute_includes result.reason_codes, "transfer_requires_review"
  end

  test "official Nisab takes priority over gold" do
    official = approve_fixture
    create_gold_fixture(official)

    _, policy, record = @runner.send(:approvals, @profile, @date)

    assert_equal "authority_published", policy.basis
    assert_equal official.id, record.id
    assert_equal 30_600, record.amount
  end

  test "gold is selected when official Nisab expires" do
    official = approve_fixture
    gold = create_gold_fixture(official)

    official.update!(effective_to: @date)

    _, policy, record = @runner.send(:approvals, @profile, @date)

    assert_equal "gold", policy.basis
    assert_equal gold.id, record.id
    assert_equal 400, record.amount
  end

  test "unverified gold cannot replace missing official Nisab" do
    official = approve_fixture
    gold = create_gold_fixture(official)

    official.update!(effective_to: @date)
    gold.update!(status: "draft", verified_at: nil)

    _, policy, record = @runner.send(:approvals, @profile, @date)

    assert_equal "gold", policy.basis
    assert_nil record
  end

  test "conflicting official policies prevent automatic selection" do
    official = approve_fixture
    create_gold_fixture(official)

    original = Runner::Policy.find(official.policy_id)
    duplicate = original.dup
    duplicate.policy_key = "conflicting-test-policy"
    duplicate.save!

    version, policy, record = @runner.send(:approvals, @profile, @date)

    assert_not_nil version
    assert_nil policy
    assert_nil record
  end

  test "missing sources cannot produce a final Nisab" do
    official = approve_fixture
    official.update!(effective_to: @date)

    _, _, record = @runner.send(:approvals, @profile, @date)

    assert_nil record
  end

  private

    def create_gold_fixture(official)
      original = Runner::Policy.find(official.policy_id)

      policy = Runner::Policy.create!(
        rule_version_id: original.rule_version_id,
        policy_key: "test-gold",
        version: "1",
        country: "PS",
        basis: "gold",
        source_key: "TEST_ONLY",
        date_policy: "exact_date",
        fine_weight_grams: 85,
        fixing: "TEST_ONLY",
        status: "approved",
        reviewed_at: Time.current,
        effective_from: @date - 400
      )

      Runner::Nisab.create!(
        policy_id: policy.id,
        effective_from: @date,
        observed_on: @date,
        revision: 1,
        amount: 400,
        currency: "ILS",
        unit: "price_per_gram",
        status: "verified",
        verified_at: Time.current,
        source_ref: "TEST_ONLY",
        source_version: "1"
      )
    end


    def approve_fixture
      approved = {
        status: "approved",
        reviewed_at: Time.current,
        effective_from: @date - 400
      }

      rules = Zakat::Rules::Shafii

      version = Runner::Version.create!(
        **approved,
        madhhab: "shafii",
        version: rules::VERSION,
        source_refs: ["TEST_ONLY"],
        artifact_digest: rules.artifact_digest
      )

      policy = Runner::Policy.create!(
        **approved,
        rule_version_id: version.id,
        policy_key: "test",
        version: "1",
        country: "PS",
        basis: "authority_published",
        source_key: "TEST_ONLY",
        date_policy: "test"
      )

      Runner::Nisab.create!(
        policy_id: policy.id,
        effective_from: @date - 400,
        revision: 1,
        amount: 30_600,
        currency: "ILS",
        unit: "published_threshold",
        status: "verified",
        verified_at: Time.current,
        source_ref: "TEST_ONLY",
        source_version: "1"
      )
    end
end
