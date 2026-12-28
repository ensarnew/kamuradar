import 'dart:convert';
import 'package:flutter/foundation.dart';
import 'package:firebase_core/firebase_core.dart';
import 'package:firebase_messaging/firebase_messaging.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'cache_service.dart';
import 'firebase_sync_service.dart';

// Arka planda gelen bildirimleri yakalayan üst düzey fonksiyon
@pragma('vm:entry-point')
Future<void> _firebaseMessagingBackgroundHandler(RemoteMessage message) async {
  await Firebase.initializeApp();
  if (kDebugMode) {
    print("🔔 [Arka Plan Bildirimi]: ${message.notification?.title} - ${message.notification?.body}");
  }
}

class NotificationService {
  static final FirebaseMessaging _messaging = FirebaseMessaging.instance;
  static final FlutterLocalNotificationsPlugin _localNotifications = FlutterLocalNotificationsPlugin();

  static const String channelId = "kamuradar_alerts_channel";
  static const String channelName = "KamuRadar İlan & Sınav Bildirimleri";
  static const String channelDescription = "Kamu personeli alımı, KPSS ve sınav alarmları bildirimleri";

  // Kullanıcı tercih anahtarları
  static const String _prefGeneralEnabled = "notif_general_enabled";
  static const String _prefUrgentLastDay = "notif_urgent_last_day";
  static const String _prefSoundEnabled = "notif_sound_enabled";
  static const String _prefVibrateEnabled = "notif_vibrate_enabled";
  static const String _prefRecentDedupMap = "notif_recent_dedup_v1";
  static const String _prefDailyShownDate = "notif_daily_shown_date";
  static const String _prefDailyShownCount = "notif_daily_shown_count";

  // İstemci tarafı anti-spam kuralları
  static const Duration _dedupWindow = Duration(hours: 12);
  static const int _maxDailyAutoNotifications = 3;
  static const int _quietHourStart = 22; // 22:00
  static const int _quietHourEnd = 9;    // 09:00

  static Future<void> initialize({
    Function(RemoteMessage)? onForegroundMessage,
  }) async {
    try {
      // 1. Android & iOS Local Notifications Başlatma
      const AndroidInitializationSettings androidSettings = AndroidInitializationSettings('@mipmap/ic_launcher');
      const DarwinInitializationSettings iosSettings = DarwinInitializationSettings(
        requestAlertPermission: true,
        requestBadgePermission: true,
        requestSoundPermission: true,
      );

      const InitializationSettings initSettings = InitializationSettings(
        android: androidSettings,
        iOS: iosSettings,
      );

      await _localNotifications.initialize(initSettings);

      // 2. Android 8.0+ için Bildirim Kanalı Oluştur
      const AndroidNotificationChannel androidChannel = AndroidNotificationChannel(
        channelId,
        channelName,
        description: channelDescription,
        importance: Importance.high,
        playSound: true,
        enableVibration: true,
        showBadge: true,
      );

      final androidPlugin = _localNotifications.resolvePlatformSpecificImplementation<
          AndroidFlutterLocalNotificationsPlugin>();
      if (androidPlugin != null) {
        await androidPlugin.createNotificationChannel(androidChannel);
        await androidPlugin.requestNotificationsPermission();
      }

      // 3. Firebase Messaging İzni İste
      NotificationSettings settings = await _messaging.requestPermission(
        alert: true,
        badge: true,
        sound: true,
        provisional: false,
      );

      if (settings.authorizationStatus == AuthorizationStatus.authorized && kDebugMode) {
        print("✅ Firebase Bildirim izni verildi.");
      }

      // 4. Arka plan dinleyicisini bağla
      FirebaseMessaging.onBackgroundMessage(_firebaseMessagingBackgroundHandler);

      // 5. Ön plandayken gelen bildirimleri dinle (dedup korumalı)
      FirebaseMessaging.onMessage.listen((RemoteMessage message) {
        final notification = message.notification;
        if (notification != null) {
          final dedupKey = message.data['dedup_key']?.toString();
          final type = message.data['type']?.toString() ?? 'announcement';
          final isUrgent = type == 'admin_broadcast' || type == 'promo_ad';
          showLocalNotification(
            title: notification.title ?? "Yeni Kamu İlanı",
            body: notification.body ?? "Yeni bir resmî duyuru yayımlandı.",
            dedupKey: dedupKey,
            bypassRateLimit: isUrgent,
            consumeQuota: type == 'announcement_opened' || type == 'custom_watcher',
          );
        }

        if (onForegroundMessage != null) {
          onForegroundMessage(message);
        }
      });

      // 6. Tek kanal aboneliği (çift bildirim sebebi 'announcements' topic'inden çık!)
      try {
        await _messaging.unsubscribeFromTopic('announcements');
        final generalEnabled = await getGeneralNotificationsEnabled();
        if (generalEnabled) {
          await _messaging.subscribeToTopic('kamuradar_all');
        } else {
          await _messaging.unsubscribeFromTopic('kamuradar_all');
        }
      } catch (_) {}

      final token = await _messaging.getToken();
      if (kDebugMode) {
        print("📱 Cihaz FCM Token: $token");
      }

      // 7. Firestore Canlı Bildirim Dinleyicisini Başlat (dedup korumalı yedek kanal)
      listenToFirestoreNotifications();
    } catch (e) {
      if (kDebugMode) {
        print("⚠️ Firebase Messaging başlatılamadı: $e");
      }
    }
  }

