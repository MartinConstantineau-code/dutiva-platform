// Photos in the community: the member picks one; the core re-encodes it
// (no location or other metadata leaves the device) and uploads it to the
// private bucket; a person reviews it before anyone else sees it. Showing
// one takes a signed link from the core, good for an hour.

import 'package:dutiva_bridge/wellness.dart';
import 'package:dutiva_design/wellness.dart';
import 'package:dutiva_l10n/dutiva_l10n.dart';
import 'package:dutiva_l10n/wellness.dart';
import 'package:material_ui/material_ui.dart';
import 'package:image_picker/image_picker.dart';

import 'core_port.dart';

/// Picks a photo and uploads it; its path, or the reason it did not go.
Future<(String?, Msg?)> pickPhoto(CorePort core, {ImagePicker? picker}) async {
  final file = await (picker ?? ImagePicker()).pickImage(source: ImageSource.gallery);
  if (file == null) return (null, null);
  try {
    return (await core.uploadPhoto(await file.readAsBytes()), null);
  } on Failure catch (f) {
    return (
      null,
      switch ((f.kind, f.code)) {
        (FailureKind.invalidPhoto, 'size') => WellnessCommunity.photoErrSize,
        (FailureKind.invalidPhoto, _) => WellnessCommunity.photoErrType,
        _ => WellnessCommunity.photoErrUpload,
      },
    );
  }
}

/// A community photo, through a signed link.
class CommunityPhoto extends StatefulWidget {
  const CommunityPhoto({super.key, required this.core, required this.path});
  final CorePort core;
  final String path;

  @override
  State<CommunityPhoto> createState() => _CommunityPhotoState();
}

class _CommunityPhotoState extends State<CommunityPhoto> {
  late Future<String> _url = widget.core.photoUrl(widget.path);

  @override
  void didUpdateWidget(CommunityPhoto old) {
    super.didUpdateWidget(old);
    if (old.path != widget.path) _url = widget.core.photoUrl(widget.path);
  }

  @override
  Widget build(BuildContext context) => FutureBuilder<String>(
    future: _url,
    builder: (context, snap) {
      final url = snap.data;
      if (url == null) return const SizedBox(height: WellnessSpace.sm);
      return Padding(
        padding: const EdgeInsets.only(top: WellnessSpace.sm),
        child: ClipRRect(
          borderRadius: BorderRadius.circular(WellnessRadii.control),
          child: Image.network(
            url,
            semanticLabel: context.t(WellnessCommunity.photoAlt),
            fit: BoxFit.cover,
            errorBuilder: (_, _, _) => const SizedBox.shrink(),
          ),
        ),
      );
    },
  );
}
