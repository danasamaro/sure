require "test_helper"

class ZakatHawlTransferLoaderTest < ActiveSupport::TestCase
  test "loads accessible transaction entries" do
    user = users(:family_admin)
    date = entries(:transfer_in).date

    result = Zakat::HawlTransferReview.load_entries(
      user: user, from: date, to: date
    )

    assert_includes result, entries(:transfer_in)
    assert_includes result, entries(:transfer_out)
    assert result.all? { |entry| entry.entryable_type == "Transaction" }
  end

  test "excludes entries outside requested dates" do
    date = entries(:transfer_in).date

    result = Zakat::HawlTransferReview.load_entries(
      user: users(:family_admin),
      from: date + 1,
      to: date + 5
    )

    refute_includes result, entries(:transfer_in)
    refute_includes result, entries(:transfer_out)
  end

  test "prevents access to another family entries" do
    date = entries(:transfer_in).date

    result = Zakat::HawlTransferReview.load_entries(
      user: users(:empty),
      from: date,
      to: date
    )

    refute_includes result, entries(:transfer_in)
    refute_includes result, entries(:transfer_out)
  end

  test "builds transfer review from database" do
    review = Zakat::HawlTransferReview.from_database(
      user: @user,
      from: @date,
      to: @date,
      eligible_share: ->(_entry) { nil }
    )

    assert_instance_of Zakat::HawlTransferReview, review
  end

  test "rejects reversed date range" do
    assert_raises(ArgumentError) do
      Zakat::HawlTransferReview.from_database(
        user: @user,
        from: @date + 1,
        to: @date,
        eligible_share: ->(_entry) { nil }
      )
    end
  end

  test "unverified ownership cannot confirm internal transfer" do
    review = Zakat::HawlTransferReview.from_database(
      user: @user,
      from: @date,
      to: @date,
      eligible_share: ->(_entry) { nil }
    )

    day = Zakat::HawlCalculator::Observation.new(
      date: @date,
      wealth: 40_000,
      nisab: 30_600,
      acquisition: :none
    )

    result = review.annotate([day])

    assert_equal :uncertain_transfer, result.first.acquisition
    assert_equal 40_000, result.first.wealth
  end

  test "accepts confirmed eligible ownership shares" do
    assets = [
      { id: "bank", kind: "bank_account", fraction: 1 },
      { id: "savings", kind: "savings_account", fraction: 0.5 }
    ]

    shares = Zakat::HawlTransferReview.eligible_shares(
      assets: assets
    )

    assert_equal 1, shares["bank"]
    assert_equal 0.5, shares["savings"]
  end

  test "rejects unknown and invalid ownership" do
    assets = [
      { id: "a", kind: "cash", fraction: nil },
      { id: "b", kind: "cash", fraction: 0 },
      { id: "c", kind: "cash", fraction: 1.5 },
      { id: "d", kind: "cash", fraction: -1 }
    ]

    shares = Zakat::HawlTransferReview.eligible_shares(
      assets: assets
    )

    assert_empty shares
  end

  test "excludes exempt and unresolved assets from transfers" do
    assets = [
      { id: "car", kind: "personal_car", fraction: 1 },
      { id: "house", kind: "personal_house", fraction: 1 },
      { id: "unknown", problem: "unconfirmed_category" },
      { id: "loan", kind: "personal_loan_payable", fraction: 1 }
    ]

    shares = Zakat::HawlTransferReview.eligible_shares(
      assets: assets
    )

    assert_empty shares
  end

  test "uses ownership share on transaction date" do
    january = Date.new(2026, 1, 1)
    march = Date.new(2026, 3, 1)

    snapshot = lambda do |date|
      fraction = date < march ? 1 : 0.5
      [{ id: "bank", kind: "bank_account", fraction: fraction }]
    end

    lookup = Zakat::HawlTransferReview.historical_share_lookup(
      snapshot: snapshot
    )

    entry = Struct.new(:date, :account_id)

    assert_equal 1, lookup.call(entry.new(january, "bank"))
    assert_equal 0.5, lookup.call(entry.new(march, "bank"))
  end

  test "returns nil for missing historical ownership" do
    lookup = Zakat::HawlTransferReview.historical_share_lookup(
      snapshot: ->(_date) { [] }
    )

    entry = Struct.new(:date, :account_id).new(@date, "unknown")

    assert_nil lookup.call(entry)
  end

  test "loads ownership only once per date" do
    calls = 0

    snapshot = lambda do |_date|
      calls += 1
      [{ id: "bank", kind: "cash", fraction: 1 }]
    end

    lookup = Zakat::HawlTransferReview.historical_share_lookup(
      snapshot: snapshot
    )

    entry = Struct.new(:date, :account_id).new(@date, "bank")

    5.times { lookup.call(entry) }

    assert_equal 1, calls
  end

  setup do
    @user = users(:family_admin)
    @transfer = transfers(:one)
    @date = entries(:transfer_in).date
  end

  test "loads transfers from accessible accounts" do
    result = Zakat::HawlTransferReview.load_transfers(
      user: @user,
      from: @date,
      to: @date
    )

    assert_includes result, @transfer
  end

  test "excludes transfers outside requested dates" do
    result = Zakat::HawlTransferReview.load_transfers(
      user: @user,
      from: @date + 1,
      to: @date + 5
    )

    refute_includes result, @transfer
  end

  test "prevents access to another family transfers" do
    result = Zakat::HawlTransferReview.load_transfers(
      user: users(:empty),
      from: @date,
      to: @date
    )

    refute_includes result, @transfer
  end

  test "requires access to both transfer accounts" do
    @user.stubs(:accessible_accounts).returns(
      Account.where(id: accounts(:depository).id)
    )

    result = Zakat::HawlTransferReview.load_transfers(
      user: @user,
      from: @date,
      to: @date
    )

    refute_includes result, @transfer
  end
end
