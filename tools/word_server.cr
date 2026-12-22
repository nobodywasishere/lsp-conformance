require "./words"

# A baseline for comparing scores: `crystal build tools/word_server.cr -o words`.
words = Words.new

while header = STDIN.gets
  length = header.lchop("Content-Length:").strip.to_i
  STDIN.read_line
  message = JSON.parse(STDIN.read_string(length))
  method = message["method"]?.try(&.as_s)

  case method
  when "exit"
    break
  when "textDocument/didOpen"
    document = message["params"]["textDocument"]
    words.open(document["uri"].as_s, document["text"].as_s)
  when "textDocument/didChange"
    # Each change replaces the entire text, so only the last one matters.
    changes = message["params"]["contentChanges"].as_a
    words.open(message["params"]["textDocument"]["uri"].as_s, changes.last["text"].as_s)
  end

  if method && (id = message["id"]?)
    result = words.answer(method, message["params"]? || JSON::Any.new(nil))
    body = %({"jsonrpc":"2.0","id":#{id.to_json},"result":#{result}})
    STDOUT << "Content-Length: #{body.bytesize}\r\n\r\n" << body
    STDOUT.flush
  end
end
