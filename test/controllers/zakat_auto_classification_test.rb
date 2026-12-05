require "test_helper"

class ZakatAutoClassificationTest < ActionDispatch::IntegrationTest
  Runner = Zakat::AssessmentRunner

  setup do
    sign_in @user = users(:family_admin)
    patch zakat_settings_path, params: { zakat_profile: { madhhab: "shafii", base_currency: "ILS", country: "PS" } }
    @profile = Runner::Profile.find_by!(user_id: @user.id)
    @bank = @user.family.accounts.create!(owner: @user, accountable: Depository.new, name: "Auto bank", currency: "ILS", balance: 1000)
    @car = @user.family.accounts.create!(owner: @user, accountable: Vehicle.new, name: "Auto car", currency: "ILS", balance: 1000)
  end

  test "preview does not write and mixed types save together" do
    assert_no_difference [ -> { Runner::Asset.count }, -> { Runner::Ownership.count } ] do
      get zakat_assets_path, params: { auto_preview: "1" }
      assert_response :success
    end
    patch zakat_asset_path("auto"), params: auto_params([@bank.id, @car.id])
    assert_redirected_to zakat_assets_path
    assert_equal "bank_account", asset(@bank).kind
    assert_equal "other_vehicle", asset(@car).kind
    assert_equal :needs_review, Zakat::RuleClassifier.new.call(kind: asset(@car).kind)[:status]
    assert_equal 1, ownership(@bank).fraction
  end

  test "existing confirmed ownership is preserved" do
    patch zakat_asset_path(@bank.id), params: { kind: "unknown", purpose: "", ownership_percent: "40" }
    patch zakat_asset_path("auto"), params: auto_params([@bank.id])
    assert_equal "bank_account", asset(@bank).kind
    assert_equal BigDecimal("0.4"), ownership(@bank).fraction
  end

  test "existing confirmed category is preserved when ownership is missing" do
    patch zakat_asset_path(@car.id), params: { kind: "personal_car", purpose: "personal_use", ownership_percent: "" }
    patch zakat_asset_path("auto"), params: auto_params([@car.id])
    assert_equal "personal_car", asset(@car).kind
    assert_equal "personal_use", asset(@car).purpose
    assert_equal 1, ownership(@car).fraction
  end

  test "confirmation and fresh generation are required" do
    patch zakat_asset_path("auto"), params: auto_params([@bank.id]).merge(confirm_auto: "0")
    assert_nil asset(@bank)
    patch zakat_asset_path("auto"), params: auto_params([@bank.id]).merge(generation: -1)
    assert_nil asset(@bank)
  end

  test "auto preview saves the same past date for both records on new accounts" do
    get zakat_assets_path, params: { auto_preview: "1" }
    assert_select "input#auto_effective_from[type=date]"
    day = @user.family.local_date - 90
    patch zakat_asset_path("auto"), params: auto_params([@bank.id, @car.id]).merge(effective_from: day.iso8601)
    [@bank, @car].each do |account|
      assert_equal day, asset(account).effective_from
      assert_equal day, ownership(account).effective_from
    end
  end

  test "invalid and future auto dates do not save" do
    ["2026-02-30", (@user.family.local_date + 1).iso8601].each do |day|
      patch zakat_asset_path("auto"), params: auto_params([@bank.id]).merge(effective_from: day)
      assert flash[:alert].present?
      assert_nil asset(@bank)
      assert_nil ownership(@bank)
    end
  end

  test "past auto date rolls back the batch when a selected account has history" do
    patch zakat_asset_path(@bank.id), params: { kind: "unknown", purpose: "", ownership_percent: "40" }
    day = @user.family.local_date - 90
    patch zakat_asset_path("auto"), params: auto_params([@car.id, @bank.id]).merge(effective_from: day.iso8601)
    assert flash[:alert].present?
    assert_nil asset(@car)
    assert_nil ownership(@car)
    assert_equal BigDecimal("0.4"), ownership(@bank).fraction
  end

  private
    def auto_params(ids)
      { account_ids: ids, ownership_percent: "100", confirm_auto: "1", generation: @profile.reload.input_generation,
        preview_date: @user.family.local_date.iso8601 }
    end
    def asset(account) = Runner::Asset.find_by(profile_id: @profile.id, account_id: account.id)
    def ownership(account) = Runner::Ownership.find_by(profile_id: @profile.id, account_id: account.id)
end
