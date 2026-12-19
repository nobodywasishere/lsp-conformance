require "file_utils"
require "./lifecycle_fixture"
require "./lifecycle_symbols"

class FolderRun
  FILE   = "inventory.cr"
  ADD    = "#{Registrations::FOLDERS} (add)"
  BOTH   = "#{Registrations::FOLDERS} (both roots)"
  REMOVE = "#{Registrations::FOLDERS} (remove)"
  KEEP   = "#{Registrations::FOLDERS} (retained root)"

  def initialize(@client : Client, @registry : Registrations, @symbols : LifecycleSymbols,
                 @root : String, @results : Hash(String, String)) : Nil
  end

  def exercise : Nil
    [ADD, BOTH, REMOVE, KEEP].each { |key| @results[key] = "unsupported" }
    unless @registry.folders?
      return
    end

    # This folder is a sibling, never a descendant of the first root.
    directory = File.tempname("second root")
    Dir.mkdir(directory)
    begin
      root = File.realpath(directory)
      fixture = LifecycleFixture.load("secondary")
      path = File.join(root, FILE)
      File.write(path, fixture.text)
      exercise_folder({uri: Client.file_uri(root), name: "Harbor"}, fixture.symbol, Client.file_uri(path))
    ensure
      FileUtils.rm_rf(directory)
    end
  end

  private def exercise_folder(folder, name, uri)
    primary = LifecycleFixture.load("primary").symbol
    original = Client.file_uri(File.join(@root, FILE))
    initial = @symbols.indexed?(primary, original, 10.seconds)
    outside = @symbols.indexed?(name, uri)
    unless @registry.folders?
      return
    end

    @client.workspace_folders << folder
    notify([folder], [] of typeof(folder))
    discovery = @symbols.workspace(name, uri)
    @results[ADD] = outside == false ? discovery : "unobserved"
    retained = @symbols.workspace(primary, original)
    @results[BOTH] = discovery == "pass" ? retained : "unobserved"
    @client.dispatch_pending(25.milliseconds)

    # Leave the file in place while checking eviction. A revoked
    # registration still allows the server to query the current folders.
    @client.workspace_folders.delete(folder)
    unless @registry.folders?
      return
    end

    notify([] of typeof(folder), [folder])
    @results[REMOVE] = discovery == "pass" ? @symbols.workspace(name, nil, uri) : "unobserved"
    @results[KEEP] = initial || retained == "pass" ? @symbols.workspace(primary, original) : "unobserved"
    @client.dispatch_pending(25.milliseconds)
  end

  private def notify(added, removed)
    @client.notify(Registrations::FOLDERS, {event: {added: added, removed: removed}})
  end
end
