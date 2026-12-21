require "./mailbox/base"
require "./mailbox/extension"

box = MailBox.new
message = box.preview
#             ^ definition: preview
#             ^ completion.includes: preview, subject
p message
# ^ hover.type: String
p box.subject
#     ^ label: outside
#     ^ definition: subject
#     ^ references: subject, inside, outside
#     ^ rename: heading -> subject, inside, outside
