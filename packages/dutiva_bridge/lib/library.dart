/// Library's product binding over `dutiva-core` (ADR-0031).
///
/// Call [RustLibLibrary.init] once at startup, then open a [LibraryCore].
library;

export 'src/rust_library/api/core.dart'
    show
        AgentProposal,
        AgentRun,
        AgentSettings,
        AgentStep,
        Failure,
        FailureKind,
        OwnSite,
        OwnSync,
        ShelfBox,
        ShelfChapter,
        ShelfCollection,
        ShelfEdit,
        ShelfFile,
        ShelfFilter,
        ShelfFragment,
        ShelfHit,
        ShelfImport,
        ShelfItem,
        ShelfPiece,
        ShelfPosition,
        ShelfSettings,
        ShelfSpan,
        ShelfStream,
        ShelfUsage;
export 'src/rust_library/api/library.dart';
export 'src/rust_library/frb_generated.dart' show RustLibLibrary;

// A 64-bit integer is an `int` on a device and a `BigInt` in the browser;
// this makes one from an `int` on either (Library's file sizes).
export 'package:flutter_rust_bridge/flutter_rust_bridge_for_generated.dart'
    show PlatformInt64, PlatformInt64Util;
