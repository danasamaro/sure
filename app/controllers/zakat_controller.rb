class ZakatController < ApplicationController
  before_action :set_settings
  before_action :require_ready_profile, only: %i[assets update_asset assess]

  rescue_from ActiveRecord::StaleObjectError do
    redirect_to zakat_settings_path, alert: "Settings were changed elsewhere. Please review and save again."
  end

  def index
    @capabilities_ready = @profile.present?
    @assessments = history.limit(20).map { |row| Zakat::AssessmentPresenter.new(row) }
    @latest = @assessments.first
    load_current_previews if ready_profile?
  end

  def demo
    @demo = Zakat::DemoScenario.call
  end

  def edit_settings
    @madhhabs = Zakat::Capabilities.madhhabs
    @currencies = Zakat::Capabilities.currencies
    @policies = Zakat::Capabilities.policies(country: @profile&.country, date: valuation_date)
  end

  def update_settings
    result = @settings.update(settings_params)
    if result.success?
      redirect_to zakat_path, notice: "Zakat settings saved."
    else
      @profile = result.profile
      @madhhabs = Zakat::Capabilities.madhhabs
      @currencies = Zakat::Capabilities.currencies
      @policies = Zakat::Capabilities.policies(country: @profile&.country, date: valuation_date)
      @errors = result.errors
      render :edit_settings, status: :unprocessable_entity
    end
  end

  def assets
    overview = Zakat::AssetOverview.new(user: Current.user, profile: @profile, date: valuation_date)
    @rows = overview.rows
    @auto_proposals = overview.auto_proposals if params[:auto_preview] == "1"
    @investment_preview = Zakat::InvestmentPreview.new(@rows) if params[:investment_preview] == "1"
  end

  def update_asset
    overview = Zakat::AssetOverview.new(user: Current.user, profile: @profile, date: valuation_date)
    if params[:account_id] == "auto"
      raise ArgumentError, "confirm_auto" unless params[:confirm_auto] == "1"
      overview.save_auto(ids: params[:account_ids], ownership_percent: params[:ownership_percent],
        generation: params[:generation], preview_date: params[:preview_date], effective_from: params[:effective_from])
      return redirect_to zakat_assets_path, notice: "Reviewed automatic classifications saved. Unsupported categories still need review."
    end
    if params[:account_id] == "bulk"
      raise ArgumentError, "confirm_bulk" unless params[:confirm_bulk] == "1"
      overview.save_bulk(ids: params[:account_ids], kind: params[:kind].to_s, purpose: params[:purpose].to_s,
        ownership_percent: params[:ownership_percent], permissible_personal_use: params[:permissible_personal_use] == "1")
      return redirect_to zakat_assets_path, notice: "Selected assets saved."
    end
    account = overview.find_account!(params[:account_id]) # 404 for other users' accounts
    if params[:advanced_preview] == "1"
      @rows = overview.rows
      row = @rows.find { |r| r.account.id == account.id }
      @advanced_account_id = account.id
      begin
        raise ArgumentError, "Confirm ownership first" unless row.ownership&.evidence_status == "confirmed" && row.ownership.fraction
        method = params[:valuation_method].to_s
        raise ArgumentError, "Method incompatible with account type" unless Zakat::AdvancedValuation.allowed_methods(account.accountable_type).include?(method) && account.classification == "asset"
        fields = params.fetch(:valuation, {}).permit(:source, :net_metal_grams, :karat, :fine_gold_price_per_gram, :market_value, :attributable_zakatable_assets, :owned_cash_before_share, :trade_intent_at_acquisition, :market_value_verified, :no_duplicate_valuation, :company_zakat_not_paid, :underlying_assets_verified, :complete_ownership_verified, :cash_component_verified, :ownership_verified).to_h
        %w[trade_intent_at_acquisition market_value_verified no_duplicate_valuation company_zakat_not_paid underlying_assets_verified complete_ownership_verified cash_component_verified ownership_verified].each { |k| fields[k] = fields[k] == "1" }
        @advanced_result = Zakat::AdvancedValuation.call(method: method, inputs: fields.merge("currency" => account.currency, "valuation_date" => valuation_date.iso8601, "ownership_percent" => (row.ownership.fraction * 100).to_s("F")))
      rescue ArgumentError => e
        @advanced_error = e.message
      end
      return render :assets, status: (@advanced_error ? :unprocessable_entity : :ok)
    end
    overview.save_with_start_date(
      account: account,
      effective_from: params[:effective_from],
      kind: params[:kind].to_s, purpose: params[:purpose].to_s,
      ownership_percent: params[:ownership_percent],
      permissible_personal_use: params[:permissible_personal_use] == "1")
    redirect_to zakat_assets_path, notice: "Asset saved."
  rescue ArgumentError => e
    redirect_to zakat_assets_path, alert: "Could not save asset: #{helpers.zakat_reason(e.message)}."
  end

  # The backend engine is the only place a result is produced; this just triggers and stores it.
  def assess
    row = Zakat::AssessmentRunner.new.call(date: valuation_date)
    redirect_to zakat_assessment_path(row.id, current_preview: 1, investment_preview: ("1" if params[:investment_preview] == "1"))
  rescue ArgumentError
    redirect_to zakat_settings_path, alert: "Your profile uses an unsupported madhhab, currency or country."
  end

  def assessment
    row = history.find(params[:id]) # scoped to the signed-in user's profile
    @assessment = Zakat::AssessmentPresenter.new(row)
    load_current_previews if params[:current_preview] == "1" && ready_profile?
  end

  private
    def set_settings
      @settings = Zakat::ProfileSettings.new(user: Current.user)
      @profile = @settings.profile
    end

    def valuation_date
      @valuation_date ||= Current.family.local_date
    end

    def ready_profile?
      @profile && Zakat::Capabilities.madhhab_supported?(@profile.madhhab) &&
        Zakat::Capabilities.currency_supported?(@profile.base_currency) && @profile.country.present?
    end

    def load_current_previews
      @preview_date = valuation_date
      rows = Zakat::AssetOverview.new(user: Current.user, profile: @profile, date: @preview_date).rows
      @confirmed_preview = Zakat::InvestmentPreview.new(rows, mode: :confirmed)
      if params[:reference_fx] == "1" || params[:reference_gold] == "1"
        begin
          fixing = Rails.cache.fetch("zakat/reference_fx/v1", expires_in: 10.minutes) { Zakat::ReferenceFx.fetch }
          @reference_fx = fixing.summarize(@confirmed_preview.totals, currency: @profile.base_currency, as_of: @preview_date)
          if @profile.country == "PS"
            @official_nisab = Zakat::OfficialNisabSource.call(
              date: @preview_date
            )

            if @official_nisab && @official_nisab[:amount]
              @reference_nisab = fixing.convert(
                @official_nisab[:amount],
                @official_nisab[:currency],
                @profile.base_currency,
                as_of: @preview_date
              )
            end
          end
        rescue StandardError => e
          Rails.logger.warn("Zakat reference FX unavailable: #{e.class}")
          @reference_fx_error = true
        end
      end
      if params[:reference_gold] == "1" || params[:reference_fx] == "1"
        begin
          quote = Zakat::ReferenceGold.call
          raise ArgumentError, "Gold quote unavailable" unless quote

          currency = @profile.base_currency
          fixing = nil
          rate = BigDecimal("1")

          unless currency == "USD"
            fixing = Rails.cache.fetch("zakat/reference_fx/v1", expires_in: 10.minutes) do
              Zakat::ReferenceFx.fetch
            end
            rate = fixing.convert(1, "USD", currency, as_of: @preview_date)
          end

          @reference_gold = quote.merge(
            display_currency: currency,
            display_price_per_gram: quote[:price_per_gram] * rate,
            display_nisab: quote[:nisab] * rate,
            fx_published_at: fixing&.published_at
          )
        rescue StandardError => e
          Rails.logger.warn("Zakat reference gold unavailable: #{e.class}")
          @reference_gold_error = true
        end
      end

      if @reference_nisab && @official_nisab &&
          @official_nisab[:published_on].year == @preview_date.year
        @selected_nisab = {
          amount: @reference_nisab,
          currency: @profile.base_currency,
          source: "Palestinian Dar Al-Ifta",
          method: "official_reference",
          reason: "Latest official announcement for the current year.",
          date: @official_nisab[:published_on],
          url: @official_nisab[:source]
        }
      elsif @reference_gold
        @selected_nisab = {
          amount: @reference_gold[:display_nisab],
          currency: @reference_gold[:display_currency],
          source: "Gold API",
          method: "gold_reference",
          reason: "No usable current-year official reference was retrieved. Estimated using 85 grams of pure gold.",
          date: @reference_gold[:updated_at],
          url: @reference_gold[:source]
        }
      end

      @investment_preview = Zakat::InvestmentPreview.new(rows) if params[:investment_preview] == "1"
    end

    def require_ready_profile
      redirect_to zakat_settings_path, alert: "Complete your Zakat settings first." unless ready_profile?
    end

    def history
      return Zakat::AssessmentRunner::Assessment.none unless @profile
      Zakat::AssessmentRunner::Assessment.where(family_id: @profile.family_id, profile_id: @profile.id)
        .order(assessment_date: :desc, revision: :desc)
    end

    def settings_params
      params.fetch(:zakat_profile, {}).permit(:madhhab, :base_currency, :country, :preferred_policy_key, :lock_version)
    end
end
