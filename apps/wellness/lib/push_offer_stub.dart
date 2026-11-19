// No push on a device yet: reminders aren't offered there.

/// Where reminders arrive: a browser's push subscription.
class PushOffer {
  const PushOffer();

  /// The build carries the product's push key.
  bool get configured => false;

  /// This browser can receive reminders.
  bool get supported => false;

  /// The browser refused notifications for this site.
  bool get denied => false;

  /// Subscribes; the endpoint and its two keys, or null when refused.
  Future<(String, String, String)?> subscribe() async => null;

  /// This browser holds a subscription already.
  Future<bool> subscribed() async => false;

  /// Ends the subscription; its endpoint, or null when there was none.
  Future<String?> unsubscribe() async => null;
}
