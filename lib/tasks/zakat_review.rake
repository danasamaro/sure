namespace :zakat do
  desc 'Import reviewed rule, policy and Nisab records from an operator supplied JSON file; never overwrite records'
  task import_reviewed: :environment do
    data = JSON.parse(File.read(ENV.fetch('ZAKAT_IMPORT_FILE')))
    runner = Zakat::AssessmentRunner
    rules = Zakat::Rules::Shafii
    # No automatic approval: operator must supply explicit review evidence.
    check = ->(row, status) do
      if row.fetch('status') == status
        %w[reviewer review_reference].each { |key| raise ArgumentError, "Missing #{key}" if row[key].to_s.strip.empty? }
      end
    end
    insert = ->(klass, key, attrs) do
      row = klass.find_by(key)
      if row
        candidate = klass.new(key.merge(attrs))
        raise ArgumentError, "Existing #{klass.name} differs; use explicit review/revision workflow" unless attrs.keys.all? { |k| row[k] == candidate[k] }
        row
      else
        klass.create!(key.merge(attrs))
      end
    end
    runner::Version.transaction(requires_new: true) do
      v = data.fetch('rule')
      check.call(v, 'approved')
      raise ArgumentError, 'Rule digest mismatch' unless v.fetch('artifact_digest') == rules.artifact_digest
      version = insert.call(runner::Version, { madhhab: rules::KEY, version: rules::VERSION },
        v.slice('artifact_digest','source_refs','effective_from','effective_to','reviewed_at','status').symbolize_keys)
      data.fetch('policies', []).each do |p|
        check.call(p, 'approved')
        raise ArgumentError, 'Unsupported policy' unless %w[gold authority_published].include?(p.fetch('basis'))
        if p['basis'] == 'gold'
          raise ArgumentError, 'Gold benchmark mismatch' unless BigDecimal(p.fetch('fine_weight_grams').to_s) == rules.new.gold_nisab_grams
        end
        policy = insert.call(runner::Policy, { rule_version_id: version.id, policy_key: p.fetch('policy_key'), version: p.fetch('version') },
          p.slice('basis','country','source_key','effective_from','effective_to','fine_weight_grams','fixing','date_policy','reviewed_at','status').symbolize_keys)
        p.fetch('nisabs', []).each do |n|
          check.call(n, 'verified')
          raise ArgumentError, 'Unsupported currency' unless Zakat::CurrencyConverter::MINOR_UNITS.key?(n.fetch('currency'))
          raise ArgumentError, 'Invalid unit' unless n.fetch('unit') == (p['basis'] == 'gold' ? 'price_per_gram' : 'published_threshold')
          if p['basis'] == 'gold'
            raise ArgumentError, 'Gold quote must be date-specific' unless n.fetch('observed_on') == n.fetch('effective_from') && Date.iso8601(n.fetch('effective_to')) == Date.iso8601(n.fetch('observed_on')) + 1
          end
          insert.call(runner::Nisab, { policy_id: policy.id, effective_from: Date.iso8601(n.fetch('effective_from')), revision: 1 },
            n.slice('effective_to','observed_on','published_at','verified_at','currency','amount','unit','source_ref','source_version','status').symbolize_keys)
        end
      end
    end
    puts 'Import completed; existing records were not overwritten.'
  end
end
