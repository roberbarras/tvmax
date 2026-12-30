import 'package:equatable/equatable.dart';
import '../../../../core/entities/content_source.dart';

class Episode extends Equatable {
  final String id; // contentId
  final String title;
  final String description;
  final String? imageUrl;
  final String? duration;
  final int? publishDate;
  final ContentSource source;
  /// The provider marks this episode as DRM-protected: it is listed but never played.
  final bool drmProtected;

  /// The provider only offers it to its subscribers.
  final bool needsSubscription;

  /// Where the provider offers this episode to anyone, to open it there when
  /// TVMax can't play it. Null when there is no such place.
  final String? webUrl;

  const Episode({
    required this.id,
    required this.title,
    required this.description,
    this.imageUrl,
    this.duration,
    this.publishDate,
    this.source = ContentSource.atresplayer,
    this.drmProtected = false,
    this.needsSubscription = false,
    this.webUrl,
  });

  /// It can only be watched at the provider's.
  bool get isWatchedOutside => webUrl != null && (drmProtected || needsSubscription);

  Episode withTitle(String title) => Episode(
        id: id,
        title: title,
        description: description,
        imageUrl: imageUrl,
        duration: duration,
        publishDate: publishDate,
        source: source,
        drmProtected: drmProtected,
        needsSubscription: needsSubscription,
        webUrl: webUrl,
      );

  @override
  List<Object?> get props =>
      [id, title, description, imageUrl, duration, publishDate, source, drmProtected, needsSubscription, webUrl];
}
