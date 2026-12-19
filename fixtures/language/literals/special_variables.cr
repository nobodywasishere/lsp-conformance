if "route/42" =~ /route\/(?<number>\d+)/
  match = $~
  p match
  # ^ hover.type: Regex::MatchData
  digits = match["number"]
  p digits
  # ^ hover.type: String
  capture = $~["number"]?
  p capture
  # ^ hover.type: String?
end

def command_status
  `true`
  $?
end

status_type = typeof(command_status)
p status_type
# ^ hover.type: Process::Status.class
