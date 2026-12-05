require "test_helper"

class ZakatCurrentEstimatesTest < ActionDispatch::IntegrationTest
  Runner = Zakat::AssessmentRunner

  setup do
    sign_in @user = users(:family_admin)
    patch zakat_settings_path, params: { zakat_profile: { madhhab: "shafii", base_currency: "USD", country: "PS" } }
    @profile = Runner::Profile.find_by!(user_id: @user.id)
    @account = @user.family.accounts.create!(owner: @user, accountable: Depository.new,
      name: "Current estimate test account", currency: "USD", balance: 9950)
    patch zakat_asset_path(@account.id), params: { kind: "bank_account", purpose: "savings", ownership_percent: "100" }
    assert_redirected_to zakat_assets_path
  end

  test "dashboard preview and clear are read only" do
    models = [Runner::Asset, Runner::Ownership, Runner::Assessment, Runner::Event]
    assert_no_difference models.map { |model| -> { model.count } } do
      get zakat_path(investment_preview: 1)
      assert_response :success
      assert_select "h2", text: "Confirmed assets — current balance estimate"
      assert_select "h2", text: "Hypothetical investment scenario"
      assert_includes response.body, "Current estimate test account"
      get zakat_path
      assert_response :success
      assert_select "h2", text: "Hypothetical investment scenario", count: 0
    end
  end

  test "calculate today shows current estimates and preserves exact assessment safety" do
    date = @user.family.local_date
    Balance.where(account_id: @account.id, date: date).delete_all
    post zakat_assessments_path, params: { investment_preview: "1" }
    assert_response :redirect
    follow_redirect!
    assert_response :success
    assert_select "h2", text: "Confirmed assets — current balance estimate"
    assert_select "h2", text: "Hypothetical investment scenario"
    assert_includes response.body, "Current estimate test account"
    row = Runner::Assessment.where(profile_id: @profile.id).order(:created_at).last
    assert_equal "incomplete", row.status
    assert_nil row.due_amount
    item = Runner::Item.find_by!(assessment_id: row.id, account_id: @account.id)
    assert_equal "invalid_balance", item.reason_code
    assert_nil item.attributed_amount
    assert_equal "bank_account", Runner::Asset.find_by!(profile_id: @profile.id, account_id: @account.id).kind
    get zakat_assessment_path(row.id)
    assert_response :success
    assert_select "h2", text: "Confirmed assets — current balance estimate", count: 0
  end

  test "exact date confirmed subtotal is persisted without a payable amount" do
    date = @user.family.local_date
    balance = Balance.find_or_initialize_by(account_id: @account.id, currency: "USD", date: date)
    balance.update!(balance: 9950, start_cash_balance: 9950, start_non_cash_balance: 0,
      cash_inflows: 0, cash_outflows: 0, non_cash_inflows: 0, non_cash_outflows: 0,
      cash_adjustments: 0, non_cash_adjustments: 0, net_market_flows: 0, flows_factor: 1)
    post zakat_assessments_path
    assert_response :redirect
    row = Runner::Assessment.where(profile_id: @profile.id).order(:created_at).last
    assert_equal "incomplete", row.status
    assert_nil row.due_amount
    assert_equal 9950, BigDecimal(row.evidence.fetch("confirmed_subtotal").to_s)
    assert_equal BigDecimal("248.75"), BigDecimal(row.evidence.fetch("illustrative_subtotal_estimate").to_s)
    assert_equal 9950, Runner::Item.find_by!(assessment_id: row.id, account_id: @account.id).attributed_amount
    follow_redirect!
    assert_response :success
    assert_includes response.body, "Confirmed subtotal"
  end

end
