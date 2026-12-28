import 'dart:convert';
import 'package:flutter/services.dart' show rootBundle;
import 'package:http/http.dart' as http;
import 'package:shared_preferences/shared_preferences.dart';
import '../models/announcement.dart';
import '../models/custom_link.dart';
import '../models/exam_schedule.dart';

class ApiService {
  // Render üzerinde çalışan canlı FastAPI sunucu adresi
  static const String baseUrl = "https://kamuradar.onrender.com";

  // Sunucu tarafı yönetici oturum belirteci (şifre uygulama kodunda tutulmaz!)
  static String? _adminToken;
  static const String _liveCacheKey = "cache_verified_live_announcements_v1";

  static String? get adminToken => _adminToken;
  static bool get hasAdminSession => _adminToken != null && _adminToken!.isNotEmpty;

  static void clearAdminToken() {
    _adminToken = null;
  }

  static Map<String, String> get _headers => {
    "Content-Type": "application/json",
    "Accept": "application/json",
  };

  static Map<String, String> get adminHeaders => {
    ..._headers,
    if (_adminToken != null && _adminToken!.isNotEmpty) "X-Admin-Token": _adminToken!,
  };

  /// Yönetici şifresini sunucuda doğrular ve 24 saatlik imzalı token alır.
  static Future<bool> adminLogin(String password) async {
    try {
      final response = await http.post(
        Uri.parse("$baseUrl/api/admin/login"),
        headers: _headers,
        body: jsonEncode({"password": password.trim()}),
      ).timeout(const Duration(seconds: 12));
      if (response.statusCode == 200) {
        final data = jsonDecode(utf8.decode(response.bodyBytes));
        final token = (data['token'] ?? '').toString();
        if (token.isNotEmpty) {
          _adminToken = token;
          return true;
        }
      }
      return false;
    } catch (_) {
      return false;
    }
  }

  /// %100 gerçek ve resmî kaynaklardan (kamuilan.sbb.gov.tr, ÖSYM, Resmî Gazete)
  /// çekilen doğrulanmış canlı ilanları döndürür. Sunucu geçici olarak eksik/boş dönerse
  /// son iyi önbelleği veya paketlenmiş doğrulanmış snapshot'ı verir.
  static Future<Map<String, dynamic>> getLiveVerifiedAnnouncements({
    bool refresh = false,
    bool includeClosed = false,
  }) async {
    final prefs = await SharedPreferences.getInstance();
    try {
      final uri = Uri.parse(
        "$baseUrl/api/announcements/live?refresh=$refresh&include_closed=$includeClosed",
      );
      final response = await http.get(uri, headers: _headers).timeout(const Duration(seconds: 22));
      if (response.statusCode == 200) {
        final rawBody = utf8.decode(response.bodyBytes);
        final data = jsonDecode(rawBody) as Map<String, dynamic>;
        final list = data['announcements'];
        if (list is List && list.length >= 5) {
          await prefs.setString(_liveCacheKey, rawBody);
          return {
            'from_cache': false,
            'fetched_at': data['fetched_at'] ?? '',
            'sources': data['sources'] ?? {},
            'announcements': List<Map<String, dynamic>>.from(
              list.map((e) => Map<String, dynamic>.from(e as Map)),
            ),
          };
        }
      }
    } catch (_) {}

    // 2. Son başarılı tam önbelleği kullan
    final cached = prefs.getString(_liveCacheKey);
    if (cached != null && cached.isNotEmpty) {
      try {
        final data = jsonDecode(cached) as Map<String, dynamic>;
        final list = data['announcements'];
        if (list is List && list.length >= 5) {
          return {
            'from_cache': true,
            'fetched_at': data['fetched_at'] ?? '',
            'sources': data['sources'] ?? {},
            'announcements': List<Map<String, dynamic>>.from(
              list.map((e) => Map<String, dynamic>.from(e as Map)),
            ),
          };
        }
      } catch (_) {}
    }

    // 3. Paketlenmiş gerçek tarihli doğrulanmış snapshot (kamuilan.sbb.gov.tr + ÖSYM)
    try {
      final snapRaw = await rootBundle.loadString('assets/data/verified_sbb_snapshot.json');
      final data = jsonDecode(snapRaw) as Map<String, dynamic>;
      final list = data['announcements'];
      if (list is List && list.isNotEmpty) {
        return {
          'from_cache': true,
          'fetched_at': data['fetched_at'] ?? '',
          'sources': data['sources'] ?? {},
          'announcements': List<Map<String, dynamic>>.from(
            list.map((e) => Map<String, dynamic>.from(e as Map)),
          ),
        };
      }
    } catch (_) {}

    return {'from_cache': true, 'fetched_at': '', 'sources': {}, 'announcements': <Map<String, dynamic>>[]};
  }

