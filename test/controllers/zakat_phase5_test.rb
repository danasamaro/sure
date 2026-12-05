require "test_helper"

class ZakatPhase5Test < ActionDispatch::IntegrationTest
  Runner = Zakat::AssessmentRunner
  setup do
    sign_in @user = users(:family_admin)
    patch zakat_settings_path, params: { zakat_profile: { madhhab: "shafii", base_currency: "ILS", country: "PS" } }
    @profile = Runner::Profile.find_by!(user_id: @user.id)
    @account = @user.family.accounts.create!(owner: @user, accountable: Vehicle.new, name: "Phase 5 test car", currency: "ILS", balance: 1000)
  end
  test "vehicle classification is rejected by backend and valid classification persists" do
    assert_no_difference -> { Runner::Asset.where(profile_id: @profile.id).count } do
      patch zakat_asset_path(@account.id), params: { kind: "cash", purpose: "investment", ownership_percent: "100" }
    end
    patch zakat_asset_path(@account.id), params: { kind: "personal_car", purpose: "personal_use", ownership_percent: "100" }
    assert_redirected_to zakat_assets_path
    assert_equal "personal_car", Runner::Asset.find_by!(profile_id: @profile.id, account_id: @account.id).kind
    assert_equal 1, Runner::Ownership.find_by!(profile_id: @profile.id, account_id: @account.id).fraction
  end
  test "preview and clear never write profiles assets ownership or assessments" do
    counts = [Runner::Profile, Runner::Asset, Runner::Ownership, Runner::Assessment, Runner::Event]
    before = counts.map(&:count)
    generation = @profile.input_generation
    get zakat_assets_path(investment_preview: 1)
    assert_response :success
    assert_select "h2", text: "Hypothetical investment scenario"
    get zakat_assets_path
    assert_response :success
    assert_select "h2", text: "Hypothetical investment scenario", count: 0
    assert_equal before, counts.map(&:count)
    assert_equal generation, @profile.reload.input_generation
  end
end
