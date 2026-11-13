# Rig goldens

Path strings, transforms and opacities written by the prototype's own rig
(`avatar/rig.js` in the Mira handoff bundle), recorded by running a copy of it
under Node with a stubbed DOM. `test/rig_golden_test.dart` compares the Dart
port's output with them exactly: the same characters, in JS `toFixed`
formatting.

- `rig_parts.json`: 111 calls of the part functions (`eye`, `mouth`, `jaw`,
  `drawArm` with its hand, `drawLeg`), in order on one rig, so the jaw and
  hand caches carry from call to call as they did in the recording. Each case
  holds the attributes the call wrote.
- `rig_frames.json`: a scripted run of the frame loop from load: 749 frames
  (16 ms apart, with one 200 ms gap and runs at 33 and 8 ms), the random
  sequence the blinks and glances draw from, two spoken lines (an exact one
  with accents and a sentence end, a device one), every view, both poses, a
  panel growing, a keyboard-sized free height and a resize. 24 frames are
  checked, each as the attributes that changed since the previous check.
- `aliases`: attributes the prototype always writes from another one (an eye
  white and its clip, a finger's outline and its line plus `' Z'`, a thigh and
  the lap clip). They are left out of the files and put back by the test; the
  recorder checks they match before leaving them out.

Rendering uses the same numbers rounded as printed. Where the last bit of a
number shows (the thigh's arc radius is printed in full), the port uses V8's
`Math.exp` (fdlibm) and `Math.hypot`; the platform's `sin` and `cos` differ
from V8's only below the printed precision.

## Recording them again

The bundle is untrusted, and the script runs its `rig.js`. `node:vm` is
not a security boundary: the script's stubs are host functions, and through
any of them (`.constructor`) the copy can reach `process`, the file system
and the network. So:

1. Copy only `avatar/rig.js`, never anything else from the bundle, and read
   the copy in full first; search it for `constructor`, `process`,
   `require`, `import`, `eval`, `Function`, `fetch` and `globalThis`.
2. Run the recorder only in a throwaway sandbox with no network and no
   repository or home folder mounted, writing to a scratch folder:

   ```bash
   mkdir -p /tmp/rig /tmp/out && cp <bundle>/avatar/rig.js /tmp/rig/rig.js
   docker run --rm --network none -v /tmp/rig:/rig:ro -v /tmp/out:/out      -v "$PWD/tool/mira/rig_goldens.cjs:/rec.cjs:ro" node:<pinned version>      node /rec.cjs /rig/rig.js /out
   ```

3. Review `/tmp/out` before copying it into this folder.

A changed golden means the prototype changed: re-read the JS before
changing the port.
