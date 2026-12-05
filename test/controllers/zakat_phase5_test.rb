require "test_helper"

class ZakatPhase5Test < ActionDispatch::IntegrationTest
  Runner = Zakat::AssessmentRunner
  setup do
    sign_in @user = users(:family_admin)
    patch zakat_settings_path, params: { zakat_profile: { madhhab: "shafii", base_currency: "ILS", country: "PS" } }
    @profile = Runner::Profile.find_by!(user_id: @user.id)
    @account = @user.family.accounts.create!(owner: @user, accountable: Vehicle.new, name: "Phase 5 test car", currency: "ILS", balance: 1000)
  end
  test "historical ownership date is saved" do
    start = Date.current - 365

    patch zakat_asset_path(@account.id), params: {
      kind: "personal_car",
      purpose: "personal_use",
      ownership_percent: "100",
      effective_from: start.iso8601
    }

    assert_redirected_to zakat_assets_path

    asset = Runner::Asset.find_by!(
      profile_id: @profile.id, account_id: @account.id
    )

    ownership = Runner::Ownership.find_by!(
      profile_id: @profile.id, account_id: @account.id
    )

    assert_equal start, asset.effective_from
    assert_equal start, ownership.effective_from
    assert_equal 1, ownership.fraction
  end

  test "future ownership date is rejected" do
    assert_no_difference -> { Runner::Asset.count } do
      assert_no_difference -> { Runner::Ownership.count } do
        patch zakat_asset_path(@account.id), params: {
          kind: "personal_car",
          purpose: "personal_use",
          ownership_percent: "100",
          effective_from: (Date.current + 10).iso8601
        }
      end
    end

    assert_redirected_to zakat_assets_path
    assert flash[:alert].present?
  end

  test "existing ownership history cannot be overwritten" do
    params = {
      kind: "personal_car",
      purpose: "personal_use",
      ownership_percent: "100",
      effective_from: (Date.current - 100).iso8601
    }

    patch zakat_asset_path(@account.id), params: params

    ownership = Runner::Ownership.find_by!(
      profile_id: @profile.id, account_id: @account.id
    )

    original_date = ownership.effective_from

    patch zakat_asset_path(@account.id), params: params.merge(
      effective_from: (Date.current - 300).iso8601,
      ownership_percent: "50"
    )

    assert flash[:alert].present?
    assert_equal original_date, ownership.reload.effective_from
    assert_equal 1, ownership.fraction
  end

  test "new asset displays ownership date field" do
    get zakat_assets_path

    assert_response :success
    assert_select "input[id='effective_from_#{@account.id}'][type='date']"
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
