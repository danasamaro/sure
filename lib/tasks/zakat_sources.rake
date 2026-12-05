namespace :zakat do
  desc "Validate the operator-reviewed Palestine Hijri month CSV"
  task validate_calendar: :environment do
    path = ENV.fetch("ZAKAT_OFFICIAL_CALENDAR_CSV", Rails.root.join(Zakat::OfficialCalendarCsv::DEFAULT_PATH).to_s)
    abort "Provide a path to the calendar CSV" if path.blank?
    records = Zakat::OfficialCalendarCsv.load(path)
    abort "Add at least one reviewed announcement" if records.empty?
    Zakat::OfficialHijriCalendar.new(country: "PS", month_starts: records)
    puts "Calendar file accepted: #{records.size} Palestine month starts"
  end

  desc "Record a team-reviewed Shafii policy and official Palestinian published Nisab"
  task record_published_nisab: :environment do
    abort "Supply the team's reviewed source policy and confirm it with ZAKAT_POLICY_REVIEWED=yes" unless ENV["ZAKAT_POLICY_REVIEWED"] == "yes"

    start_date = Date.iso8601(ENV.fetch("ZAKAT_NISAB_FROM"))
    end_date = Date.iso8601(ENV.fetch("ZAKAT_NISAB_UNTIL"))
    amount = Zakat::FoundationContract.decimal(ENV.fetch("ZAKAT_NISAB_JOD"))
    official_source = URI.parse(ENV.fetch("ZAKAT_NISAB_SOURCE"))
    policy_revision = ENV.fetch("ZAKAT_NISAB_REVISION")
    references = ENV.fetch("ZAKAT_RULE_REFERENCES").split("|").map(&:strip).reject(&:blank?)
    if start_date >= end_date || !amount.positive? || references.empty? || policy_revision.blank? ||
        official_source.scheme != "https" || !Zakat::OfficialCalendarCsv::HOSTS.include?(official_source.host) || official_source.userinfo
      abort "Invalid reviewed source, date range, references or amount"
    end

    runner = Zakat::AssessmentRunner
    rules = Zakat::Rules::Shafii
    reviewed_at = Time.current
    runner::Version.transaction do
      version = runner::Version.create_or_find_by!(madhhab: rules::KEY, version: rules::VERSION) do |row|
        row.assign_attributes(artifact_digest: rules.artifact_digest, source_refs: references, reviewed_at: reviewed_at,
          effective_from: start_date, status: "approved")
      end
      version.lock!
      unless version.status == "approved" && version.artifact_digest == rules.artifact_digest &&
          version.effective_from <= start_date && (version.effective_to.nil? || version.effective_to >= end_date)
        raise ArgumentError, "Existing rules version does not cover this approved period"
      end

      policies = runner::Policy.where(rule_version_id: version.id, policy_key: "palestine_published")
      policy = policies.find_by(version: policy_revision)
      conflicting = policies.where.not(version: policy_revision).where(status: "approved")
        .where("effective_from < ? AND (effective_to IS NULL OR effective_to > ?)", end_date, start_date).exists?
      raise ArgumentError, "Approved policy periods overlap" if conflicting

      policy ||= policies.create!(version: policy_revision, basis: "authority_published", country: "PS",
        source_key: "palestinian_fatwa_council", date_policy: "official_published_period", reviewed_at: reviewed_at,
        status: "approved", effective_from: start_date, effective_to: end_date)
      unless policy.status == "approved" && policy.basis == "authority_published" && policy.country == "PS" &&
          policy.effective_from == start_date && policy.effective_to == end_date
        raise ArgumentError, "The policy already exists with different settings"
      end

      record = runner::Nisab.find_or_initialize_by(policy_id: policy.id, effective_from: start_date, revision: 1)
      input = { effective_to: end_date, currency: "JOD", amount: amount, unit: "published_threshold",
        source_ref: official_source.to_s, source_version: policy_revision, status: "verified" }
      if record.new_record?
        record.update!(**input, verified_at: reviewed_at)
      elsif input.any? { |key, value| record.public_send(key) != value }
        raise ArgumentError, "The recorded Nisab differs. Review a new policy revision."
      end
    end
    puts "Reviewed Palestine Nisab policy recorded"
  end
end
