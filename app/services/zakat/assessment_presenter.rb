module Zakat
  # Presentation only: picks labels from values the engine already stored. No fiqh/financial logic.
  class AssessmentPresenter
    attr_reader :row

    def initialize(row)
      @row = row
      @evidence = row.evidence || {}
    end

    # :due, :not_due, :not_due_yet, :incomplete
    def outcome
      return :incomplete unless row.status == "complete"
      case @evidence["status"]
      when "completed" then :due
      when "below_nisab" then :not_due
      when "tracking" then :not_due_yet
      else :incomplete
      end
    end

    def reasons = Array(row.reason_codes)
    def currency = row.base_currency
    def nisab = row.nisab_amount
    def zakatable_total = row.zakatable_total
    def zakat_due = row.due_amount
    def estimated_zakat = decimal(@evidence["estimated_zakat"])
    def confirmed_subtotal = decimal(@evidence["confirmed_subtotal"])
    def illustrative_subtotal_estimate = decimal(@evidence["illustrative_subtotal_estimate"])
    def unconverted_groups = @evidence.fetch("unconverted_groups", {})
    def included_count = @evidence.fetch("included_count") { items.count { |item| item.classification == "included" } }
    def excluded_count = @evidence.fetch("excluded_count") { items.count { |item| item.classification == "excluded" } }
    def unresolved_count = @evidence.fetch("unresolved_count") { items.count { |item| item.classification == "unresolved" } }
    def zakat_rate = decimal(@evidence["zakat_rate"])
    def madhhab = @evidence["madhhab"]
    def rule_version = @evidence["rule_version"]
    def hawl_start = @evidence["hawl_start"]
    def hawl_due_date = @evidence["due_date"]
    def nisab_evidence = @evidence["nisab_evidence"] || {}
    def rule_record = @rule_record ||= row.rule_version_id && AssessmentRunner::Version.find_by(id: row.rule_version_id)
    def rule_status = rule_record&.status || "unapproved"
    def rule_sources = @evidence.fetch("rule_sources") { rule_record&.source_refs || [] }
    def engine_status = @evidence["status"]
    def nisab_met = @evidence["nisab_met"]
    def hawl_completed = @evidence["hawl_completed"]
    def items = AssessmentRunner::Item.where(assessment_id: row.id, family_id: row.family_id).order(:asset_key)

    private
      def decimal(value)
        BigDecimal(value.to_s) unless value.nil?
      rescue ArgumentError
        nil
      end
  end
end
