class ZakatController < ApplicationController
  require "csv"
  require "uri"
  before_action :require_preview_features!, only: %i[demo accounts confirm_asset assess_pilot]
  before_action :require_zakat_write_access, only: %i[assess_pilot confirm_asset]
  before_action :set_settings, only: %i[index edit_settings update_settings assets update_asset assess assessment]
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


  def demo
    @scenarios = Zakat::DemoAssessment::SCENARIOS
    @scenario = params[:scenario].presence || @scenarios.first
    return head :bad_request unless @scenarios.include?(@scenario)

    @result = Zakat::DemoAssessment.new.call(@scenario)
    render :demo
  end

  def accounts
    @kinds = Zakat::AssetConfirmation::KINDS
    @accounts = Current.user.accessible_accounts.where(family_id: Current.family.id).reorder(:name, :id).to_a
    profile = Zakat::AssessmentRunner::Profile.find_by(user_id: Current.user.id, family_id: Current.family.id)
    scope = { profile_id: profile&.id, family_id: Current.family.id, account_id: @accounts.map(&:id) }
    @classifications = current_records(Zakat::AssessmentRunner::Asset.where(scope))
    @ownerships = current_records(Zakat::AssessmentRunner::Ownership.where(scope))
  end

  def confirm_asset
    account = Current.user.accessible_accounts.where(family_id: Current.family.id).find(params[:account_id])
    Zakat::AssetConfirmation.call(profile: profile_for_write, account: account,
      kind: params[:kind], percent: params[:percent], permissible_personal_use: params[:personal_use] == "1")
    redirect_to zakat_accounts_path, notice: t("zakat.accounts.saved"), status: :see_other
  rescue ArgumentError, ActiveRecord::RecordInvalid, ActiveRecord::RecordNotUnique
    redirect_to zakat_accounts_path, alert: t("zakat.accounts.invalid"), status: :see_other
  end

  def assess_pilot
    date = Date.iso8601(params[:date].to_s)
    return head :bad_request if date > Date.current || date < Date.current - 730

    profile_for_write
    calendar_path = ENV.fetch("ZAKAT_OFFICIAL_CALENDAR_CSV", Rails.root.join(Zakat::OfficialCalendarCsv::DEFAULT_PATH).to_s)
    calendar = Zakat::OfficialCalendarCsv.load(calendar_path)
    row = Zakat::AssessmentRunner.new(month_starts: calendar, read_history: true,
      aggregation_policy: ENV["ZAKAT_APPROVED_AGGREGATION_VERSION"].presence).call(date: date)
    @result = {
      status: row.evidence.fetch("status"), reasons: row.reason_codes,
      currency: row.base_currency, zakat_due: row.due_amount, zakatable_wealth: row.zakatable_total,
      nisab: row.nisab_amount, date: row.assessment_date,
      nisab_evidence: threshold_display(row.evidence["nisab_evidence"]),
      hawl_start: date_from_evidence(row.evidence["hawl_start"]), due_date: date_from_evidence(row.evidence["due_date"])
    }
    ids = Current.user.accessible_accounts.where(family_id: Current.family.id).reorder(nil).pluck(:id)
    @items = Zakat::AssessmentRunner::Item.where(assessment_id: row.id, family_id: Current.family.id, account_id: ids)
      .select(:source_balance, :source_currency, :attributed_amount, :reason_code, :fx_rate, :fx_date, :fx_source)
    @calendar_evidence = row.evidence.fetch("calendar", nil).to_a.map do |month|
      month.slice("year", "month", "date", "source")
    end
    render :pilot_assessment
  rescue ArgumentError, CSV::MalformedCSVError, URI::InvalidURIError, SystemCallError
    redirect_to zakat_accounts_path, alert: t("zakat.accounts.invalid_assessment"), status: :see_other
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

    def require_zakat_write_access
      head :forbidden unless Current.user && Current.user == Current.true_user &&
        Current.family&.id == Current.user.family_id && !Current.user.guest?
    end

    def profile_for_write
      Zakat::AssessmentRunner::Profile.create_or_find_by!(user_id: Current.user.id, family_id: Current.family.id) do |profile|
        profile.assign_attributes(madhhab: "shafii", base_currency: "ILS", country: "PS",
          preferred_policy_key: "palestine_published")
      end
    end

    def current_records(scope)
      scope.where("effective_from <= ? AND (effective_to IS NULL OR effective_to > ?)", Date.current, Date.current)
        .index_by(&:account_id)
    end

    def threshold_display(value)
      return unless value.is_a?(Hash) && value["fx"].is_a?(Hash)

      { amount: value["amount"], fx: value["fx"].slice("from", "to", "fx_rate", "fx_date", "fx_source").symbolize_keys }
    end

    def date_from_evidence(value)
      Date.iso8601(value) if value.is_a?(String)
    end
end
