require "test_helper"

class ZakatControllerTest < ActionDispatch::IntegrationTest
  setup do
    @user = users(:family_admin)
    sign_in @user
    ensure_tailwind_build
  end

  test "preview shows a computed assessment and explains missing FX" do
    @user.update!(preferences: @user.preferences.merge("preview_features_enabled" => true))

    get zakat_path
    assert_response :success
    assert_select "h1", "Zakat"
    assert_includes response.body, "USD → ILS"

    get zakat_path, params: { scenario: "missing_fx" }
    assert_response :success
    assert_includes response.body, "Missing USD → ILS rate"
  end

  test "actual assessment handles missing approved data without displaying a due amount" do
    @user.update!(preferences: @user.preferences.merge("preview_features_enabled" => true))
    get zakat_accounts_path
    assert_response :success

    post zakat_assessment_path, params: { date: Date.current.iso8601 }
    assert_response :success
    row = Zakat::AssessmentRunner::Assessment.where(family_id: @user.family_id).last
    assert_equal "incomplete", row.status
    assert_nil row.due_amount
  end

  test "preview is gated" do
    @user.update!(preferences: @user.preferences.merge("preview_features_enabled" => false))

    get zakat_path
    assert_redirected_to root_path
  end
end
