require "test_helper"

class ZakatControllerTest < ActionDispatch::IntegrationTest
  Profile = Zakat::AssessmentRunner::Profile

  setup do
    sign_in @user = users(:family_admin)
    @other = users(:family_member)
    ensure_tailwind_build
  end

  def valid_params(**o) = { zakat_profile: { madhhab: "shafii", base_currency: "JOD", country: "JO" }.merge(o) }

  test "page renders inside Sure" do
    get zakat_path
    assert_response :success
  end

  test "supported settings persist and reload" do
    patch zakat_settings_path, params: valid_params
    assert_redirected_to zakat_path
    p = Profile.find_by!(user_id: @user.id)
    assert_equal %w[shafii JOD JO], [ p.madhhab, p.base_currency, p.country ]
    get zakat_settings_path
    assert_response :success
  end

  test "backend rejects unsupported madhhab, currency and malformed country" do
    %w[hanafi maliki hanbali].each do |m|
      patch zakat_settings_path, params: valid_params(madhhab: m)
      assert_response :unprocessable_entity
    end
    patch zakat_settings_path, params: valid_params(base_currency: "EUR")
    assert_response :unprocessable_entity
    patch zakat_settings_path, params: valid_params(country: "JOR")
    assert_response :unprocessable_entity
    assert_nil Profile.find_by(user_id: @user.id)
  end

  test "assess requires a supported profile" do
    post zakat_assessments_path
    assert_redirected_to zakat_settings_path
  end

  test "other users accounts cannot be classified" do
    patch zakat_settings_path, params: valid_params
    foreign = accounts(:depository)
    Current.stubs(:user).returns(@user)
    @user.stubs(:accessible_accounts).returns(Account.none)
    patch zakat_asset_path(foreign.id), params: { kind: "cash", ownership_percent: "100" }
    assert_response :not_found
  end

  test "assessments of another profile are not visible" do
    patch zakat_settings_path, params: valid_params
    other_profile = Profile.create!(family_id: @other.family_id, user_id: @other.id, madhhab: "shafii", base_currency: "ILS", country: "PS")
    row = Zakat::AssessmentRunner::Assessment.create!(family_id: other_profile.family_id, profile_id: other_profile.id,
      assessment_date: Date.current, revision: 1, input_generation: 0, input_digest: "a" * 64, status: "incomplete",
      reason_codes: [ "missing_accounts" ], evidence: {})
    get zakat_assessment_path(row.id)
    assert_response :not_found
  end

  test "preview shows a computed assessment and explains missing FX" do
    @user.update!(preferences: @user.preferences.merge("preview_features_enabled" => true))

    get zakat_demo_path
    assert_response :success
    assert_select "h1", "Zakat"
    assert_includes response.body, "USD → ILS"

    get zakat_demo_path, params: { scenario: "missing_fx" }
    assert_response :success
    assert_includes response.body, "Missing USD → ILS rate"
  end

  test "actual assessment handles missing approved data without displaying a due amount" do
    @user.update!(preferences: @user.preferences.merge("preview_features_enabled" => true))
    get zakat_accounts_path
    assert_response :success

    post zakat_pilot_assessment_path, params: { date: Date.current.iso8601 }
    assert_response :success
    row = Zakat::AssessmentRunner::Assessment.where(family_id: @user.family_id).last
    assert_equal "incomplete", row.status
    assert_nil row.due_amount
  end

  test "preview is gated" do
    @user.update!(preferences: @user.preferences.merge("preview_features_enabled" => false))

    get zakat_demo_path
    assert_redirected_to root_path
  end
end
