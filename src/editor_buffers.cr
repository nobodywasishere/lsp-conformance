require "uri"

# Only the lifecycle harness supplies snapshots. Resolving a URI never
# opens a path, follows a symlink or fetches a network resource.
class EditorBuffers
  alias Snapshot = NamedTuple(text: String, version: Int32)
  @documents = {} of String => Snapshot

  def remember(path : String, text : String) : Nil
    @documents[path] = {text: text, version: 1}
  end

  def [](path : String) : Snapshot?
    @documents[path]?
  end

  def commit(changes : Hash(String, Snapshot)) : Nil
    unless changes.each_key.all? { |path| @documents.has_key?(path) }
      raise "Unknown editor buffer"
    end
    @documents.merge!(changes)
  end

  def self.parse_uri(value : String) : URI?
    if !value.matches?(/\A[A-Za-z][A-Za-z0-9+.-]*:[^\s\x00-\x1f]+\z/) || value.matches?(/%(?![0-9a-f]{2})/i)
      return
    end
    URI.parse(value)
  rescue URI::Error | ArgumentError | OverflowError
    nil
  end

  def self.local_path(uri : URI) : String?
    unless uri.scheme == "file" && uri.host.to_s.downcase.in?("", "localhost")
      return
    end
    if uri.user || uri.password || uri.port || uri.query || uri.fragment
      return
    end
    if !uri.path.starts_with?('/') || uri.path.matches?(/%(?:2f|5c|00)/i)
      return
    end
    path = URI.decode(uri.path)
    unless path.valid_encoding?
      return
    end
    if path.split('/').includes?("..")
      return
    end
    path.gsub(/(?:\/\.)+\//, "/")
  end
end
