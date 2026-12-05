module Zakat
  class HawlTransferReview

    def self.historical_share_lookup(snapshot:, classifier: RuleClassifier.new)
      shares_by_date = {}

      lambda do |entry|
        next nil unless entry.date && entry.account_id

        shares = shares_by_date[entry.date] ||= eligible_shares(
          assets: snapshot.call(entry.date),
          classifier: classifier
        )

        shares[entry.account_id]
      end
    end

    def self.eligible_shares(assets:, classifier: RuleClassifier.new)
      assets.each_with_object({}) do |asset, shares|
        next if asset[:problem]
        next unless asset[:id] && asset[:kind]

        fraction = asset[:fraction]
        next unless fraction.is_a?(Numeric)
        next unless fraction.finite? && fraction.positive? && fraction <= 1

        classification = classifier.call(
          kind: asset[:kind],
          permissible_personal_use: asset[:permissible_personal_use]
        )

        next unless classification[:status] == :zakatable

        shares[asset[:id]] = fraction
      end
    end

    def self.from_database(user:, from:, to:, eligible_share:)
      raise ArgumentError, "Invalid date range" unless
        from.is_a?(Date) && to.is_a?(Date) && from <= to

      entries = load_entries(
        user: user,
        from: from,
        to: to
      )

      transfers = load_transfers(
        user: user,
        from: from,
        to: to
      )

      new(
        entries: entries,
        transfers: index_transfers(transfers),
        eligible_share: eligible_share
      )
    end

    def self.load_entries(user:, from:, to:)
      accounts = user.accessible_accounts.where(
        family_id: user.family_id
      )

      Entry.where(
        account_id: accounts.reselect(:id).reorder(nil),
        entryable_type: "Transaction",
        date: from..to
      ).preload(:entryable).order(:date, :id).to_a
    end

    def self.load_transfers(user:, from:, to:)
      accounts = user.accessible_accounts.where(
        family_id: user.family_id
      )

      transaction_ids = Entry.where(
        account_id: accounts.reselect(:id).reorder(nil),
        entryable_type: "Transaction",
        date: from..to
      ).select(:entryable_id)

      Transfer.where(
        inflow_transaction_id: transaction_ids,
        outflow_transaction_id: transaction_ids
      ).includes(
        inflow_transaction: :entry,
        outflow_transaction: :entry
      ).to_a
    end

    def self.index_transfers(transfers)
      index = {}

      transfers.each do |transfer|
        ids = [
          transfer.inflow_transaction_id,
          transfer.outflow_transaction_id
        ].compact.uniq

        ids.each do |id|
          index[id] ||= []
          index[id] << transfer
        end
      end

      index
    end

    def initialize(entries:, transfers:, eligible_share:)
      @entries = entries
      @transfers = transfers
      @eligible_share = eligible_share
    end

    def annotate(history)
      entries_by_day = @entries.group_by(&:date)
      history.map do |day|
        issue = entries_by_day.fetch(day.date, []).filter_map { |entry| reason(entry) }
        if issue.include?(:uncertain_transfer)
          observation(day, :uncertain_transfer)
        elsif issue.include?(:unverified_inflow) && day.acquisition != :independent
          observation(day, :unknown)
        else
          day
        end
      end
    end

    private

      def observation(day, acquisition)
        day.class.new(**day.to_h.merge(acquisition: acquisition))
      end

      def reason(entry)
        transaction = entry.entryable
        links = @transfers.fetch(entry.entryable_id, [])
        if links.any? || transaction&.transfer?
          return :uncertain_transfer unless links.one? && internal?(links.first)
        elsif entry.amount.negative?
          return :uncertain_transfer if transaction.nil? || transaction.pending?
          return :unverified_inflow
        end

        nil
      end

      def internal?(transfer)
        return false unless transfer.confirmed?

        inflow = transfer.inflow_transaction
        outflow = transfer.outflow_transaction
        return false unless inflow && outflow && !inflow.pending? && !outflow.pending?

        deposit = inflow.entry
        debit = outflow.entry
        return false unless deposit && debit && deposit.account_id != debit.account_id
        return false unless deposit.date == debit.date && deposit.currency == debit.currency
        return false unless deposit.amount.negative? && debit.amount.positive? && (deposit.amount + debit.amount).zero?

        share = @eligible_share.call(deposit)
        share && share.positive? && share == @eligible_share.call(debit)
      end
  end
end
