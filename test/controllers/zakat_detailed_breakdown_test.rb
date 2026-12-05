require "test_helper"

class ZakatDetailedBreakdownControllerTest < ActionDispatch::IntegrationTest
  Runner = Zakat::AssessmentRunner

  test "shows per-account estimates without claiming payable zakat" do
    sign_in user = users(:family_admin)
    patch zakat_settings_path, params: { zakat_profile: { madhhab: "shafii", base_currency: "USD", country: "PS" } }
    profile = Runner::Profile.find_by!(user_id: user.id)
    account = user.family.accounts.create!(owner: user, accountable: Depository.new,
      name: "Detailed calculation fixture", currency: "USD", balance: 9950)
    patch zakat_asset_path(account.id), params: { kind: "bank_account", purpose: "savings", ownership_percent: "100" }
    assert_redirected_to zakat_assets_path
    date = user.family.local_date
    Balance.find_or_initialize_by(account_id: account.id, currency: "USD", date: date).update!(
      balance: 9950, start_cash_balance: 9950, start_non_cash_balance: 0, cash_inflows: 0, cash_outflows: 0,
      non_cash_inflows: 0, non_cash_outflows: 0, cash_adjustments: 0, non_cash_adjustments: 0, net_market_flows: 0, flows_factor: 1)
    post zakat_assessments_path
    assert_response :redirect
    row = Runner::Assessment.where(profile_id: profile.id).order(:created_at).last
    item = Runner::Item.find_by!(assessment_id: row.id, account_id: account.id)
    assert_equal "incomplete", row.status
    assert_nil row.due_amount
    assert_equal "248.75", item.evidence.fetch("estimate_amount")
    assert_nil item.evidence["due_amount"]
    follow_redirect!
    assert_response :success
    assert_includes response.body, "Detailed calculation fixture"
    assert_includes response.body, "Zakat estimate"
    assert_includes response.body, "Not determined"
  end
end
