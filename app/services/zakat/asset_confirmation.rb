module Zakat
  class AssetConfirmation
    KINDS = (%w[cash bank_account savings_account investment_gold personal_house personal_car
      personal_jewelry credit_card_debt personal_loan_payable] + AssetRuleCatalog::REVIEW_REASONS.keys).uniq.freeze

    def self.call(profile:, account:, kind:, percent:, permissible_personal_use:)
      raise ArgumentError, "Unsupported asset classification" unless KINDS.include?(kind)

      purpose = case kind
      when "personal_car", "personal_house", "personal_jewelry" then "personal_use"
      when "investment_gold" then "investment"
      end
      unless AssetRuleCatalog::REVIEW_REASONS.key?(kind) ||
          AssetCompatibility.valid?(type: account.accountable_type, kind: kind, purpose: purpose,
            jewelry: permissible_personal_use)
        raise ArgumentError, "Incompatible asset classification"
      end

      fraction = nil
      if percent.present?
        unless percent.is_a?(String) && /\A\d{1,3}(?:\.\d{1,8})?\z/.match?(percent)
          raise ArgumentError, "Invalid ownership percentage"
        end
        fraction = BigDecimal(percent) / 100
        raise ArgumentError, "Invalid ownership percentage" unless fraction.between?(0, 1)
      end

      day = Date.current
      profile.with_lock do
        account.with_lock do
          subject = { family_id: profile.family_id, profile_id: profile.id, account_id: account.id }
          ownerships = AssessmentRunner::Ownership.where(account_id: account.id, family_id: profile.family_id)
          ensure_available_share!(ownerships.where.not(profile_id: profile.id), fraction, day)
          record(AssessmentRunner::Asset.where(subject), subject, day,
            kind: kind, purpose: purpose, details: { permissible_personal_use: permissible_personal_use },
            evidence_status: "confirmed", evidence_source: "user_attestation")
          record(ownerships.where(subject), subject, day, fraction: fraction,
            attributed_amount: nil, amount_currency: nil,
            evidence_status: fraction.nil? ? "unknown" : "confirmed",
            evidence_source: "user_attestation", confirmed_at: fraction.nil? ? nil : Time.current)
          profile.update!(input_generation: profile.input_generation + 1)
          AssessmentRunner::Event.create!(family_id: profile.family_id, profile_id: profile.id,
            actor_user_id: profile.user_id, event_type: "ownership_changed", occurred_at: Time.current,
            metadata: { account_id: account.id })
        end
      end
    end

    def self.ensure_available_share!(scope, fraction, day)
      return unless fraction&.positive?

      rows = scope.where(evidence_status: "confirmed")
        .where("effective_to IS NULL OR effective_to > ?", day).to_a
      boundaries = [ day, *rows.map(&:effective_from).select { |date| date > day } ].uniq
      boundaries.each do |date|
        other = rows.sum do |row|
          row.effective_from <= date && (!row.effective_to || row.effective_to > date) ? row.fraction : 0
        end
        raise ArgumentError, "Combined ownership exceeds 100%" if other + fraction > 1
      end
    end
    private_class_method :ensure_available_share!

    def self.record(scope, subject, day, **attributes)
      current = scope.where("effective_from <= ? AND (effective_to IS NULL OR effective_to > ?)", day, day).first
      following = scope.where("effective_from > ?", day).minimum(:effective_from)
      if current&.effective_from == day
        current.update!(attributes)
      else
        last_day = current&.effective_to || following
        current&.update!(effective_to: day)
        scope.create!(**subject, **attributes, effective_from: day, effective_to: last_day)
      end
    end
    private_class_method :record
  end
end
