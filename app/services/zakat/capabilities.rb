module Zakat
  # Single source of truth for what the UI may offer and the backend will accept.
  # Architecture-defined options come from Stage 1 (FoundationContract); options
  # with an implemented engine come from Stage 2 classes. Nothing is listed twice.
  module Capabilities
    SUPPORTED_MADHHABS = [ Rules::Shafii::KEY ].freeze
    SUPPORTED_CURRENCIES = CurrencyConverter::MINOR_UNITS.keys.freeze
    # Nisab bases AssessmentRunner#approvals can actually value.
    SUPPORTED_POLICY_BASES = %w[gold authority_published].freeze
    PURPOSES = %w[personal_use savings investment trading rental_income other].freeze

    Option = Struct.new(:key, :supported, keyword_init: true)

    module_function

    def madhhabs
      FoundationContract::MADHHABS.map { |k| Option.new(key: k, supported: madhhab_supported?(k)) }
    end

    # All currencies Sure defines; only those the converter has minor units for are usable.
    def currencies
      codes = Money::Currency.all_instances.map(&:iso_code)
      (SUPPORTED_CURRENCIES | codes.map { |c| c.to_s.upcase }).sort.map { |c| Option.new(key: c, supported: currency_supported?(c)) }
    end

    def policies(country: nil, date: Date.current)
      AssessmentRunner::Policy.where.not(status: "retired").order(:policy_key, :version).map do |p|
        Option.new(key: p.policy_key, supported: policy_supported?(p.policy_key, country: country, date: date))
      end.uniq(&:key)
    end

    def asset_kinds = Rules::Shafii::KINDS

    def madhhab_supported?(key) = SUPPORTED_MADHHABS.include?(key.to_s)
    def currency_supported?(code) = SUPPORTED_CURRENCIES.include?(code.to_s)
    def purpose_supported?(value) = value.blank? || PURPOSES.include?(value.to_s)
    def kind_supported?(kind) = asset_kinds.include?(kind.to_s)

    def policy_supported?(key, country: nil, date: Date.current)
      versions = AssessmentRunner::Version.where(madhhab: Rules::Shafii::KEY, version: Rules::Shafii::VERSION,
        artifact_digest: Rules::Shafii.artifact_digest, status: "approved").where("effective_from <= ? AND (effective_to IS NULL OR effective_to > ?)", date, date)
      policies = AssessmentRunner::Policy.where(rule_version_id: versions.select(:id), policy_key: key.to_s,
        status: "approved", basis: SUPPORTED_POLICY_BASES).where("effective_from <= ? AND (effective_to IS NULL OR effective_to > ?)", date, date)
      policies = policies.where("(basis = ? AND country = ?) OR (basis = ? AND (country IS NULL OR country = ?))", "authority_published", country, "gold", country)
      policies.limit(2).count == 1
    end
  end
end
