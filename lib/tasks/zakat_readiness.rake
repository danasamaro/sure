namespace :zakat do
  desc 'Read-only readiness summary, no approval or financial data changes'
  task readiness: :environment do
    r = Zakat::AssessmentRunner
    rules = Zakat::Rules::Shafii
    puts "Rule version: #{rules::VERSION}"
    puts "Artifact digest: #{rules.artifact_digest}"
    puts "Matching approved rule records: #{r::Version.where(madhhab: rules::KEY, version: rules::VERSION, artifact_digest: rules.artifact_digest, status: 'approved').count}"
    puts "Approved policies (all versions): #{r::Policy.where(status: 'approved').count}"
    puts "Verified Nisab records (all versions): #{r::Nisab.where(status: 'verified').count}"
    puts "Reviewed input file configured: #{ENV['ZAKAT_REVIEWED_INPUTS_FILE'].to_s.empty? ? 'no' : 'yes'}"
    puts "Input file shape valid: #{!Zakat::ReviewedInputs.new.invalid}"
    puts 'Latest assessment results by profile (IDs only):'
    r::Profile.find_each do |profile|
      row = r::Assessment.where(profile_id: profile.id, family_id: profile.family_id).order(assessment_date: :desc, revision: :desc).first
      puts "#{profile.id} | #{profile.country} | #{profile.base_currency} | #{row ? "#{row.assessment_date} rev #{row.revision}: #{row.status}; #{row.reason_codes.join(', ')}" : 'no assessment'}"
    end
  end

  desc 'Export private, draft review candidates for one explicit profile; stdout only'
  task review_packet: :environment do
    profile = Zakat::AssessmentRunner::Profile.find(ENV.fetch('ZAKAT_PROFILE_ID'))
    user = User.find(profile.user_id)
    from = Date.iso8601(ENV.fetch('ZAKAT_FROM'))
    to = Date.iso8601(ENV.fetch('ZAKAT_TO'))
    packet = Zakat::AssessmentRunner.new.review_packet(profile: profile, user: user, from: from, to: to)
    puts JSON.pretty_generate(packet.as_json)
  end
end
