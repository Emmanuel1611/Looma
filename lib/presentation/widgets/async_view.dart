import 'dart:convert';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../domain/entities/app_user.dart';

class LoadingScaffold extends StatelessWidget {
  const LoadingScaffold({super.key});

  @override
  Widget build(BuildContext context) =>
      const Scaffold(body: Center(child: CircularProgressIndicator()));
}

/// Renders loading / error / data for an [AsyncValue] with sensible defaults.
class AsyncView<T> extends StatelessWidget {
  const AsyncView({super.key, required this.value, required this.data});

  final AsyncValue<T> value;
  final Widget Function(T data) data;

  @override
  Widget build(BuildContext context) => value.when(
    data: data,
    loading: () => const LoadingScaffold(),
    error: (e, _) => Scaffold(
      body: Center(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Text('Something went wrong:\n$e', textAlign: TextAlign.center),
        ),
      ),
    ),
  );
}

void showError(BuildContext context, Object error) {
  ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(error.toString())));
}

String timeAgo(DateTime? t, {DateTime? now}) {
  if (t == null) return 'never';
  final d = (now ?? DateTime.now()).difference(t);
  if (d.inSeconds < 60) return 'just now';
  if (d.inMinutes < 60) return '${d.inMinutes} min ago';
  if (d.inHours < 24) return '${d.inHours} h ago';
  return '${d.inDays} d ago';
}

/// Round avatar: the person's photo when they have one, otherwise the
/// first letter of their name.
class Avatar extends StatelessWidget {
  const Avatar({
    super.key,
    required this.name,
    this.color,
    this.radius = 18,
    this.photoData,
    this.photoUrl,
  });

  /// Avatar for an [AppUser], or the initial of [fallbackName] while the
  /// profile is still loading.
  Avatar.of(AppUser? user, {Key? key, String fallbackName = '?', Color? color, double radius = 18})
    : this(
        key: key,
        name: user?.displayName ?? fallbackName,
        color: color,
        radius: radius,
        photoData: user?.photoData,
        photoUrl: user?.photoUrl,
      );

  final String name;
  final Color? color;
  final double radius;
  final String? photoData;
  final String? photoUrl;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final initial = name.trim().isEmpty ? '?' : name.trim()[0].toUpperCase();
    final image = profileImage(photoData: photoData, photoUrl: photoUrl);
    final avatar = CircleAvatar(
      radius: radius,
      backgroundColor: color ?? scheme.primary,
      foregroundColor: scheme.onPrimary,
      foregroundImage: image,
      onForegroundImageError: image == null ? null : (_, _) {},
      child: Text(
        initial,
        style: TextStyle(fontSize: radius * 0.9, fontWeight: FontWeight.bold),
      ),
    );
    if (image == null) return avatar;
    // A ring in the person's colour keeps photos telling apart on the map.
    return CircleAvatar(
      radius: radius,
      backgroundColor: color ?? scheme.primary,
      child: Padding(padding: const EdgeInsets.all(2), child: avatar),
    );
  }
}

final _decoded = <String, MemoryImage>{};

/// The image for a profile photo, or null when there is none. Decoded
/// photos are kept, so a rebuild doesn't decode (and flicker) again.
ImageProvider? profileImage({String? photoData, String? photoUrl}) {
  if (photoData != null && photoData.isNotEmpty) {
    final cached = _decoded[photoData];
    if (cached != null) return cached;
    try {
      final image = MemoryImage(base64Decode(photoData));
      if (_decoded.length > 8) _decoded.clear();
      return _decoded[photoData] = image;
    } on FormatException {
      return null;
    }
  }
  if (photoUrl != null && photoUrl.startsWith('https://')) return NetworkImage(photoUrl);
  return null;
}
