require "./client"

# Observe the index through standard requests. Providers may include extra
# fuzzy matches and use either SymbolInformation or WorkspaceSymbol.
class LifecycleSymbols
  def initialize(@client : Client, @caps : JSON::Any, @budget : Time::Span = 1.second) : Nil
  end

  def indexed?(name : String, uri : String, limit : Time::Span = @budget) : Bool?
    unless Protocol.supported?(@caps, "workspaceSymbol")
      return
    end

    locations(name, Time.instant + limit).includes?(identity(uri))
  rescue Client::ResponseError | Client::RequestTimeout | KeyError | TypeCastError
    nil
  end

  def workspace(name : String, target : String?, removed : String? = nil) : String
    unless Protocol.supported?(@caps, "workspaceSymbol")
      return "unobserved"
    end

    observe do |deadline|
      uris = locations(name, deadline)
      if removed && uris.includes?(identity(removed))
        "stale"
      elsif target && !uris.includes?(identity(target))
        uris.empty? ? "missing" : "wrong"
      else
        "pass"
      end
    end
  end

  def cell(uri : String, name : String, previous : String? = nil) : String
    unless Protocol.supported?(@caps, "documentSymbol")
      return cell_index(uri, name, previous)
    end

    observe do |deadline|
      params = {textDocument: {uri: uri}}
      result = @client.request("textDocument/documentSymbol", params, deadline - Time.instant)
      names = result.raw.nil? ? [] of String : outline(result, uri)
      if previous && names.includes?(previous)
        "stale"
      elsif names.includes?(name)
        "pass"
      else
        names.empty? ? "missing" : "wrong"
      end
    end
  end

  private def cell_index(uri, name, previous)
    status = workspace(name, uri)
    if status == "pass" && previous
      return workspace(previous, nil, uri)
    end

    status
  end

  private def outline(result, uri) : Array(String)
    result.as_a.flat_map do |item|
      location = item["location"]?
      if location && identity(location["uri"].as_s) != identity(uri)
        next [] of String
      end

      names = [item["name"].as_s.lchop("::")]
      if children = item["children"]?.try(&.as_a?)
        names.concat(outline(JSON::Any.new(children), uri))
      end

      names
    end
  end

  private def locations(name, deadline)
    response = @client.request("workspace/symbol", {query: name}, deadline - Time.instant)
    if response.raw.nil?
      return [] of String
    end

    response.as_a.compact_map do |symbol|
      if symbol["name"] == name || symbol["name"] == "::#{name}"
        identity(symbol["location"]["uri"].as_s)
      end
    end
  end

  private def identity(value)
    uri = URI.parse(value)
    if uri.scheme == "file" && uri.host.to_s.in?("", "localhost")
      return "file:" + URI.decode(uri.path)
    end

    value
  end

  private def observe(&)
    deadline = Time.instant + @budget
    status = "timeout"
    loop do
      status = yield deadline
      if status == "pass" || Time.instant + 25.milliseconds >= deadline
        return status
      end

      sleep 25.milliseconds
    end
  rescue Client::RequestTimeout
    status || "timeout"
  rescue Client::ResponseError
    "rpc-error"
  rescue KeyError | TypeCastError
    "invalid"
  end
end
