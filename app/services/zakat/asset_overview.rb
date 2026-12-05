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

    def save_with_start_date(account:, effective_from: nil, **attributes)
      return save(account: account, **attributes) if effective_from.blank?

      raw = effective_from.to_s
      raise ArgumentError, "invalid_start_date" unless raw.match?(/\A\d{4}-\d{2}-\d{2}\z/)

      start_date = Date.iso8601(raw)
      raise ArgumentError, "future_start_date" if start_date > @date

      AssessmentRunner::Profile.transaction do
        @profile.lock!

        authorized = find_account!(account.id)

        if scope(AssessmentRunner::Asset, authorized).exists? ||
            scope(AssessmentRunner::Ownership, authorized).exists?
          raise ArgumentError, "existing_ownership_history"
        end

        historical = self.class.new(
          user: @user,
          profile: @profile,
          date: start_date
        )

        historical.save(account: authorized, **attributes)
      end
    rescue Date::Error
      raise ArgumentError, "invalid_start_date"
    end

    def save(account:, kind:, purpose:, ownership_percent:, permissible_personal_use:)
      raise ArgumentError, "unsupported_kind" unless AssetCompatibility.kinds(account.accountable_type).include?(kind) || kind == "unknown"
      unless kind == "unknown" || AssetCompatibility.valid?(type: account.accountable_type, kind: kind, purpose: purpose, jewelry: permissible_personal_use)
        raise ArgumentError, "incompatible_asset_classification"
      end
      if kind == "unknown"
        purpose = nil
        permissible_personal_use = false
      end
      raise ArgumentError, "unsupported_purpose" unless Capabilities.purpose_supported?(purpose)
      pct = ownership_percent.to_s.strip.empty? ? nil : BigDecimal(ownership_percent.to_s, exception: false)
      raise ArgumentError, "invalid_ownership" if !ownership_percent.to_s.strip.empty? && !(pct&.finite? && pct.between?(0, 100))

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

    # All selected rows are authorized and validated; any failure rolls back the batch.
    def save_bulk(ids:, kind:, purpose:, ownership_percent:, permissible_personal_use:)
      ids = Array(ids).map(&:to_s).uniq
      raise ArgumentError, "select_assets" if ids.empty? || ids.size > 500
      raise ArgumentError, "invalid_ownership" if ownership_percent.to_s.strip.empty?
      AssessmentRunner::Profile.transaction do
        @profile.lock!
        selected = accounts.where(id: ids).to_a
        raise ActiveRecord::RecordNotFound unless selected.size == ids.size
        selected.each do |account|
          save(account: account, kind: kind, purpose: purpose, ownership_percent: ownership_percent,
            permissible_personal_use: permissible_personal_use)
        end
      end
    end

    # Read-only suggestions. Existing confirmed categories and ownership are preserved.
    Proposal = Struct.new(:row, :kind, :purpose, :category_change, :ownership_change, keyword_init: true)

    def auto_proposals
      rows.filter_map do |row|
        confirmed = row.asset&.evidence_status == "confirmed"
        owned = row.ownership&.evidence_status == "confirmed" && !row.ownership.fraction.nil?
        # Disputed evidence needs individual review, not a bulk confirmation.
        next if row.asset&.evidence_status == "disputed" || row.ownership&.evidence_status == "disputed"
        next if confirmed && owned
        if confirmed
          next unless AssetCompatibility.valid?(type: row.account.accountable_type, kind: row.asset.kind,
            purpose: row.asset.purpose, jewelry: row.asset.details["permissible_personal_use"] == true)
          kind, purpose = row.asset.kind, row.asset.purpose
        else
          suggestion = AutoClassification.suggest(type: row.account.accountable_type, subtype: row.account.subtype)
          next unless suggestion
          kind, purpose = suggestion
          next unless AssetCompatibility.valid?(type: row.account.accountable_type, kind: kind, purpose: purpose)
        end
        Proposal.new(row: row, kind: kind, purpose: purpose, category_change: !confirmed, ownership_change: !owned)
      end
    end

    def save_auto(ids:, ownership_percent:, generation:, preview_date:, effective_from: nil)
      start = @date
      if effective_from.present?
        raise ArgumentError, "invalid_start_date" unless effective_from.to_s.match?(/\A[0-9]{4}-[0-9]{2}-[0-9]{2}\z/)
        start = Date.iso8601(effective_from.to_s)
        raise ArgumentError, "future_start_date" if start > @date
      end
      ids = Array(ids).map(&:to_s).uniq
      raise ArgumentError, "select_assets" if ids.empty? || ids.size > 500
      pct = BigDecimal(ownership_percent.to_s, exception: false)
      raise ArgumentError, "invalid_ownership" unless pct&.finite? && pct.between?(0, 100)
      AssessmentRunner::Profile.transaction do
        @profile.lock!
        raise ArgumentError, "stale_auto_preview" unless generation.to_s == @profile.input_generation.to_s && preview_date.to_s == @date.iso8601
        selected = accounts.where(id: ids).to_a
        raise ActiveRecord::RecordNotFound unless selected.size == ids.size
        proposals = auto_proposals.index_by { |p| p.row.account.id.to_s }
        raise ArgumentError, "stale_auto_preview" unless ids.all? { |id| proposals.key?(id) }
        source = "user_declared:#{@user.id}"
        ids.each do |id|
          proposal = proposals.fetch(id)
          account = proposal.row.account
          if start < @date
            if scope(AssessmentRunner::Asset, account).exists? || scope(AssessmentRunner::Ownership, account).exists?
              raise ArgumentError, "Past dates require new accounts only. Deselect accounts with saved history."
            end
            save_with_start_date(account: account, effective_from: start.iso8601,
              kind: proposal.kind, purpose: proposal.purpose, ownership_percent: ownership_percent,
              permissible_personal_use: false)
            next
          end
          if proposal.category_change
            upsert(AssessmentRunner::Asset, account, kind: proposal.kind, purpose: proposal.purpose,
              details: { "permissible_personal_use" => false }, evidence_status: "confirmed", evidence_source: source)
          end
          if proposal.ownership_change
            upsert(AssessmentRunner::Ownership, account, fraction: pct / 100,
              evidence_status: "confirmed", evidence_source: source, confirmed_at: Time.current)
          end
        end
        @profile.update!(input_generation: @profile.input_generation + 1) if start == @date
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
        status = result[:status]
        reason = asset.kind == "investment_gold" && status == :needs_review ? "gold_valuation_requires_review" : status.to_s
        if status == :zakatable
          balance = BigDecimal(account.balance.to_s, exception: false)
          if !balance&.finite? || balance.negative?
            status = :needs_review
            reason = balance&.finite? && balance.negative? ? "negative_balance" : "invalid_current_balance"
          elsif missing.include?(:ownership)
            status = :needs_review
            reason = "unknown_ownership"
          end
        end
        Row.new(account: account, asset: asset, ownership: ownership, status: status,
          reason: reason, missing: missing)
      end
  end
end
