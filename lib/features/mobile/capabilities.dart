import 'dart:typed_data';

/// Ports reserved for phone-only features. Nothing here is implemented in
/// version 1; the interfaces exist so later work plugs in without reshaping
/// the app. Photo input today goes through the system picker (FileIo).

/// Take a food photo with the camera, then feed it to AiProvider.analyzeFood.
abstract interface class CameraCapture {
  Future<Uint8List?> takePhoto();
}

/// Scan a package barcode and look the product up as a FoodPreset candidate.
abstract interface class BarcodeScanner {
  Future<String?> scan();
}

/// Local notifications: weigh-in and water reminders.
abstract interface class ReminderScheduler {
  Future<void> scheduleDaily(String id, int hour, int minute, String text);
  Future<void> cancel(String id);
}

/// Google Health Connect (Android) / HealthKit (iOS): steps, sleep, exercise.
abstract interface class HealthDataSource {
  Future<int?> stepsOn(DateTime dayStart, DateTime dayEnd);
  Future<Duration?> sleepOn(DateTime dayStart, DateTime dayEnd);
}

/// Home-screen widget showing today's totals.
abstract interface class HomeWidgetBridge {
  Future<void> publishToday({
    required double calories,
    required double calorieGoal,
    double? weightKg,
  });
}
