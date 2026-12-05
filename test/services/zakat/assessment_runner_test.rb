
require "test_helper"

class ZakatAssessmentRunnerTest < ActiveSupport::TestCase
  include EntriesTestHelper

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

  test "a confirmed internal Transfer preserves Hawl and a pending link requires review" do
    approve_fixture
    source = @balance.account
    destination = @user.family.accounts.create!(owner: @user, accountable: Depository.new,
      name: "Test savings", currency: "ILS", balance: 1000)
    @user.stubs(:accessible_accounts).returns(Account.where(id: [ source.id, destination.id ]))
    @balance.update!(balance: 39_000, start_cash_balance: 39_000)
    Balance.create!(account: destination, date: @date, currency: "ILS", balance: 1000,
      start_cash_balance: 1000, flows_factor: 1)
    subject = { family_id: @user.family_id, profile_id: @profile.id, account_id: destination.id,
      evidence_status: "confirmed", evidence_source: "TEST_ONLY", effective_from: @date - 400 }
    Runner::Asset.create!(**subject, kind: "savings_account")
    Runner::Ownership.create!(**subject, fraction: "1", confirmed_at: Time.current)

    start = @date - 355
    transfer_date = start + 10
    debit = create_transaction(date: transfer_date, account: source, amount: 1000, currency: "ILS")
    credit = create_transaction(date: transfer_date, account: destination, amount: -1000, currency: "ILS")
    transfer = Transfer.create!(inflow_transaction: credit.transaction, outflow_transaction: debit.transaction,
      status: :confirmed)
    months = [ [ 1446, 1, start ], [ 1446, 2, start + 30 ], [ 1447, 1, @date ], [ 1447, 2, @date + 30 ] ]
    runner = Runner.new(month_starts: months.map do |year, month, date|
      Zakat::OfficialHijriCalendar::MonthStart.new(country: "PS", year: year, month: month, date: date, source: "TEST_ONLY")
    end)
    history = (start..@date).map do |date|
      Zakat::HawlCalculator::Observation.new(date: date, wealth: 40_000, nisab: 30_600, acquisition: :none)
    end
    inputs = { history: history, history_starts_at_crossing: true }

    confirmed = runner.call(date: @date) { inputs }
    assert_equal 1000, confirmed.due_amount

    transfer.update!(status: :pending)
    pending = runner.call(date: @date) { inputs }
    assert_nil pending.due_amount
    assert_includes pending.reason_codes, "transfer_requires_review"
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
      amount = if day < start
        20_000
      elsif day == start
        35_000
      else
        40_000
      end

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
      "acquisition_requires_review"

    assert_equal 40_000, row.zakatable_total
    assert_equal 30_600, row.nisab_amount

    assert_equal 357, row.evidence["history"].size
  end

  test "missing historical balances prevent payable zakat" do
    approve_fixture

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
        purpose: ("personal_use" if kind == "personal_car")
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

  private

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
