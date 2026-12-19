class PublicMenu
  def visible_choice : Int32
    hidden_choice
  end

  private def hidden_choice : Int32
    1
  end
end

PublicMenu.new.visible_choice
#              ^ completion.includes: visible_choice
#              ^ completion.excludes: hidden_choice
