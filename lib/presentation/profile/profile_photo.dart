import 'dart:convert';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:image_picker/image_picker.dart';
import 'package:material_ui/material_ui.dart';

import '../providers.dart';
import '../widgets/async_view.dart';

/// Largest photo the `users` rule accepts, in base64 characters.
const maxPhotoChars = 60000;

/// Picks, shrinks and saves the user's profile photo, or removes it.
///
/// The photo is a small JPEG kept on the profile document itself, because
/// Firebase Storage needs the paid plan. 144 px is plenty for avatars and
/// keeps the profile around 15 KB.
Future<void> editProfilePhoto(BuildContext context, WidgetRef ref) async {
  final me = ref.read(currentUserProvider).value;
  if (me == null) return;
  final hasPhoto = me.photoData != null;
  final choice = await showModalBottomSheet<String>(
    context: context,
    showDragHandle: true,
    builder: (c) => SafeArea(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Padding(padding: const EdgeInsets.only(bottom: 8), child: Avatar.of(me, radius: 40)),
          const Text('Your partner sees this photo on the map and in check-ins.'),
          const SizedBox(height: 8),
          ListTile(
            leading: const Icon(Icons.photo_library_outlined),
            title: const Text('Choose from gallery'),
            onTap: () => Navigator.pop(c, 'gallery'),
          ),
          ListTile(
            leading: const Icon(Icons.photo_camera_outlined),
            title: const Text('Take a photo'),
            onTap: () => Navigator.pop(c, 'camera'),
          ),
          if (hasPhoto)
            ListTile(
              leading: const Icon(Icons.delete_outline),
              title: const Text('Remove photo'),
              onTap: () => Navigator.pop(c, 'remove'),
            ),
        ],
      ),
    ),
  );
  if (choice == null || !context.mounted) return;

  try {
    String? data;
    if (choice != 'remove') {
      data = await _pick(choice == 'camera' ? ImageSource.camera : ImageSource.gallery);
      if (data == null) return; // Cancelled.
    }
    await ref.read(userRepositoryProvider).setPhoto(me.uid, data);
    if (context.mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(data == null ? 'Photo removed' : 'Profile photo updated')),
      );
    }
  } on Object catch (e) {
    if (context.mounted) showError(context, e);
  }
}

/// Base64 of the picked photo, shrunk by the picker to fit [maxPhotoChars].
Future<String?> _pick(ImageSource source) async {
  final file = await ImagePicker().pickImage(
    source: source,
    maxWidth: 144,
    maxHeight: 144,
    imageQuality: 70,
    preferredCameraDevice: CameraDevice.front,
  );
  if (file == null) return null;
  final encoded = base64Encode(await file.readAsBytes());
  // JPEGs land around 10 KB. Only an odd format the picker can't
  // recompress could be this big.
  if (encoded.length > maxPhotoChars) {
    throw StateError('That photo is too large. Try a different one.');
  }
  return encoded;
}
