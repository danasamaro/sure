module Zakat
  # Backend gate for zakat_profiles: rejects unsupported options even if the UI is bypassed.
  class ProfileSettings
    Result = Struct.new(:profile, :errors, keyword_init: true) do
      def success? = errors.empty?
    end

    def initialize(user:)
      @user = user
    end

    def profile
      AssessmentRunner::Profile.find_by(family_id: @user.family_id, user_id: @user.id)
    end

    def update(params)
      madhhab = params[:madhhab].to_s
      currency = params[:base_currency].to_s.upcase
      country = params[:country].to_s.upcase
      policy = params[:preferred_policy_key].to_s.presence
      errors = []
      errors << :unsupported_madhhab unless Capabilities.madhhab_supported?(madhhab)
      errors << :unsupported_currency unless Capabilities.currency_supported?(currency)
      errors << :invalid_country unless /\A[A-Z]{2}\z/.match?(country)
      errors << :unsupported_policy if policy && !Capabilities.policy_supported?(policy, country: country, date: @user.family.local_date)
      return Result.new(profile: profile, errors: errors) if errors.any?

      record = profile || AssessmentRunner::Profile.new(family_id: @user.family_id, user_id: @user.id)
      record.assign_attributes(madhhab: madhhab, base_currency: currency, country: country, preferred_policy_key: policy)
      record.lock_version = params[:lock_version].to_i if record.persisted? && params[:lock_version].present?
      record.save!
      Result.new(profile: record, errors: [])
    end
  end
end
