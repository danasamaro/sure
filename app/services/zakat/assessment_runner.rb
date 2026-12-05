require "digest"

module Zakat
  # Internal Rails entry point. Calendar, history and policy come from trusted adapters only.
  class AssessmentRunner
    class Profile < ApplicationRecord
      self.table_name = "zakat_profiles"
    end

    class Asset < ApplicationRecord
      self.table_name = "zakat_asset_profiles"
    end

    class Ownership < ApplicationRecord
      self.table_name = "zakat_ownerships"
    end

    class Version < ApplicationRecord
      self.table_name = "zakat_rule_versions"
    end

    class Policy < ApplicationRecord
      self.table_name = "zakat_nisab_policies"
    end

    class Nisab < ApplicationRecord
      self.table_name = "zakat_nisabs"
    end

    class Assessment < ApplicationRecord
      self.table_name = "zakat_assessments"
    end

    class Item < ApplicationRecord
      self.table_name = "zakat_assessment_items"
    end

    class Event < ApplicationRecord
      self.table_name = "zakat_audit_events"
    end

    def initialize(month_starts: nil, aggregation_policy: nil, rules: Rules::Shafii.new, reviewed_inputs: ReviewedInputs.new)
      @months = month_starts
      @reviewed_inputs = reviewed_inputs
      @aggregation = aggregation_policy
      @rules = rules
    end

    def call(date:)
      user = Current.user
      raise ActiveRecord::RecordNotFound unless user && user == Current.true_user && user.family_id == Current.family&.id
      FoundationContract.date(date)
      Profile.transaction do
        profile = Profile.lock.find_by!(user_id: user.id, family_id: user.family_id)
        raise ArgumentError, "Unsupported profile" unless profile.madhhab == @rules.class::KEY &&
          CurrencyConverter::MINOR_UNITS.key?(profile.base_currency) && profile.country.present?

        assets = snapshot(user, profile, date)
        version, policy, record = approvals(profile, date)
        begin
          calendar = OfficialHijriCalendar.new(country: profile.country,
            month_starts: @months || @reviewed_inputs.months(profile.country))
          invalid_calendar = false
        rescue ArgumentError
          raise if @months # explicit internal test input must be valid
          calendar = OfficialHijriCalendar.new(country: profile.country, month_starts: [])
          invalid_calendar = true
        end
        # Production valuations use reviewed exact-date quotes only. The explicit
        # constructor policy is an internal test hook, never accepted from HTTP.
        converter = CurrencyConverter.new(rate_lookup: @aggregation ? nil : ->(from, to, day) { @reviewed_inputs.rate(from, to, day) })
        engine_for = ->(day, v) { Calculator.new(calendar: calendar, rules: @rules, converter: converter,
          aggregation_policy: @aggregation || @reviewed_inputs.aggregation(v, day)) }
        engine = engine_for.call(date, version)
        history = if block_given?
          yield(profile.id, date, profile.base_currency)
        elsif version && policy && record
          # Avoid historical queries when today's snapshot cannot be valued.
          today = engine.daily_observation(assets: assets, date: date, currency: profile.base_currency,
            threshold: record.attributes.symbolize_keys)
          if today && today.wealth >= today.nisab
            HawlHistoryProvider.new(snapshot: ->(day) { snapshot(user, profile, day) },
              approvals: ->(day) { approvals(profile, day) }, engine_for: engine_for,
              currency: profile.base_currency,
              acquisition_review: ->(day, v, p, n, daily_assets, observation) {
                @reviewed_inputs.acquisition(profile_id: profile.id, date: day, currency: profile.base_currency,
                  version: v, policy: p, record: n, assets: daily_assets, observation: observation)
              }).call(date: date)
          else
            {}
          end
        else
          {}
        end
        days = history.fetch(:history, [])
        crossing = history.fetch(:history_starts_at_crossing, false)

        if days.any? && !block_given?
          share_lookup = HawlTransferReview.historical_share_lookup(
            snapshot: ->(day) { snapshot(user, profile, day) },
            classifier: RuleClassifier.new(rules: @rules)
          )

          transfer_review = HawlTransferReview.from_database(
            user: user,
            from: days.first.date,
            to: days.last.date,
            eligible_share: share_lookup
          )

          original_days = days
          days = transfer_review.annotate(days)

          unverified_income = days.zip(original_days).any? do |day, original|
            day.acquisition == :unknown && original.acquisition == :none
          end
        end
        result = engine.call(date: date, currency: profile.base_currency, assets: assets,
          threshold: record&.attributes&.symbolize_keys, history: days, history_starts_at_crossing: crossing)
        result[:reasons] |= [ "invalid_reviewed_inputs" ] if @reviewed_inputs.invalid || invalid_calendar
        if unverified_income || history[:missing_acquisition_review]
          result[:reasons] |= [ "acquisition_requires_review" ]
        end
        result[:reasons] |= [ "unapproved_rules" ] unless version
        result[:reasons] |= [ "missing_or_ambiguous_policy" ] unless policy
        result[:reasons] |= [ "missing_nisab" ] unless record
        if result[:reasons].any?
          result.merge!(status: "needs_review", zakat_due: nil, due_unrounded: nil, estimated_zakat: nil)
        end
        # Payable allocations are saved only after ALL approval and history gates.
        result[:items].each do |item|
          next unless result[:reasons].empty? && !result[:zakat_due].nil?
          next if item[:classification] == "unresolved"
          amount = if item[:classification] == "excluded" || result[:status] != "completed"
            "0"
          else
            item[:evidence].fetch(:estimate_amount)
          end
          item[:evidence] = item[:evidence].merge(due_amount: amount, due_currency: profile.base_currency)
        end
        result[:history] = days.map(&:to_h)
        result[:history_starts_at_crossing] = crossing
        result[:policy] = policy&.attributes
        result[:rule_digest] = version&.artifact_digest
        result[:rule_sources] = version&.source_refs || []
        persist(profile, version, record, result)
      end
    end

    # Read-only operator export. Explicit profile and user must match; no Current or HTTP parameters.
    def review_packet(profile:, user:, from:, to:)
      raise ArgumentError, "Profile/user mismatch" unless profile.user_id == user.id && profile.family_id == user.family_id
      raise ArgumentError, "Unsupported profile" unless profile.madhhab == @rules.class::KEY && CurrencyConverter::MINOR_UNITS.key?(profile.base_currency)
      calendar = OfficialHijriCalendar.new(country: profile.country, month_starts: @reviewed_inputs.months(profile.country))
      converter = CurrencyConverter.new(rate_lookup: ->(source, target, day) { @reviewed_inputs.rate(source, target, day) })
      engine_for = ->(day, version) { Calculator.new(calendar: calendar, rules: @rules, converter: converter,
        aggregation_policy: @reviewed_inputs.aggregation(version, day)) }
      ReviewPacket.new(profile: profile, snapshot: ->(day) { snapshot(user, profile, day) },
        approvals: ->(day) { approvals(profile, day) }, engine_for: engine_for).build(from: from, to: to)
    end

    private
      def effective(scope, date)
        scope.where("effective_from <= ? AND (effective_to IS NULL OR effective_to > ?)", date, date)
      end

      def single(scope)
        rows = scope.limit(2).to_a
        rows.first if rows.one?
      end

      def approvals(profile, date)
        version = effective(Version.where(madhhab: profile.madhhab, status: "approved",
          version: @rules.class::VERSION), date)
        version = single(version)
        return [] unless version && version.artifact_digest == @rules.class.artifact_digest

        policies = effective(
          Policy.where(rule_version_id: version.id, status: "approved"),
          date
        )

        # Priority 1: approved local authority threshold.
        official = policies.where(
          basis: "authority_published",
          country: profile.country
        ).limit(2).to_a

        # Conflicting official policies require review.
        return [version] if official.size > 1

        if official.one?
          policy = official.first
          records = effective(
            Nisab.where(policy_id: policy.id, status: "verified"),
            date
          ).limit(2).to_a

          return [version, policy] if records.size > 1

          if records.one?
            record = records.first

            valid = record.unit == "published_threshold" &&
              CurrencyConverter::MINOR_UNITS.key?(record.currency)

            return [version, policy, valid ? record : nil]
          end
        end

        # Priority 2: approved gold-based policy.
        gold = policies.where(
          basis: "gold",
          country: [nil, profile.country]
        ).where(
          fine_weight_grams: @rules.gold_nisab_grams
        ).limit(2).to_a

        return [version] if gold.size > 1

        if gold.one?
          policy = gold.first

          record = single(effective(
            Nisab.where(policy_id: policy.id, status: "verified"),
            date
          ))

          valid = record &&
            record.unit == "price_per_gram" &&
            record.observed_on == date &&
            CurrencyConverter::MINOR_UNITS.key?(record.currency)

          return [version, policy, valid ? record : nil]
        end

        official.one? ? [version, official.first, nil] : [version]
      end

      def snapshot(user, profile, date)
        accounts = user.accessible_accounts.where(family_id: profile.family_id).reorder(:id).to_a
        scope = { profile_id: profile.id, family_id: profile.family_id, account_id: accounts.map(&:id) }
        assets = effective(Asset.where(scope), date).group_by(&:account_id)
        shares = effective(Ownership.where(scope), date).group_by(&:account_id)
        balances = Balance.where(account_id: scope[:account_id], date: date).group_by { |b| [ b.account_id, b.currency ] }
        accounts.map do |account|
          asset_rows = assets.fetch(account.id, [])
          share_rows = shares.fetch(account.id, [])
          asset = asset_rows.first if asset_rows.one?
          share = share_rows.first if share_rows.one?
          matches = balances.fetch([ account.id, account.currency ], [])
          unless asset&.evidence_status == "confirmed"
            next { id: account.id, problem: "unconfirmed_category" }
          end
          unless AssetCompatibility.valid?(type: account.accountable_type, kind: asset.kind, purpose: asset.purpose,
            jewelry: asset.details["permissible_personal_use"] == true)
            next { id: account.id, problem: "incompatible_asset_classification" }
          end
          { id: account.id, kind: asset.kind, currency: account.currency,
            balance: matches.one? ? matches.first.end_balance : nil,
            fraction: share&.evidence_status == "confirmed" ? share.fraction : nil,
            permissible_personal_use: asset.details["permissible_personal_use"],
            evidence: { asset_id: asset.id, ownership_id: share&.id, balance_id: matches.one? ? matches.first.id : nil } }
        end
      end

      def persist(profile, version, record, result)
        scope = Assessment.where(family_id: profile.family_id, profile_id: profile.id, assessment_date: result[:date])
        digest = Digest::SHA256.hexdigest(ActiveSupport::JSON.encode(result))
        key = { input_generation: profile.input_generation, input_digest: digest }
        previous = scope.order(revision: :desc).first
        return previous if previous && previous.input_digest == digest && previous.input_generation == profile.input_generation

        # A -> B -> A needs a fresh generation to preserve the revision chain.
        if scope.exists?(key)
          profile.update!(input_generation: profile.input_generation + 1)
          key[:input_generation] = profile.input_generation
        end
        row = scope.create!(**key, revision: previous ? previous.revision + 1 : 1, supersedes_id: previous&.id,
          rule_version_id: version&.id, nisab_id: record&.id, base_currency: profile.base_currency,
          status: result[:reasons].empty? ? "complete" : "incomplete", reason_codes: result[:reasons],
          nisab_amount: result[:nisab], zakatable_total: result[:zakatable_wealth],
          due_unrounded: result[:due_unrounded], due_amount: result[:zakat_due], evidence: result.except(:items))
        result[:items].each do |item|
          Item.create!(**item, family_id: profile.family_id, assessment_id: row.id, valuation_date: result[:date])
        end
        Event.create!(family_id: profile.family_id, profile_id: profile.id, actor_user_id: profile.user_id,
          event_type: "assessment_created", occurred_at: Time.current, metadata: { assessment_id: row.id })
        row
      end
  end
end
