class SafeStore
  private def secret
    1
  end

  def public_count
    secret
  end
end

store = SafeStore.new
p store.secret
# ^ diagnostic: error
# ^ after.diagnostic.noErrors: true
#       ^ edit: public_count
