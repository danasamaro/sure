module Zakat
  # Read/write adapter between Sure accounts and zakat_asset_profiles / zakat_ownerships.
  # Classification is delegated to RuleClassifier; nothing is calculated here.
  class AssetOverview
    Row = Struct.new(:account, :asset, :ownership, :status, :reason, :missing, keyword_init: true)

    def initialize(user:, profile:, date: Date.current)
      @user = user
      @profile = profile
      @date = date
    end

    def accounts = @user.accessible_accounts.where(family_id: @profile.family_id).reorder(:name)

    def rows
      accounts.map { |account| row_for(account) }
    end

    def find_account!(id) = accounts.find(id)

    def save(account:, kind:, purpose:, ownership_percent:, permissible_personal_use:)
      raise ArgumentError, "unsupported_kind" unless Capabilities.kind_supported?(kind) || kind == "unknown"
      unless kind == "unknown" || AssetCompatibility.valid?(type: account.accountable_type, kind: kind, purpose: purpose, jewelry: permissible_personal_use)
        raise ArgumentError, "incompatible_asset_classification"
      end
      if kind == "unknown"
        purpose = nil
        permissible_personal_use = false
      end
      raise ArgumentError, "unsupported_purpose" unless Capabilities.purpose_supported?(purpose)
      pct = ownership_percent.to_s.strip.empty? ? nil : BigDecimal(ownership_percent.to_s, exception: false)
      raise ArgumentError, "invalid_ownership" if ownership_percent.present? && !(pct&.finite? && pct.between?(0, 100))

      source = "user_declared:#{@user.id}"
      AssessmentRunner::Profile.transaction do
        @profile.lock!
        upsert(AssessmentRunner::Asset, account, kind: kind, purpose: purpose.presence,
          details: { "permissible_personal_use" => permissible_personal_use == true },
          evidence_status: kind == "unknown" ? "unknown" : "confirmed", evidence_source: source)
        upsert(AssessmentRunner::Ownership, account, fraction: pct && pct / 100,
          evidence_status: pct ? "confirmed" : "unknown", evidence_source: pct ? source : nil,
          confirmed_at: pct ? Time.current : nil)
        @profile.update!(input_generation: @profile.input_generation + 1)
      end
    end

    private
      def scope(klass, account)
        klass.where(family_id: @profile.family_id, profile_id: @profile.id, account_id: account.id)
      end

      def current(klass, account)
        scope(klass, account).where("effective_from <= ? AND (effective_to IS NULL OR effective_to > ?)", @date, @date).first
      end

      def upsert(klass, account, attrs)
        existing = current(klass, account)
        if existing&.effective_from == @date
          existing.update!(attrs)
        else
          existing&.update!(effective_to: @date)
          klass.create!(attrs.merge(family_id: @profile.family_id, profile_id: @profile.id,
            account_id: account.id, effective_from: @date))
        end
      end

      def row_for(account)
        asset = current(AssessmentRunner::Asset, account)
        ownership = current(AssessmentRunner::Ownership, account)
        missing = []
        missing << :category unless asset&.evidence_status == "confirmed"
        missing << :ownership unless ownership&.evidence_status == "confirmed" && ownership.fraction
        if missing.include?(:category)
          return Row.new(account: account, asset: asset, ownership: ownership, status: :needs_review,
            reason: "unconfirmed_category", missing: missing)
        end
        unless AssetCompatibility.valid?(type: account.accountable_type, kind: asset.kind, purpose: asset.purpose,
          jewelry: asset.details["permissible_personal_use"] == true)
          return Row.new(account: account, asset: asset, ownership: ownership, status: :needs_review,
            reason: "incompatible_asset_classification", missing: missing | [:category])
        end
        result = RuleClassifier.new.call(kind: asset.kind, permissible_personal_use: asset.details["permissible_personal_use"])
        Row.new(account: account, asset: asset, ownership: ownership, status: result[:status],
          reason: result[:status].to_s, missing: missing)
      end
  end
end
