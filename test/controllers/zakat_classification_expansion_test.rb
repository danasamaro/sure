require "test_helper"

class ZakatClassificationExpansionTest < ActionDispatch::IntegrationTest
  Runner = Zakat::AssessmentRunner
  setup do
    sign_in @user = users(:family_admin)
    patch zakat_settings_path, params: { zakat_profile: { madhhab: "shafii", base_currency: "ILS", country: "PS" } }
    @profile = Runner::Profile.find_by!(user_id: @user.id)
    @gold = make_account(OtherAsset.new, "Gold test")
    @bank = make_account(Depository.new, "Bank test")
    @second = make_account(Depository.new, "Second bank test")
    @stock = make_account(Investment.new, "Stock test")
  end
  test "gold and review-only categories can be saved without enabling new rules" do
    get zakat_assets_path
    assert_response :success
    assert_select "option[value=investment_gold]"
    assert_select "option[value=personal_jewelry]"
    patch zakat_asset_path(@gold.id), params: { kind: "investment_gold", purpose: "investment", ownership_percent: "100" }
    assert_equal "investment_gold", asset(@gold).kind
    patch zakat_asset_path(@stock.id), params: { kind: "stocks", purpose: "investment", ownership_percent: "100" }
    assert_equal "stocks", asset(@stock).kind
    assert_equal :needs_review, Zakat::RuleClassifier.new.call(kind: asset(@stock).kind)[:status]
  end
  test "bulk save updates selected accounts only" do
    patch zakat_asset_path("bulk"), params: bulk([@bank.id, @second.id])
    assert_redirected_to zakat_assets_path
    assert_equal "bank_account", asset(@bank).kind
    assert_equal "bank_account", asset(@second).kind
    assert_nil asset(@gold)
  end
  test "incompatible bulk batch rolls back" do
    patch zakat_asset_path("bulk"), params: bulk([@bank.id, @gold.id])
    assert_redirected_to zakat_assets_path
    assert_nil asset(@bank)
    assert_nil asset(@gold)
  end
  test "bulk save requires explicit confirmation" do
    patch zakat_asset_path("bulk"), params: bulk([@bank.id]).merge(confirm_bulk: "0")
    assert_nil asset(@bank)
  end
  private
    def make_account(type, name)
      @user.family.accounts.create!(owner: @user, accountable: type, name: name, currency: "ILS", balance: 1000)
    end
    def asset(account)
      Runner::Asset.find_by(profile_id: @profile.id, account_id: account.id)
    end
    def bulk(ids)
      { account_ids: ids, kind: "bank_account", purpose: "savings", ownership_percent: "100", confirm_bulk: "1" }
    end
end
