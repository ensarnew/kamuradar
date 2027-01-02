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
  /// çekilen doğrulanmış canlı ilanları döndürür. Render 429/timeout verirse cihazdan
  /// doğrudan kamuilan.sbb.gov.tr üzerinden canlı çeker; o da olmazsa önbellek/snapshot kullanır.
  static Future<Map<String, dynamic>> getLiveVerifiedAnnouncements({
    bool refresh = false,
    bool includeClosed = false,
  }) async {
    final prefs = await SharedPreferences.getInstance();

    // 1. Render backend API'sini dene
    try {
      final uri = Uri.parse(
        "$baseUrl/api/announcements/live?refresh=$refresh&include_closed=$includeClosed",
      );
      final response = await http.get(uri, headers: _headers).timeout(const Duration(seconds: 10));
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

    // 2. Render kapalı / 429 ise doğrudan kamuilan.sbb.gov.tr üzerinden canlı çek
    try {
      final directList = await _fetchLiveFromSbbDirect(includeClosed: includeClosed);
      if (directList.length >= 5) {
        final now = DateTime.now();
        final fetchedAt = "${now.day.toString().padLeft(2, '0')}.${now.month.toString().padLeft(2, '0')}.${now.year} ${now.hour.toString().padLeft(2, '0')}:${now.minute.toString().padLeft(2, '0')}";
        final payload = {
          'fetched_at': fetchedAt,
          'sources': {'kamuilan_sbb_direct': directList.length},
          'announcements': directList,
        };
        await prefs.setString(_liveCacheKey, jsonEncode(payload));
        return {
          'from_cache': false,
          'fetched_at': fetchedAt,
          'sources': payload['sources'],
          'announcements': directList,
        };
      }
    } catch (_) {}

    // 3. Son başarılı tam önbelleği kullan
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

    // 4. Paketlenmiş gerçek tarihli doğrulanmış snapshot (kamuilan.sbb.gov.tr + ÖSYM)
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

  static Future<List<Map<String, dynamic>>> _fetchLiveFromSbbDirect({bool includeClosed = false}) async {
    final resp = await http.get(
      Uri.parse("https://kamuilan.sbb.gov.tr/"),
      headers: {
        "User-Agent": "Mozilla/5.0 (Linux; Android 14) AppleWebKit/537.36 Chrome/126.0.0.0 Mobile Safari/537.36",
        "Accept-Language": "tr-TR,tr;q=0.9",
      },
    ).timeout(const Duration(seconds: 15));
    if (resp.statusCode != 200) return [];

    final html = utf8.decode(resp.bodyBytes, allowMalformed: true);
    final cardRegex = RegExp(
      r"<a\s+href=['" + '"' + r"]ilanDetay\.aspx\?kod=[^'" + '"' + r"]+['" + '"' + r"][^>]*>(.*?)</a>",
      caseSensitive: false,
      dotAll: true,
    );
    final orgRegex = RegExp(r"class\s*=\s*['" + '"' + r"]black['" + '"' + r"]\s*>(.*?)</span>", caseSensitive: false, dotAll: true);
    final titleRegex = RegExp(r"class\s*=\s*['" + '"' + r"]patrol['" + '"' + r"]\s*>(.*?)</span>", caseSensitive: false, dotAll: true);
    final dateRegex = RegExp(r"class\s*=\s*['" + '"' + r"]h5date['" + '"' + r"]\s*>(.*?)</span>", caseSensitive: false, dotAll: true);
    final pubRegex = RegExp(r"#(\d{2}\.\d{2}\.\d{4})");
    final tagRegex = RegExp(r"<[^>]+>");
    final spaceRegex = RegExp(r"\s+");

    const months = {
      'ocak': 1, 'şubat': 2, 'subat': 2, 'mart': 3, 'nisan': 4, 'mayıs': 5, 'mayis': 5,
      'haziran': 6, 'temmuz': 7, 'ağustos': 8, 'agustos': 8, 'eylül': 9, 'eylul': 9,
      'ekim': 10, 'kasım': 11, 'kasim': 11, 'aralık': 12, 'aralik': 12,
    };

    String clean(String s) => s.replaceAll(tagRegex, ' ').replaceAll('&amp;', '&').replaceAll('&nbsp;', ' ').replaceAll(spaceRegex, ' ').trim();
    String trLower(String s) => s.replaceAll('I', 'ı').replaceAll('İ', 'i').toLowerCase();
    String fmtDate(DateTime d) => "${d.day.toString().padLeft(2, '0')}.${d.month.toString().padLeft(2, '0')}.${d.year}";

    final now = DateTime.now();
    final today = DateTime(now.year, now.month, now.day);
    final seen = <String>{};
    final out = <Map<String, dynamic>>[];

    for (final m in cardRegex.allMatches(html)) {
      final body = m.group(1) ?? '';
      final orgRaw = clean(orgRegex.firstMatch(body)?.group(1) ?? '');
      final titleRaw = clean(titleRegex.firstMatch(body)?.group(1) ?? '');
      final dateRaw = clean(dateRegex.firstMatch(body)?.group(1) ?? '');
      if (orgRaw.isEmpty || titleRaw.isEmpty) continue;

      final pubStr = pubRegex.firstMatch(body)?.group(1) ?? fmtDate(today);
      DateTime ref = today;
      try {
        final p = pubStr.split('.');
        ref = DateTime(int.parse(p[2]), int.parse(p[1]), int.parse(p[0]));
      } catch (_) {}

      final dMatches = RegExp(r"(\d{1,2})\s+([a-zçğıöşü]+)(?:\s+(\d{4}))?", caseSensitive: false)
          .allMatches(trLower(dateRaw))
          .toList();
      DateTime? startDt;
      DateTime? endDt;
      if (dMatches.isNotEmpty) {
        int resolveYr(int mon, String? explicit) {
          if (explicit != null) return int.parse(explicit);
          if (ref.month >= 11 && mon <= 3) return ref.year + 1;
          if (ref.month <= 2 && mon >= 10) return ref.year - 1;
          return ref.year;
        }
        final sm = months[dMatches[0].group(2)];
        final sd = int.tryParse(dMatches[0].group(1) ?? '');
        if (sm != null && sd != null) {
          final sy = resolveYr(sm, dMatches[0].group(3));
          startDt = DateTime(sy, sm, sd);
          if (dMatches.length >= 2) {
            final em = months[dMatches[1].group(2)];
            final ed = int.tryParse(dMatches[1].group(1) ?? '');
            if (em != null && ed != null) {
              final ey = dMatches[1].group(3) != null ? int.parse(dMatches[1].group(3)!) : (em < sm ? sy + 1 : sy);
              endDt = DateTime(ey, em, ed);
            }
          } else {
            endDt = startDt;
          }
        }
      }

      String status = 'Kontrol Et';
      if (endDt != null && today.isAfter(endDt)) {
        status = 'Kapalı';
      } else if (startDt != null && today.isBefore(startDt)) {
        status = 'Yakında';
      } else if (startDt != null || endDt != null) {
        status = 'Açık';
      }
      if (!includeClosed && status == 'Kapalı') continue;

      final startStr = startDt != null ? fmtDate(startDt) : '';
      final endStr = endDt != null ? fmtDate(endDt) : '';
      final dedupKey = "${trLower(orgRaw)}|${trLower(titleRaw)}|$startStr|$endStr";
      if (!seen.add(dedupKey)) continue;

      final id = "sbb-dir-${(dedupKey.hashCode & 0x7fffffff).toRadixString(16)}";
      final orgLow = trLower(orgRaw);
      final combLow = trLower("$orgRaw $titleRaw");
      String category = 'Bakanlıklar';
      if (orgLow.contains('kıyı emniyet')) {
        category = combLow.contains('işçi') ? 'İŞKUR & Kamu İşçi' : 'KİT & Bankalar';
      } else if (combLow.contains('savunma') || combLow.contains('jandarma') || combLow.contains('emniyet genel') || combLow.contains('polis') || combLow.contains('subay') || combLow.contains('astsubay')) {
        category = 'Askeri & Emniyet';
      } else if (combLow.contains('üniversite') || combLow.contains('akademisyen') || combLow.contains('öğretim')) {
        category = 'Üniversiteler & Akademik';
      } else if (combLow.contains('belediye') || combLow.contains('kalkınma ajansı')) {
        category = 'Belediyeler & Mahalli İdareler';
      } else if (combLow.contains('işçi') || combLow.contains('engelli') || combLow.contains('eski hükümlü')) {
        category = 'İŞKUR & Kamu İşçi';
      } else if (combLow.contains('şeker') || combLow.contains('demiryol') || combLow.contains('hava meydan') || combLow.contains('banka') || combLow.contains('kurumu') || combLow.contains('a.ş.')) {
        if (!orgLow.contains('bakanlığı')) category = 'KİT & Bankalar';
      }

      final quotaMatch = RegExp(r"^\s*(\d{1,5})\s+").firstMatch(titleRaw);
      final quota = quotaMatch != null ? "${quotaMatch.group(1)} Kişi" : "İlanda Belirtildi";
      final kpssStatus = (combLow.contains('sürekli işçi') || combLow.contains('işçi') || combLow.contains('kura'))
          ? "KPSS'siz"
          : "İlan Kılavuzunda Belirtilir";
      final fixedTitle = titleRaw.replaceAll(RegExp(r"\s+ALACAK\s*$", caseSensitive: false), " Alımı");

      out.add({
        'id': id,
        'title': "$orgRaw — $fixedTitle",
        'organization': orgRaw,
        'category': category,
        'content_type': 'ILAN',
        'sector_type': 'KAMU',
        'position': fixedTitle,
        'city': 'Tüm Türkiye / İlana Göre',
        'quota': quota,
        'status': status,
        'education_level': 'İlan Kılavuzunda Belirtilir',
        'kpss_status': kpssStatus,
        'application_place': 'T.C. Kamu İlan Portalı (kamuilan.sbb.gov.tr)',
        'employment_type': 'Kamu Personeli',
        'application_type': 'Resmî İlanda Belirtilmiştir',
        'application_start': startStr,
        'application_deadline': endStr,
        'official_url': 'https://kamuilan.sbb.gov.tr/',
        'pdf_proxy_url': '',
        'summary': "$orgRaw tarafından yayımlanan resmî ilan: $fixedTitle. Başvuru tarihleri: $dateRaw.",
        'requirements': ['Kesin şartlar ve başvuru adresi için T.C. Kamu İlan Portalını inceleyiniz.'],
        'is_verified': true,
        'source': 'kamuilan_sbb',
        'published_at': pubStr,
      });
    }
    return out;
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
