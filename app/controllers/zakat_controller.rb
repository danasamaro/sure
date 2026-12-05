class ZakatController < ApplicationController
  require "csv"
  require "uri"
  before_action :require_preview_features!
  before_action :require_zakat_write_access, only: %i[assess confirm_asset]

  def index
    @scenarios = Zakat::DemoAssessment::SCENARIOS
    @scenario = params[:scenario].presence || @scenarios.first
    return head :bad_request unless @scenarios.include?(@scenario)

    @result = Zakat::DemoAssessment.new.call(@scenario)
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

  def assess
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
    render :assessment
  rescue ArgumentError, CSV::MalformedCSVError, URI::InvalidURIError, SystemCallError
    redirect_to zakat_accounts_path, alert: t("zakat.accounts.invalid_assessment"), status: :see_other
  end

  private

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
