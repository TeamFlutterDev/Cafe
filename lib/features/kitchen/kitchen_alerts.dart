/// Pure rules for the kitchen screen's sounds and alerts, kept apart from the
/// widget so they can be tested.
library;

import '../../core/services/device_settings_service.dart';
import '../../models/models.dart';

/// Bundled sound file for a choice shown in Settings → Kitchen.
/// An unknown name falls back to the bell.
String kitchenSoundAsset(String name) => switch (name) {
  'Ding-dong' => 'sounds/ding_dong.wav',
  'Soft chime' => 'sounds/soft_chime.wav',
  'Alarm' => 'sounds/alarm.wav',
  'Buzzer' => 'sounds/buzzer.wav',
  _ => 'sounds/bell.wav',
};

/// The sound to play for a new ticket: the chime for orders, the cancel
/// alert for CANCEL slips ("Same as chime" reuses the chime).
String alertSoundAsset(DeviceSettings settings, {required bool isCancel}) {
  if (isCancel && settings.kitchenCancelSound != 'Same as chime') {
    return kitchenSoundAsset(settings.kitchenCancelSound);
  }
  return kitchenSoundAsset(settings.kitchenChimeSound);
}

/// New tickets split into normal orders and CANCEL slips.
({List<KotMaster> orders, List<KotMaster> cancels}) classifyArrivals(
  List<KotMaster> added,
) => (
  orders: [
    for (final k in added)
      if (!k.isCancel) k,
  ],
  cancels: [
    for (final k in added)
      if (k.isCancel) k,
  ],
);

extension ArrivalsEmpty on ({List<KotMaster> orders, List<KotMaster> cancels}) {
  bool get isEmpty => orders.isEmpty && cancels.isEmpty;
}

/// How often the chime repeats while a ticket is still unseen.
const Duration kRepeatChimeEvery = Duration(seconds: 20);

bool repeatChimeDue(
  DateTime? lastPlayed,
  DateTime now, {
  Duration every = kRepeatChimeEvery,
}) => lastPlayed == null || now.difference(lastPlayed) >= every;

/// Of the tickets that were ringing, those that are still on the board,
/// not finished, and not yet acknowledged (here or on another screen).
Set<String> stillRinging(
  Set<String> ringing,
  List<KotMaster> active, {
  required Set<String> seenLocally,
}) => {
  for (final k in active)
    if (ringing.contains(k.id) &&
        k.status != KotStatus.done &&
        k.status != KotStatus.cancelled &&
        k.seenAt == null &&
        !seenLocally.contains(k.id))
      k.id,
};