  static final DateTime _serviceStartTime = DateTime.now().subtract(const Duration(seconds: 5));
  static VoidCallback? onLowQuotaWarning;

  // --- Tercih Yönetimi ---
  static Future<bool> getGeneralNotificationsEnabled() async {
    final prefs = await SharedPreferences.getInstance();
    return prefs.getBool(_prefGeneralEnabled) ?? true;
  }

  static Future<void> setGeneralNotificationsEnabled(bool enabled) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setBool(_prefGeneralEnabled, enabled);
    try {
      if (enabled) {
        await _messaging.subscribeToTopic('kamuradar_all');
      } else {
        await _messaging.unsubscribeFromTopic('kamuradar_all');
      }
      await _messaging.unsubscribeFromTopic('announcements');
    } catch (_) {}
  }

  static Future<Map<String, bool>> getNotificationPreferences() async {
    final prefs = await SharedPreferences.getInstance();
    return {
      'general': prefs.getBool(_prefGeneralEnabled) ?? true,
      'urgentLastDay': prefs.getBool(_prefUrgentLastDay) ?? true,
      'sound': prefs.getBool(_prefSoundEnabled) ?? true,
      'vibrate': prefs.getBool(_prefVibrateEnabled) ?? true,
    };
  }

  static Future<void> setUrgentLastDayEnabled(bool enabled) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setBool(_prefUrgentLastDay, enabled);
  }

  static Future<void> setSoundEnabled(bool enabled) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setBool(_prefSoundEnabled, enabled);
  }

  static Future<void> setVibrateEnabled(bool enabled) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setBool(_prefVibrateEnabled, enabled);
  }

  static bool _isQuietHoursNow() {
    final hour = DateTime.now().hour;
    return hour >= _quietHourStart || hour < _quietHourEnd;
  }

  static String _buildFingerprint(String title, String body, String? dedupKey) {
    if (dedupKey != null && dedupKey.trim().isNotEmpty) {
      return "k:${dedupKey.trim()}";
    }
    return "t:${title.trim().toLowerCase()}|${body.trim().toLowerCase()}";
  }

  static Future<bool> _shouldAllowLocalNotification({
    required String fingerprint,
    required bool bypassRateLimit,
  }) async {
    try {
      final prefs = await SharedPreferences.getInstance();

      if (!bypassRateLimit) {
        final generalEnabled = prefs.getBool(_prefGeneralEnabled) ?? true;
        if (!generalEnabled) return false;
        if (_isQuietHoursNow()) return false;
      }

      // 1. Tekrarlı bildirim kontrolü (12 saat)
      final nowMs = DateTime.now().millisecondsSinceEpoch;
      final windowMs = bypassRateLimit
          ? const Duration(minutes: 2).inMilliseconds
          : _dedupWindow.inMilliseconds;

      Map<String, dynamic> seenMap = {};
      final rawMap = prefs.getString(_prefRecentDedupMap);
      if (rawMap != null && rawMap.isNotEmpty) {
        try {
          seenMap = Map<String, dynamic>.from(json.decode(rawMap) as Map);
        } catch (_) {
          seenMap = {};
        }
      }

      // Eski kayıtları temizle
      seenMap.removeWhere((_, value) {
        final ts = (value is int) ? value : 0;
        return (nowMs - ts) > _dedupWindow.inMilliseconds;
      });

      final prevTs = seenMap[fingerprint];
      if (prevTs is int && (nowMs - prevTs) < windowMs) {
        if (kDebugMode) print("🛡️ Tekrarlı bildirim istemcide engellendi: $fingerprint");
        return false;
      }

      // 2. Günlük maksimum otomatik bildirim sınırı
      if (!bypassRateLimit) {
        final todayStr = DateTime.now().toIso8601String().split('T')[0];
        final savedDate = prefs.getString(_prefDailyShownDate);
        int shownCount = prefs.getInt(_prefDailyShownCount) ?? 0;
        if (savedDate != todayStr) {
          shownCount = 0;
          await prefs.setString(_prefDailyShownDate, todayStr);
        }
        if (shownCount >= _maxDailyAutoNotifications) {
          if (kDebugMode) print("🛡️ Günlük bildirim limiti doldu ($shownCount/$_maxDailyAutoNotifications).");
          return false;
        }
        await prefs.setInt(_prefDailyShownCount, shownCount + 1);
      }

      seenMap[fingerprint] = nowMs;
      await prefs.setString(_prefRecentDedupMap, json.encode(seenMap));
      return true;
    } catch (_) {
      return true;
    }
  }

  // Firestore üzerinden anlık yayınlanan bildirimleri dinle (dedup korumalı yedek kanal)
  static void listenToFirestoreNotifications() {
    try {
      FirebaseFirestore.instance
          .collection('notifications')
          .orderBy('created_at', descending: true)
          .limit(1)
          .snapshots()
          .listen((snapshot) {
        if (snapshot.docs.isNotEmpty) {
          final doc = snapshot.docs.first;
          final data = doc.data();
          final Timestamp? ts = data['created_at'] as Timestamp?;
          if (ts != null) {
            final docTime = ts.toDate();
            if (docTime.isAfter(_serviceStartTime)) {
              final title = data['title'] as String? ?? "Yeni Kamu İlanı";
              final body = data['body'] as String? ?? "Radara yeni bir duyuru eklendi.";
              final dedupKey = (data['dedup_key'] as String?) ?? doc.id;
              final type = (data['type'] as String?) ?? 'announcement';
              final isAdminBroadcast = type == 'admin_broadcast' || type == 'promo_ad';
              showLocalNotification(
                title: title,
                body: body,
                dedupKey: dedupKey,
                bypassRateLimit: isAdminBroadcast,
                consumeQuota: type == 'announcement_opened' || type == 'custom_watcher',
              );
            }
          }
        }
      }, onError: (err) {
        if (kDebugMode) print("Firestore bildirim dinleme hatası: $err");
      });
    } catch (e) {
      if (kDebugMode) print("Firestore listener başlatılamadı: $e");
    }
  }

  // Telefonda bildirim gösterme (Tekrar engelli, sessiz saat ve kullanıcı tercihi uyumlu)
  static Future<void> showLocalNotification({
    required String title,
    required String body,
    int? id,
    String? dedupKey,
    bool bypassRateLimit = false,
    bool consumeQuota = false,
    bool isTest = false,
  }) async {
    try {
      final fingerprint = _buildFingerprint(title, body, dedupKey);
      if (!isTest) {
        final allowed = await _shouldAllowLocalNotification(
          fingerprint: fingerprint,
          bypassRateLimit: bypassRateLimit,
        );
        if (!allowed) return;
      }

      final prefs = await SharedPreferences.getInstance();
      final playSound = prefs.getBool(_prefSoundEnabled) ?? true;
      final vibrate = prefs.getBool(_prefVibrateEnabled) ?? true;

      final AndroidNotificationDetails androidDetails = AndroidNotificationDetails(
        channelId,
        channelName,
        channelDescription: channelDescription,
        importance: Importance.high,
        priority: Priority.high,
        playSound: playSound,
        enableVibration: vibrate,
        icon: '@mipmap/ic_launcher',
      );

      final DarwinNotificationDetails iosDetails = DarwinNotificationDetails(
        presentAlert: true,
        presentBadge: true,
        presentSound: playSound,
      );

      final NotificationDetails platformDetails = NotificationDetails(
        android: androidDetails,
        iOS: iosDetails,
      );

      final notifId = id ?? (fingerprint.hashCode & 0x7fffffff);
      await _localNotifications.show(
        notifId,
        title,
        body,
        platformDetails,
      );

      // Sadece gerçek ilan/alarm bildirimleri ücretsiz kullanıcının kotasını düşürür.
      // Test, sistem ve tekrarlı bildirimler kotadan düşmez.
      if (consumeQuota && !isTest) {
        final isVip = await FirebaseSyncService.isVip();
        if (!isVip) {
          final used = await CacheService.incrementUsedNotifications();
          final bonus = await CacheService.getBonusNotifications();
          final totalAllowed = 10 + bonus;
          final remaining = (totalAllowed - used).clamp(0, 9999);

          if (remaining == 1) {
            onLowQuotaWarning?.call();
          }
        }
      }

      if (kDebugMode) {
        print("📣 Yerel bildirim gösterildi: $title - $body");
      }
    } catch (e) {
      if (kDebugMode) {
        print("Yerel bildirim gösterme hatası: $e");
      }
    }
  }

  // Kullanıcı bir alımın zilini açtığında o konuya (Topic) abone olur
  static Future<void> subscribeToChannel(String channelTopic) async {
    try {
      final cleanTopic = channelTopic.toLowerCase().replaceAll(" ", "_");
      await _messaging.subscribeToTopic(cleanTopic);
      if (kDebugMode) {
        print("🔔 Abone olundu: $cleanTopic");
      }
    } catch (e) {
      if (kDebugMode) print("Abone olma hatası: $e");
    }
  }

  // Zil kapatıldığında abonelikten çıkar
  static Future<void> unsubscribeFromChannel(String channelTopic) async {
    try {
      final cleanTopic = channelTopic.toLowerCase().replaceAll(" ", "_");
      await _messaging.unsubscribeFromTopic(cleanTopic);
      if (kDebugMode) {
        print("🔕 Abonelikten çıkıldı: $cleanTopic");
      }
    } catch (e) {
      if (kDebugMode) print("Abonelikten çıkma hatası: $e");
    }
  }

  // Cihazın FCM Token'ını döndürür
  static Future<String?> getToken() async {
    try {
      return await _messaging.getToken();
    } catch (e) {
      return null;
    }
  }
}