  // 1. Sınav & Başvuru/Sonuç Takvimleri (20 Adet)
  static Future<List<ExamSchedule>> getExamSchedules() async {
    try {
      final response = await http.get(
        Uri.parse("$baseUrl/api/exam-schedules"),
        headers: _headers,
      );

      if (response.statusCode == 200) {
        final List<dynamic> data = json.decode(utf8.decode(response.bodyBytes));
        return data.map((jsonItem) => ExamSchedule.fromJson(jsonItem)).toList();
      } else {
        throw Exception("Sınav takvimleri alınamadı: ${response.statusCode}");
      }
    } catch (e) {
      print("API Hatası (getExamSchedules): $e");
      rethrow;
    }
  }

  // 2. Açık İlanlar (İlk 4 Ücretsiz, Kalanlar VIP Kilitli)
  static Future<Map<String, dynamic>> getOpenAnnouncements({
    String userId = "user-guest",
    String? category,
  }) async {
    try {
      String url = "$baseUrl/api/announcements/open?user_id=$userId";
      if (category != null) {
        url += "&category=$category";
      }

      final response = await http.get(Uri.parse(url), headers: _headers);

      if (response.statusCode == 200) {
        final data = json.decode(utf8.decode(response.bodyBytes));
        final List<dynamic> items = data["announcements"] ?? [];
        return {
          "user_is_premium": data["user_is_premium"] ?? false,
          "total_count": data["total_count"] ?? 0,
          "unlocked_count": data["unlocked_count"] ?? 4,
          "announcements": items.map((a) => Announcement.fromJson(a)).toList(),
        };
      } else {
        throw Exception("Açık ilanlar alınamadı: ${response.statusCode}");
      }
    } catch (e) {
      print("API Hatası (getOpenAnnouncements): $e");
      rethrow;
    }
  }

  // 3. Özel Link İzleme (URL Watcher - VIP)
  static Future<List<CustomLinkWatcher>> getCustomWatchers(String userId) async {
    try {
      final response = await http.get(
        Uri.parse("$baseUrl/api/custom-watchers?user_id=$userId"),
        headers: _headers,
      );

      if (response.statusCode == 200) {
        final List<dynamic> data = json.decode(utf8.decode(response.bodyBytes));
        return data.map((item) => CustomLinkWatcher.fromJson(item)).toList();
      } else if (response.statusCode == 403) {
        throw Exception("VIP_REQUIRED");
      } else {
        throw Exception("Özel linkler alınamadı: ${response.statusCode}");
      }
    } catch (e) {
      print("API Hatası (getCustomWatchers): $e");
      rethrow;
    }
  }

  static Future<CustomLinkWatcher> addCustomWatcher({
    required String userId,
    required String url,
    required String label,
    String notes = "",
  }) async {
    try {
      final response = await http.post(
        Uri.parse("$baseUrl/api/custom-watchers"),
        headers: _headers,
        body: json.encode({
          "user_id": userId,
          "url": url,
          "label": label,
          "notes": notes,
        }),
      );

      if (response.statusCode == 200) {
        return CustomLinkWatcher.fromJson(json.decode(utf8.decode(response.bodyBytes)));
      } else if (response.statusCode == 403) {
        throw Exception("VIP_REQUIRED");
      } else {
        throw Exception("Özel link eklenemedi: ${response.statusCode}");
      }
    } catch (e) {
      print("API Hatası (addCustomWatcher): $e");
      rethrow;
    }
  }

