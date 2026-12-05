require 'date'
require 'json'
require_relative 'reviewed_inputs'

module Zakat
  # Operator-only, read-only review candidate. Never accepts a user-submitted approval.
  # Contains private account identifiers and valuations; store outside the repository.
  class ReviewPacket
    def initialize(profile:, snapshot:, approvals:, engine_for:)
      @profile, @snapshot, @approvals, @engine_for = profile, snapshot, approvals, engine_for
    end

    def build(from:, to:)
      raise ArgumentError, 'Invalid review period (maximum 401 days)' unless from.instance_of?(Date) && to.instance_of?(Date) && (0..400).cover?((to - from).to_i)
      {
        purpose: 'REVIEW CANDIDATES ONLY — not approved, not importable as approval',
        profile_id: @profile.id.to_s, country: @profile.country, currency: @profile.base_currency,
        days: (from..to).map { |day| candidate(day) }
      }
    end

    private
      def candidate(day)
        assets = @snapshot.call(day)
        version, policy, record = @approvals.call(day)
        entry = { date: day.iso8601, assets: assets, missing: [] }
        entry[:missing] << 'approved_rule' unless version
        entry[:missing] << 'approved_nisab_policy' unless policy
        entry[:missing] << 'verified_nisab' unless record
        return entry unless version && policy && record
        observation = @engine_for.call(day, version).daily_observation(assets: assets, date: day,
          currency: @profile.base_currency, threshold: record.attributes.symbolize_keys)
        unless observation
          entry[:missing] << 'complete_dated_valuation_or_reviewed_fx'
          return entry
        end
        entry[:hawl_review_candidate] = {
          profile_id: @profile.id.to_s, date: day.iso8601, currency: @profile.base_currency,
          rule_digest: version.artifact_digest, status: 'draft', reviewer: nil, reviewed_at: nil,
          source: nil, complete_account_coverage: false, acquisition: nil,
          input_digest: ReviewedInputs.acquisition_digest(profile_id: @profile.id, date: day,
            currency: @profile.base_currency, version: version, policy: policy, record: record,
            assets: assets, observation: observation)
        }
        entry[:wealth] = observation.wealth.to_s('F')
        entry[:nisab] = observation.nisab.to_s('F')
        entry
      end
  end
end
