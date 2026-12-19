class Locker
  protected def code : Int32
  #             ^ label: protected_code
    42
  end

  private def valid? : Bool
  #           ^ label: private_check
    true
  end

  def compare(other : self)
    if valid?
    #  ^ definition: private_check
      other.code == code
      #     ^ definition: protected_code
    else
      false
    end
  end
end

matches = Locker.new.compare(Locker.new)
#                    ^ completion.includes: compare
#                    ^ completion.excludes: code, valid?
p matches
# ^ hover.type: Bool
