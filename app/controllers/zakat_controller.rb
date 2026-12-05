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
  end

  def edit_settings
    @madhhabs = Zakat::Capabilities.madhhabs
    @currencies = Zakat::Capabilities.currencies
    @policies = Zakat::Capabilities.policies
  end

  def update_settings
    result = @settings.update(settings_params)
    if result.success?
      redirect_to zakat_path, notice: "Zakat settings saved."
    else
      @profile = result.profile
      @madhhabs = Zakat::Capabilities.madhhabs
      @currencies = Zakat::Capabilities.currencies
      @policies = Zakat::Capabilities.policies
      @errors = result.errors
      render :edit_settings, status: :unprocessable_entity
    end
  end

  def assets
    @rows = Zakat::AssetOverview.new(user: Current.user, profile: @profile).rows
    @investment_preview = Zakat::InvestmentPreview.new(@rows) if params[:investment_preview] == "1"
  end

  def update_asset
    overview = Zakat::AssetOverview.new(user: Current.user, profile: @profile)
    account = overview.find_account!(params[:account_id]) # 404 for other users' accounts
    overview.save(account: account, kind: params[:kind].to_s, purpose: params[:purpose].to_s,
      ownership_percent: params[:ownership_percent],
      permissible_personal_use: params[:permissible_personal_use] == "1")
    redirect_to zakat_assets_path, notice: "Asset saved."
  rescue ArgumentError => e
    redirect_to zakat_assets_path, alert: "Could not save asset: #{e.message.humanize}."
  end

  # The backend engine is the only place a result is produced; this just triggers and stores it.
  def assess
    row = Zakat::AssessmentRunner.new.call(date: Date.current)
    redirect_to zakat_assessment_path(row.id)
  rescue ArgumentError
    redirect_to zakat_settings_path, alert: "Your profile uses an unsupported madhhab, currency or country."
  end

  def assessment
    row = history.find(params[:id]) # scoped to the signed-in user's profile
    @assessment = Zakat::AssessmentPresenter.new(row)
  end

  private
    def set_settings
      @settings = Zakat::ProfileSettings.new(user: Current.user)
      @profile = @settings.profile
    end

    def require_ready_profile
      ready = @profile && Zakat::Capabilities.madhhab_supported?(@profile.madhhab) &&
        Zakat::Capabilities.currency_supported?(@profile.base_currency) && @profile.country.present?
      redirect_to zakat_settings_path, alert: "Complete your Zakat settings first." unless ready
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
