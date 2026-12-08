# HR legacy client contract fixtures

These files are the minimal operational client contracts needed by the backend
drift tests. They were extracted from `dutiva-canada/hr` at exactly the pinned
source revision `adfdd4c2638905552928efc61803865b1e7c5ca21b39f4ea33a20b91243235ea`.
They are not a legacy UI import: no screens, routes or components are included.
`legacy-agent-tools.json` is an executable capture of the client tool registry
from that same revision; the registry shim reads it so the backend catalog is
compared with client evidence rather than with a copy of itself.