  // 4. Aile Planı & Abonelik Servisleri
  static Future<Map<String, dynamic>> purchasePremium({
    required String ownerId,
    required String ownerName,
  }) async {
    try {
      final response = await http.post(
        Uri.parse("$baseUrl/api/subscription/purchase"),
        headers: _headers,
        body: json.encode({
          "owner_id": ownerId,
          "owner_name": ownerName,
        }),
      );

      if (response.statusCode == 200) {
        return json.decode(utf8.decode(response.bodyBytes));
      } else {
        throw Exception("Ödeme işlemi başarısız: ${response.statusCode}");
      }
    } catch (e) {
      print("API Hatası (purchasePremium): $e");
      rethrow;
    }
  }

  static Future<Map<String, dynamic>> joinFamilyPlan({
    required String inviteCode,
    required String userId,
    required String userName,
  }) async {
    try {
      final response = await http.post(
        Uri.parse("$baseUrl/api/subscription/join"),
        headers: _headers,
        body: json.encode({
          "invite_code": inviteCode,
          "user_id": userId,
          "user_name": userName,
        }),
      );

      if (response.statusCode == 200) {
        return json.decode(utf8.decode(response.bodyBytes));
      } else {
        final err = json.decode(utf8.decode(response.bodyBytes));
        throw Exception(err["detail"] ?? "Koda katılma başarısız.");
      }
    } catch (e) {
      print("API Hatası (joinFamilyPlan): $e");
      rethrow;
    }
  }

  static Future<Map<String, dynamic>> cancelSubscriptionCascade(String ownerId) async {
    try {
      final response = await http.post(
        Uri.parse("$baseUrl/api/subscription/cancel"),
        headers: _headers,
        body: json.encode({"owner_id": ownerId}),
      );

      if (response.statusCode == 200) {
        return json.decode(utf8.decode(response.bodyBytes));
      } else {
        throw Exception("İptal işlemi başarısız: ${response.statusCode}");
      }
    } catch (e) {
      print("API Hatası (cancelSubscriptionCascade): $e");
      rethrow;
    }
  }

  // 5. RadarAI (Gemini Flash) Soru-Cevap & Kota
  static Future<Map<String, dynamic>> askRadarAI({
    required String userId,
    required String message,
  }) async {
    try {
      final response = await http.post(
        Uri.parse("$baseUrl/api/radar-ai/chat"),
        headers: _headers,
        body: json.encode({
          "user_id": userId,
          "message": message,
        }),
      );

      if (response.statusCode == 200) {
        return json.decode(utf8.decode(response.bodyBytes));
      } else {
        throw Exception("RadarAI yanıt vermedi: ${response.statusCode}");
      }
    } catch (e) {
      print("API Hatası (askRadarAI): $e");
      rethrow;
    }
  }

  static Future<Map<String, dynamic>> getRadarAIQuota(String userId) async {
    try {
      final response = await http.get(
        Uri.parse("$baseUrl/api/radar-ai/quota/$userId"),
        headers: _headers,
      );

      if (response.statusCode == 200) {
        return json.decode(utf8.decode(response.bodyBytes));
      } else {
        throw Exception("Kota bilgisi alınamadı: ${response.statusCode}");
      }
    } catch (e) {
      print("API Hatası (getRadarAIQuota): $e");
      rethrow;
    }
  }
  // 6. Otomatik Sunucu Taraması (Güvenlik & Anti-Spam)
  // NOT: Kullanıcı cihazlarının toplu tarama/bildirim tetiklemesi spam'e yol açtığı için
  // devre dışı bırakıldı. Taramalar yalnızca sunucu zamanlayıcısı veya admin paneli
  // üzerinden cooldown korumalı olarak çalıştırılır.
  static Future<void> triggerAutoScanSlot() async {
    return;
  }

  // 7. Özel Linkleri Canlı Olarak Tara ve Takip Eden Kullanıcılara Push Bildirim Gönder
  static Future<Map<String, dynamic>> scanCustomWatchersAndNotify() async {
    final response = await http.post(
      Uri.parse("$baseUrl/api/admin/scan-custom-watchers"),
      headers: adminHeaders,
    ).timeout(const Duration(seconds: 35));
    if (response.statusCode == 200) {
      return jsonDecode(utf8.decode(response.bodyBytes));
    }
    throw Exception("Sunucu yanıt vermedi: ${response.statusCode}");
  }
}
