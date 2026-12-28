import 'dart:async';
import 'dart:ui';
import 'package:flutter/material.dart';
import 'package:cloud_firestore/cloud_firestore.dart';
import '../theme/app_theme.dart';
import '../services/api_service.dart';
import '../services/auth_service.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:share_plus/share_plus.dart';
import '../services/cache_service.dart';
import '../services/ad_service.dart';
import '../services/firebase_sync_service.dart';
import '../services/notification_service.dart';
import 'profile_settings_screen.dart';
import 'family_subscription_screen.dart';
import 'package:url_launcher/url_launcher.dart';
import 'package:shared_preferences/shared_preferences.dart';
import '../services/in_app_purchase_service.dart';
import '../widgets/announcement_detail_sheet.dart';
import '../data/announcements_catalog.dart';

class ChannelAlarm {
  final String id;
  final String organization;
  final String title;
  final String position;
  final String city;
  final String date;
  final String quota;
  final String deadline;
  final String applicationPlace;
  final String employmentType;
  final String applicationType;
  final List<String> requirements;
  final String status;
  final String description;
  final String officialUrl;
  final IconData logoIcon;
  bool isAlarmActive;
  final String sectorType;      // 'KAMU', 'OZEL'
  final String contentType;     // 'ILAN', 'SINAV', 'MULAKAT', 'SONUC'
  final String category;        // Askeri & Emniyet, Bakanlıklar, Belediyeler & Mahalli İdareler, vb.
  final String educationLevel;  // Okuryazar, Lise, Ön Lisans, Lisans
  final String kpssStatus;      // KPSS'li, KPSS'siz, Muaf
  final String? examDate;
  final bool isVerified;
  final String source;
  final String? pdfProxyUrl;
  DateTime? _cachedParsedDate;
  DateTime get parsedDate => _cachedParsedDate ??= (parseTurkishDate(date) ?? DateTime(2020));

  int? _cachedMinKpssScore;
  int get minKpssScore {
    if (_cachedMinKpssScore != null) return _cachedMinKpssScore!;
    if (kpssStatus == "KPSS'siz" || kpssStatus == "Muaf") {
      return _cachedMinKpssScore = 0;
    }
    for (final req in requirements) {
      final match = RegExp(r'(?:en az\s*)?([5-8][0-9])\s*(?:puan|KPSS)', caseSensitive: false).firstMatch(req);
      if (match != null) {
        final val = int.tryParse(match.group(1) ?? "");
        if (val != null) return _cachedMinKpssScore = val;
      }
    }
    final descMatch = RegExp(r'(?:en az\s*)?([5-8][0-9])\s*(?:KPSS|puan)', caseSensitive: false).firstMatch(description);
    if (descMatch != null) {
      final val = int.tryParse(descMatch.group(1) ?? "");
      if (val != null) return _cachedMinKpssScore = val;
    }
    return _cachedMinKpssScore = 60;
  }

  bool isEligibleForKpss(double score, {String? education}) {
    if (kpssStatus == "KPSS'siz" || kpssStatus == "Muaf") return true;
    if (kpssStatus.contains("Kılavuz")) return true;
    if (education != null && education != "Tümü" && education.isNotEmpty) {
      if (education.contains("Lisans") && !education.contains("Ön") && !educationLevel.contains("Lisans")) {
        return false;
      }
      if (education.contains("Ön Lisans") && !educationLevel.contains("Ön Lisans")) {
        return false;
      }
      if (education.contains("Lise") && !educationLevel.contains("Lise")) {
        return false;
      }
    }
    return score >= minKpssScore;
  }

  Color get statusColor {
    switch (status) {
      case "Açık":
        return const Color(0xFF22C55E); // Yeşil
      case "Yakında":
        return const Color(0xFF3B82F6); // Mavi
      case "Sonuç":
        return const Color(0xFFEF4444); // Kırmızı
      case "Mülakat":
        return const Color(0xFF8B5CF6); // Mor
      case "Kontrol Et":
        return const Color(0xFFF59E0B); // Amber
      case "Kapalı":
      default:
        return const Color(0xFF64748B); // Gri
    }
  }

  ChannelAlarm({
    required this.id,
    required this.organization,
    required this.title,
    String? position,
    this.city = "Ankara",
    this.date = "15.09.2025",
    this.quota = "250",
    this.deadline = "30.09.2025",
    this.applicationPlace = "ÖSYM",
    this.employmentType = "Sözleşmeli Personel",
    this.applicationType = "Online Başvuru",
    this.status = "Açık",
    this.requirements = const [
      "Türkiye Cumhuriyeti vatandaşı olmak.",
      "Kamu haklarından mahrum bulunmamak.",
      "Sağlık açısından görevini yapmasına engel bir durumu olmamak.",
      "KPSS'den ilgili puan türünden en az 70 puan almak.",
    ],
    required this.description,
    required this.officialUrl,
    this.logoIcon = Icons.local_hospital,
    this.isAlarmActive = false,
    this.sectorType = "KAMU",
    this.contentType = "ILAN",
    this.category = "Bakanlıklar",
    this.educationLevel = "Lisans",
    this.kpssStatus = "KPSS'li",
    this.examDate,
    this.isVerified = false,
    this.source = "offline_archive",
    this.pdfProxyUrl,
  }) : position = position ?? title;

  static DateTime? parseTurkishDate(String raw) {
    if (raw.trim().isEmpty) return null;
    try {
      final clean = raw.trim();
      if (clean.contains('.')) {
        final parts = clean.split('.');
        if (parts.length == 3) {
          final day = int.parse(parts[0].trim());
          final month = int.parse(parts[1].trim());
          final year = int.parse(parts[2].trim());
          return DateTime(year, month, day);
        }
      } else if (clean.contains('/')) {
        final parts = clean.split('/');
        if (parts.length == 3) {
          final day = int.parse(parts[0].trim());
          final month = int.parse(parts[1].trim());
          final year = int.parse(parts[2].trim());
          return DateTime(year, month, day);
        }
      } else if (clean.contains('-')) {
        final parts = clean.split('-');
        if (parts.length == 3) {
          final year = int.parse(parts[0].trim());
          final month = int.parse(parts[1].trim());
          final day = int.parse(parts[2].trim());
          return DateTime(year, month, day);
        }
      }
    } catch (_) {}
    return null;
  }

  static String calculateStatus({
    required String startDateStr,
    required String deadlineDateStr,
    DateTime? referenceDate,
    String defaultStatus = "Açık",
  }) {
    if (defaultStatus == "Sonuç") return "Sonuç";

    final ref = referenceDate ?? DateTime.now();
    final today = DateTime(ref.year, ref.month, ref.day);

    final DateTime? deadline = parseTurkishDate(deadlineDateStr);
    final DateTime? startDate = parseTurkishDate(startDateStr);

    // 1. Son başvuru tarihi referans gününden önceyse -> Bitti / Kapalı
    if (deadline != null && today.isAfter(deadline)) {
      return "Kapalı";
    }

    // 2. Başvuru başlangıç tarihi referans gününden sonraysa -> Henüz başlamadı / Yakında
    if (startDate != null && today.isBefore(startDate)) {
      return "Yakında";
    }

    // 3. Başlangıç ile bitiş arasındaysa veya aynı günse -> Açık
    return "Açık";
  }

  ChannelAlarm copyWith({
    String? id,
    String? organization,
    String? title,
    String? position,
    String? city,
    String? date,
    String? quota,
    String? deadline,
    String? applicationPlace,
    String? employmentType,
    String? applicationType,
    List<String>? requirements,
    String? status,
    String? description,
    String? officialUrl,
    IconData? logoIcon,
    bool? isAlarmActive,
    String? sectorType,
    String? contentType,
    String? category,
    String? educationLevel,
    String? kpssStatus,
    String? examDate,
    bool? isVerified,
    String? source,
    String? pdfProxyUrl,
  }) {
    return ChannelAlarm(
      id: id ?? this.id,
      organization: organization ?? this.organization,
      title: title ?? this.title,
      position: position ?? this.position,
      city: city ?? this.city,
      date: date ?? this.date,
      quota: quota ?? this.quota,
      deadline: deadline ?? this.deadline,
      applicationPlace: applicationPlace ?? this.applicationPlace,
      employmentType: employmentType ?? this.employmentType,
      applicationType: applicationType ?? this.applicationType,
      requirements: requirements ?? this.requirements,
      status: status ?? this.status,
      description: description ?? this.description,
      officialUrl: officialUrl ?? this.officialUrl,
      logoIcon: logoIcon ?? this.logoIcon,
      isAlarmActive: isAlarmActive ?? this.isAlarmActive,
      sectorType: sectorType ?? this.sectorType,
      contentType: contentType ?? this.contentType,
      category: category ?? this.category,
      educationLevel: educationLevel ?? this.educationLevel,
      kpssStatus: kpssStatus ?? this.kpssStatus,
      examDate: examDate ?? this.examDate,
      isVerified: isVerified ?? this.isVerified,
      source: source ?? this.source,
      pdfProxyUrl: pdfProxyUrl ?? this.pdfProxyUrl,
    );
  }
}

class HomeFeedScreen extends StatefulWidget {
  final bool isVip;
  final VoidCallback? onUpgradeVip;

  static List<ChannelAlarm> get catalog => _HomeFeedScreenState.staticChannelsCatalog;

  const HomeFeedScreen({
    Key? key,
    this.isVip = false,
    this.onUpgradeVip,
  }) : super(key: key);

  @override
  State<HomeFeedScreen> createState() => _HomeFeedScreenState();
}

class _HomeFeedScreenState extends State<HomeFeedScreen> {
  bool _isUserVip = false;
  bool get _effectiveVip => widget.isVip || _isUserVip;
  bool _sortByNewest = true; // ⚡ Varsayılan olarak en güncel ilanlar en tepede sıralanır
  final int _baseNotificationLimit = 10;
  int _bonusNotifications = 0;
  int _usedNotifications = 0;
  bool _isLoadingLive = false;
  bool _isOfflineMode = false;
  final Set<String> _unlockedWithAdsChannelIds = {};

  // 🎯 Akıllı KPSS Puan & Tercih Durumu
  double _userKpssScore = 0.0;
  String _userKpssType = "P3 - Lisans";
  String _userKpssEducation = "Lisans";
  bool _onlyEligibleKpss = false;

  int get _matchingKpssCount {
    if (_userKpssScore <= 0) return 0;
    return _channels.where((c) => c.status == "Açık" && c.isEligibleForKpss(_userKpssScore, education: _userKpssEducation)).length;
  }

  int get _totalAllowedNotifications => _baseNotificationLimit + _bonusNotifications;
  int get _remainingNotifications => (_totalAllowedNotifications - _usedNotifications).clamp(0, _totalAllowedNotifications);

  @override
  void didUpdateWidget(HomeFeedScreen oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.isVip != oldWidget.isVip) {
      setState(() {
        _isUserVip = widget.isVip;
      });
    }
  }

  Future<void> _checkVipStatus() async {
    final vip = await FirebaseSyncService.isVip();
    if (mounted && vip != _isUserVip) {
      setState(() {
        _isUserVip = vip;
      });
    }
  }

  @override
  void initState() {
    super.initState();
    _isUserVip = widget.isVip;
    _checkVipStatus();
    _loadCachedAlarms();
    _listenToFirestoreAnnouncements();
    _syncWithLiveServer();

    // Arka plan işlemlerini ve dialogları UI çizildikten 1 saniye sonraya alıyoruz (ANR önleme)
    Future.delayed(const Duration(milliseconds: 1000), () {
      if (!mounted) return;
      ApiService.triggerAutoScanSlot();
      _checkFirstLaunchPrompts();
    });

    NotificationService.onLowQuotaWarning = () {
      if (mounted) {
        _loadCachedAlarms();
        _showLowQuotaAlert();
      }
    };
  }

  Future<void> _checkFirstLaunchPrompts() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final hasAcceptedDisclaimer = prefs.getBool("has_accepted_disclaimer") ?? false;
      if (!hasAcceptedDisclaimer && mounted) {
        await _showDisclaimerModal();
      }

      // Puan verme diyaloğu: İlk açılışta değil, kullanıcı uygulamayı en az 3 kez kullandıktan sonra nazikçe sorulur
      final launchCount = (prefs.getInt("app_launch_count") ?? 0) + 1;
      await prefs.setInt("app_launch_count", launchCount);
      final hasShownRate = prefs.getBool("has_shown_rate_dialog") ?? false;
      if (launchCount >= 3 && !hasShownRate && mounted) {
        await _showRateAppDialog();
      }
    } catch (_) {}
  }

  Future<void> _showDisclaimerModal() async {
    await showDialog(
      context: context,
      barrierDismissible: false,
      builder: (ctx) => AlertDialog(
        backgroundColor: const Color(0xFF131E33),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20), side: const BorderSide(color: Color(0xFFF59E0B))),
        title: const Row(
          children: [
            Icon(Icons.gavel, color: Color(0xFFF59E0B), size: 24),
            SizedBox(width: 10),
            Expanded(
              child: Text(
                "Yasal Uyarı & Sorumluluk Reddi",
                style: TextStyle(color: Colors.white, fontWeight: FontWeight.bold, fontSize: 15),
              ),
            ),
          ],
        ),
        content: SingleChildScrollView(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisSize: MainAxisSize.min,
            children: [
              Container(
                padding: const EdgeInsets.all(12),
                decoration: BoxDecoration(
                  color: const Color(0xFF0F172A),
                  borderRadius: BorderRadius.circular(12),
                  border: Border.all(color: const Color(0xFF1E2D4A)),
                ),
                child: const Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      "KamuRadar Bağımsız Bir Takip Servisidir",
                      style: TextStyle(color: Color(0xFF38BDF8), fontWeight: FontWeight.bold, fontSize: 12),
                    ),
                    SizedBox(height: 6),
                    Text(
                      "KamuRadar, herhangi bir devlet kurumu, bakanlık veya resmi kamu teşekkülü ile kurumsal/resmi bir bağı bulunmayan bağımsız bir kamu ilan ve sınav takip platformudur.",
                      style: TextStyle(color: Color(0xFFCBD5E1), fontSize: 11, height: 1.4),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 12),
              const Text(
                "• İlan Kaynakları: Uygulamada yer alan kamu alımları; Resmî Gazete, İŞKUR, Kamu İlan Portalı (kamuilan.sbb.gov.tr) ve ilgili kurumların halka açık resmi internet sitelerinden derlenmektedir.\n\n"
                "• Başvuru İşlemleri: KamuRadar üzerinden başvuru alınmaz. Başvurular yalnızca ilgili kurumun resmî web sayfası üzerinden gerçekleştirilir.\n\n"
                "• Kesin Bilgi: Nihai şartlar ve başvuru kılavuzları için kurumların resmi internet sayfaları esas alınmalıdır.",
                style: TextStyle(color: Color(0xFF94A3B8), fontSize: 11, height: 1.4),
              ),
            ],
          ),
        ),
        actions: [
          SizedBox(
            width: double.infinity,
            child: ElevatedButton(
              style: ElevatedButton.styleFrom(
                backgroundColor: const Color(0xFF2563EB),
                padding: const EdgeInsets.symmetric(vertical: 12),
                shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
              ),
              onPressed: () async {
                final prefs = await SharedPreferences.getInstance();
                await prefs.setBool("has_accepted_disclaimer", true);
                if (ctx.mounted) Navigator.pop(ctx);
              },
              child: const Text("Okudum, Anladım ve Kabul Ediyorum", style: TextStyle(color: Colors.white, fontWeight: FontWeight.bold, fontSize: 12)),
            ),
          )
        ],
      ),
    );
  }

  Future<void> _showRateAppDialog() async {
    int selectedStars = 5;
    await showDialog(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (context, setModalState) => AlertDialog(
          backgroundColor: const Color(0xFF131E33),
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20), side: const BorderSide(color: Color(0xFF38BDF8))),
          title: const Column(
            children: [
              Icon(Icons.stars, color: Color(0xFFF59E0B), size: 36),
              SizedBox(height: 8),
              Text(
                "KamuRadar'ı Değerlendirin",
                style: TextStyle(color: Colors.white, fontWeight: FontWeight.bold, fontSize: 16),
                textAlign: TextAlign.center,
              ),
            ],
          ),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              const Text(
                "Kamu ve KPSS ilanlarını kaçırmamanız için her gün güncellenen KamuRadar'ı beğendiniz mi? Deneyiminizi 5 yıldızla taçlandırarak bize destek olabilirsiniz!",
                style: TextStyle(color: Color(0xFFCBD5E1), fontSize: 12, height: 1.4),
                textAlign: TextAlign.center,
              ),
              const SizedBox(height: 16),
              Row(
                mainAxisAlignment: MainAxisAlignment.center,
                children: List.generate(5, (index) {
                  final starIndex = index + 1;
                  return IconButton(
                    padding: const EdgeInsets.symmetric(horizontal: 4),
                    constraints: const BoxConstraints(),
                    icon: Icon(
                      starIndex <= selectedStars ? Icons.star : Icons.star_border,
                      color: const Color(0xFFF59E0B),
                      size: 32,
                    ),
                    onPressed: () {
                      setModalState(() {
                        selectedStars = starIndex;
                      });
                    },
                  );
                }),
              ),
              const SizedBox(height: 6),
              Text(
                selectedStars == 5 ? "⭐⭐⭐⭐⭐ Harika!" : "$selectedStars Yıldız",
                style: const TextStyle(color: Color(0xFFF59E0B), fontWeight: FontWeight.bold, fontSize: 12),
              ),
            ],
          ),
          actions: [
            Row(
              children: [
                Expanded(
                  child: TextButton(
                    onPressed: () async {
                      final prefs = await SharedPreferences.getInstance();
                      await prefs.setBool("has_shown_rate_dialog", true);
                      if (ctx.mounted) Navigator.pop(ctx);
                    },
                    child: const Text("Daha Sonra", style: TextStyle(color: Color(0xFF94A3B8), fontSize: 12)),
                  ),
                ),
                Expanded(
                  child: ElevatedButton(
                    style: ElevatedButton.styleFrom(
                      backgroundColor: const Color(0xFF22C55E),
                      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
                    ),
                    onPressed: () async {
                      final prefs = await SharedPreferences.getInstance();
                      await prefs.setBool("has_shown_rate_dialog", true);
                      if (ctx.mounted) Navigator.pop(ctx);

                      final playStoreUri = Uri.parse("https://play.google.com/store/apps/details?id=com.kamuradar.app");
                      try {
                        await launchUrl(playStoreUri, mode: LaunchMode.externalApplication);
                      } catch (_) {}
                    },
                    child: const Text("Puan Ver", style: TextStyle(color: Colors.white, fontWeight: FontWeight.bold, fontSize: 12)),
                  ),
                ),
              ],
            )
          ],
        ),
      ),
    );
  }

  StreamSubscription<QuerySnapshot<Map<String, dynamic>>>? _firestoreSubscription;

  void _listenToFirestoreAnnouncements() {
    // Önce canlı doğrulanmış API kaynağını (kamuilan.sbb.gov.tr + ÖSYM + RG) hemen yükle
    _loadLiveVerifiedAnnouncements();

    try {
      _firestoreSubscription = FirebaseSyncService.getAnnouncementsStream().listen((snapshot) {
        if (!mounted) return;
        if (snapshot.docs.isNotEmpty) {
          final now = DateTime.now();
          final List<ChannelAlarm> verifiedRemote = [];

          for (int docIdx = 0; docIdx < snapshot.docs.length; docIdx++) {
            final doc = snapshot.docs[docIdx];
            final data = doc.data();
            final bool isDocVerified = data['is_verified'] == true ||
                data['source'] == 'kamuilan_sbb' ||
                data['source'] == 'osym_live' ||
                data['source'] == 'resmi_gazete';

            // Yalnızca gerçek ve doğrulanmış ilanları kabul et (sahte tarih uydurulmaz!)
            if (!isDocVerified) continue;

            final String startDateStr = (data['date'] ?? data['application_start'] ?? '').toString();
            final String deadlineStr = (data['deadline'] ?? data['application_deadline'] ?? '').toString();
            final defaultStatus = (data['status'] ?? 'Kontrol Et').toString();
            final String? examDate = (data['examDate'] ?? data['exam_date'])?.toString();

            final evaluatedStatus = (defaultStatus == "Sonuç" || defaultStatus == "Mülakat" || defaultStatus == "Kontrol Et")
                ? defaultStatus
                : ChannelAlarm.calculateStatus(
                    startDateStr: startDateStr,
                    deadlineDateStr: deadlineStr,
                    referenceDate: now,
                    defaultStatus: defaultStatus,
                  );

            // Süresi dolmuş ilanları kullanıcıya "Açık" olarak ASLA gösterme
            if (evaluatedStatus == "Kapalı") continue;

            final category = (data['category'] ?? 'Bakanlıklar').toString();

            verifiedRemote.add(ChannelAlarm(
              id: doc.id,
              organization: (data['organization'] ?? 'Kamu Kurumu').toString(),
              title: (data['title'] ?? 'Kamu Alım İlanı').toString(),
              position: (data['position'] ?? data['title'] ?? 'Kamu Görevlisi').toString(),
              city: (data['city'] ?? 'Tüm Türkiye').toString(),
              date: startDateStr,
              quota: (data['quota'] ?? 'İlanda Belirtildi').toString(),
              deadline: deadlineStr,
              applicationPlace: (data['applicationPlace'] ?? data['application_place'] ?? 'Resmî İlan Portalı').toString(),
              employmentType: (data['employmentType'] ?? data['employment_type'] ?? 'Kamu Personeli').toString(),
              applicationType: (data['applicationType'] ?? data['application_type'] ?? 'Resmî İlanda Belirtilmiştir').toString(),
              status: evaluatedStatus,
              requirements: (data['requirements'] is List)
                  ? List<String>.from((data['requirements'] as List).map((e) => e.toString()))
                  : ["Kesin şartlar için resmî ilan metnini inceleyiniz."],
              description: (data['description'] ?? data['summary'] ?? 'Detaylı başvuru kılavuzu için resmî bağlantıyı açınız.').toString(),
              officialUrl: _sanitizeOfficialUrl((data['officialUrl'] ?? data['official_url'] ?? 'https://kamuilan.sbb.gov.tr').toString()),
              logoIcon: _getIconForCategory(category),
              sectorType: (data['sectorType'] ?? data['sector_type'] ?? 'KAMU').toString(),
              contentType: (data['contentType'] ?? data['content_type'] ?? 'ILAN').toString(),
              category: category,
              educationLevel: (data['educationLevel'] ?? data['education_level'] ?? 'İlan Kılavuzunda Belirtilir').toString(),
              kpssStatus: (data['kpssStatus'] ?? data['kpss_status'] ?? 'İlan Kılavuzunda Belirtilir').toString(),
              examDate: (examDate != null && examDate.isNotEmpty) ? examDate : null,
              isVerified: true,
              source: (data['source'] ?? 'kamuilan_sbb').toString(),
              pdfProxyUrl: (data['pdf_proxy_url'] ?? '').toString().isNotEmpty ? data['pdf_proxy_url'].toString() : null,
            ));
          }

          if (verifiedRemote.isNotEmpty) {
            _applyVerifiedChannels(verifiedRemote);
          }
        }
      }, onError: (_) {});
    } catch (_) {}
  }

  Future<void> _loadLiveVerifiedAnnouncements({bool refresh = false}) async {
    try {
      final result = await ApiService.getLiveVerifiedAnnouncements(refresh: refresh, includeClosed: false);
      final rawList = result['announcements'];
      if (rawList is! List || rawList.isEmpty) return;

      final now = DateTime.now();
      final List<ChannelAlarm> liveChannels = [];
      for (final entry in rawList) {
        final data = Map<String, dynamic>.from(entry as Map);
        final startDateStr = (data['application_start'] ?? data['date'] ?? '').toString();
        final deadlineStr = (data['application_deadline'] ?? data['deadline'] ?? '').toString();
        final rawStatus = (data['status'] ?? 'Kontrol Et').toString();
        final evaluatedStatus = (rawStatus == "Sonuç" || rawStatus == "Mülakat" || rawStatus == "Kontrol Et")
            ? rawStatus
            : ChannelAlarm.calculateStatus(
                startDateStr: startDateStr,
                deadlineDateStr: deadlineStr,
                referenceDate: now,
                defaultStatus: rawStatus,
              );
        if (evaluatedStatus == "Kapalı") continue;

        final category = (data['category'] ?? 'Bakanlıklar').toString();
        liveChannels.add(ChannelAlarm(
          id: (data['id'] ?? '').toString(),
          organization: (data['organization'] ?? 'Kamu Kurumu').toString(),
          title: (data['title'] ?? 'Resmî Kamu İlanı').toString(),
          position: (data['position'] ?? data['title'] ?? 'Kamu Görevlisi').toString(),
          city: (data['city'] ?? 'Tüm Türkiye').toString(),
          date: startDateStr.isNotEmpty ? startDateStr : (data['published_at'] ?? '').toString(),
          quota: (data['quota'] ?? 'İlanda Belirtildi').toString(),
          deadline: deadlineStr,
          applicationPlace: (data['application_place'] ?? 'Resmî İlan Portalı').toString(),
          employmentType: (data['employment_type'] ?? 'Kamu Personeli').toString(),
          applicationType: (data['application_type'] ?? 'Resmî İlanda Belirtilmiştir').toString(),
          status: evaluatedStatus,
          requirements: (data['requirements'] is List)
              ? List<String>.from((data['requirements'] as List).map((e) => e.toString()))
              : ["Kesin şartlar için resmî ilan metnini inceleyiniz."],
          description: (data['summary'] ?? data['description'] ?? 'Resmî ilan detaylarını inceleyiniz.').toString(),
          officialUrl: _sanitizeOfficialUrl((data['official_url'] ?? 'https://kamuilan.sbb.gov.tr').toString()),
          logoIcon: _getIconForCategory(category),
          sectorType: (data['sector_type'] ?? 'KAMU').toString(),
          contentType: (data['content_type'] ?? 'ILAN').toString(),
          category: category,
          educationLevel: (data['education_level'] ?? 'İlan Kılavuzunda Belirtilir').toString(),
          kpssStatus: (data['kpss_status'] ?? 'İlan Kılavuzunda Belirtilir').toString(),
          examDate: (data['exam_date'] ?? '').toString().isNotEmpty ? data['exam_date'].toString() : null,
          isVerified: true,
          source: (data['source'] ?? 'kamuilan_sbb').toString(),
          pdfProxyUrl: (data['pdf_proxy_url'] ?? '').toString().isNotEmpty ? data['pdf_proxy_url'].toString() : null,
        ));
      }

      if (liveChannels.isNotEmpty && mounted) {
        _applyVerifiedChannels(liveChannels);
        setState(() {
          _isOfflineMode = result['from_cache'] == true;
        });
      }
    } catch (_) {}
  }

  void _applyVerifiedChannels(List<ChannelAlarm> verified) {
    if (!mounted || verified.isEmpty) return;

    final int verifiedIlanCount = verified.where((c) => c.contentType == "ILAN").length;
    final order = {"Açık": 0, "Sonuç": 1, "Mülakat": 1, "Yakında": 2, "Kontrol Et": 3};

    List<ChannelAlarm> nextList;
    if (verifiedIlanCount >= 5) {
      // Tam ve doğrulanmış ilan listesi geldi -> doğrudan bunu göster!
      nextList = List.from(verified);
    } else {
      // Kısmi yanıt (ör. sadece 1 ÖSYM sonucu) geldiyse mevcut listeyi ASLA silme, üste birleştir!
      final incomingIds = verified.map((e) => e.id).toSet();
      final existingVerified = _channels.where((c) => c.isVerified && !incomingIds.contains(c.id)).toList();
      final existingOther = _channels.where((c) => !c.isVerified && !incomingIds.contains(c.id)).toList();
      nextList = [...verified, ...existingVerified, ...existingOther];
    }

    nextList.sort((a, b) {
      final oa = order[a.status] ?? 3;
      final ob = order[b.status] ?? 3;
      if (oa != ob) return oa.compareTo(ob);
      final da = ChannelAlarm.parseTurkishDate(a.deadline) ?? DateTime(2099);
      final db = ChannelAlarm.parseTurkishDate(b.deadline) ?? DateTime(2099);
      return da.compareTo(db);
    });

    setState(() {
      _channels
        ..clear()
        ..addAll(nextList);
    });
    _initFreeAnnouncementIds(_channels);
  }

  static String _sanitizeOfficialUrl(String url) {
    if (url.contains("kamuradar.app") || url.contains("isealimkariyerkapisi.cbiko.gov.tr")) {
      return "https://kariyerkapisi.gov.tr";
    }
    if (url.contains("vatandas.jandarma.gov.tr")) {
      return "https://personeltemin.jandarma.gov.tr";
    }
    if (url.contains("baglantilar/kurum-disi")) {
      return "https://esube.iskur.gov.tr";
    }
    if (url.contains("ilbank.gov.tr") && !url.contains("www.")) {
      return "https://www.ilbank.gov.tr";
    }
    return url;
  }

  IconData _getIconForCategory(String category) {
    final catLower = category.toLowerCase();
    if (catLower.contains("asker") || catLower.contains("jandarma") || catLower.contains("polis") || catLower.contains("emniyet")) {
      return Icons.shield;
    } else if (catLower.contains("sağlık") || catLower.contains("hastane")) {
      return Icons.local_hospital;
    } else if (catLower.contains("işkur") || catLower.contains("işçi") || catLower.contains("typ")) {
      return Icons.engineering;
    } else if (catLower.contains("belediye")) {
      return Icons.location_city;
    } else if (catLower.contains("üniversite") || catLower.contains("akademik")) {
      return Icons.school;
    } else if (catLower.contains("sınav") || catLower.contains("ösym") || catLower.contains("kpss")) {
      return Icons.fact_check;
    } else if (catLower.contains("kit") || catLower.contains("banka")) {
      return Icons.account_balance;
    }
    return Icons.business_center;
  }

  @override
  void dispose() {
    _firestoreSubscription?.cancel();
    super.dispose();
  }

  Future<void> _loadCachedAlarms() async {
    try {
      final activeIds = await CacheService.getActiveAlarms();
      final bonus = await CacheService.getBonusNotifications();
      final used = await CacheService.getUsedNotifications();
      final kpssProfile = await CacheService.getUserKpssProfile();
      final double score = (kpssProfile['score'] as num?)?.toDouble() ?? 0.0;
      final String kType = (kpssProfile['type'] ?? "P3 - Lisans").toString();
      final String edu = (kpssProfile['education'] ?? "Lisans").toString();
      final bool onlyEligible = kpssProfile['onlyEligible'] == true;

      final prefs = await SharedPreferences.getInstance();
      final savedFreeIds = prefs.getStringList("free_preview_ids");
      if (savedFreeIds != null && savedFreeIds.isNotEmpty && !_freeIdsInitialized) {
        _freeAnnouncementIds = savedFreeIds.toSet();
        _freeIdsInitialized = true;
      }

      final adUnlocked = prefs.getStringList("unlocked_with_ads_ids");
      if (adUnlocked != null && adUnlocked.isNotEmpty) {
        _unlockedWithAdsChannelIds.addAll(adUnlocked);
      }

      // DÜRÜSTLÜK PRENSİBİ: Hiçbir ilanın tarihi yapay olarak kaydırılmaz!
      // Son başvuru tarihi geçmişse 'Kapalı', başlamamışsa 'Yakında', devam ediyorsa 'Açık'.
      final now = DateTime.now();
      for (int i = 0; i < _channels.length; i++) {
        final current = _channels[i];
        if (current.status == "Sonuç" || current.status == "Mülakat" || current.status == "Kontrol Et") {
          continue;
        }
        final evaluated = ChannelAlarm.calculateStatus(
          startDateStr: current.date,
          deadlineDateStr: current.deadline,
          referenceDate: now,
          defaultStatus: current.status,
        );
        _channels[i] = current.copyWith(status: evaluated);
      }

      if (mounted) {
        setState(() {
          _bonusNotifications = bonus;
          _usedNotifications = used;
          _userKpssScore = score;
          _userKpssType = kType;
          _userKpssEducation = edu;
          _onlyEligibleKpss = onlyEligible;
          if (activeIds.isNotEmpty) {
            for (var ch in _channels) {
              ch.isAlarmActive = activeIds.contains(ch.id);
            }
          }
        });
      }
    } catch (_) {}
  }

  Future<void> _syncWithLiveServer() async {
    try {
      setState(() => _isLoadingLive = true);
      await _loadLiveVerifiedAnnouncements(refresh: true);
      if (mounted) {
        setState(() {
          _isLoadingLive = false;
        });
      }
    } catch (_) {
      if (mounted) {
        setState(() {
          _isOfflineMode = true;
          _isLoadingLive = false;
        });
      }
    }
  }

  void _shareOnWhatsApp(ChannelAlarm ch) {
    final shareText = "📢 ${ch.organization} Alımı / Takvimi: ${ch.title}!\n\n"
        "Detaylar ve başvuru adresi: ${ch.officialUrl}\n\n"
        "🔔 Hiçbir kamu ve KPSS sınavını kaçırmamak için KamuRadar uygulamasını Google Play'den indir:\n"
        "https://play.google.com/store/apps/details?id=com.kamuradar.app";
    Share.share(shareText, subject: ch.title);
  }



  Future<void> _loginWithGoogle() async {
    try {
      final user = await AuthService.signInWithGoogle();
      if (user != null && mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text("Hoş geldin, ${user.displayName}! 👋")),
        );
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text("Giriş yapılamadı: $e")),
        );
      }
    }
  }

  void _showUserMenu(User user) {
    showModalBottomSheet(
      context: context,
      shape: const RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(24))),
      builder: (ctx) => Padding(
        padding: const EdgeInsets.all(24.0),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            CircleAvatar(
              radius: 30,
              backgroundImage: user.photoURL != null ? NetworkImage(user.photoURL!) : null,
              child: user.photoURL == null ? const Icon(Icons.person, size: 30) : null,
            ),
            const SizedBox(height: 12),
            Text(user.displayName ?? "Kullanıcı", style: const TextStyle(fontSize: 16, fontWeight: FontWeight.bold)),
            Text(user.email ?? "", style: TextStyle(fontSize: 12, color: Colors.grey.shade600)),
            const SizedBox(height: 12),
            ListTile(
              leading: const Icon(Icons.tune, color: AppTheme.primaryBlue),
              title: const Text("Profil & Bildirim Ayarları", style: TextStyle(fontWeight: FontWeight.bold)),
              subtitle: const Text("İlan alarm kotası ve uygulama tercihleri", style: TextStyle(fontSize: 11)),
              onTap: () {
                Navigator.pop(ctx);
                Navigator.push(
                  context,
                  MaterialPageRoute(
                    builder: (context) => ProfileSettingsScreen(
                      isVip: _isUserVip,
                      onUpgradeVip: () => setState(() => _isUserVip = true),
                    ),
                  ),
                );
              },
            ),
            const Divider(height: 1),
            ListTile(
              leading: const Icon(Icons.logout, color: Colors.red),
              title: const Text("Çıkış Yap", style: TextStyle(color: Colors.red, fontWeight: FontWeight.bold)),
              onTap: () async {
                Navigator.pop(ctx);
                await AuthService.signOut();
                if (mounted) {
                  ScaffoldMessenger.of(context).showSnackBar(
                    const SnackBar(content: Text("Oturum kapatıldı.")),
                  );
                }
              },
            ),
          ],
        ),
      ),
    );
  }


  static List<ChannelAlarm> get staticChannelsCatalog => AnnouncementsCatalog.staticCatalog;
  late final List<ChannelAlarm> _channels = List.from(staticChannelsCatalog);


  int get _activeCount => _channels.where((c) => c.isAlarmActive).length;

  // 🔓 Ücretsiz kullanıcıya gösterilecek 4 sabit ilan ID'si
  // Firebase'den ilk yüklemede seçilir, SharedPreferences'a kaydedilir → sonraki açılışlarda değişmez
  Set<String> _freeAnnouncementIds = {
    "saglik-01",
    "polis-01",
    "adalet-01",
    "jandarma-01",
  }; // Fallback: statik catalog ID'leri

  bool _freeIdsInitialized = false;

  /// Firebase verisi yüklendikten sonra 4 ücretsiz ilan ID'sini belirler.
  /// Önce is_free_preview:true olanları arar, yoksa ilk 4 Açık ilanı seçer.
  /// Seçilen ID'ler SharedPreferences'a kaydedilir ve bir daha değişmez.
  Future<void> _initFreeAnnouncementIds(List<ChannelAlarm> channels) async {
    final prefs = await SharedPreferences.getInstance();
    final availableIds = channels.map((c) => c.id).toSet();

    // 1. Daha önce kaydedilmiş ID'ler hala mevcut listedeyse onları koru
    final savedIds = prefs.getStringList("free_preview_ids");
    if (savedIds != null && savedIds.isNotEmpty) {
      final validSaved = savedIds.where((id) => availableIds.contains(id)).toList();
      if (validSaved.length >= 2) {
        if (mounted) {
          setState(() {
            _freeAnnouncementIds = validSaved.toSet();
            _freeIdsInitialized = true;
          });
        }
        return;
      }
    }

    // 2. Doğrulanmış açık kamu ilanlarından ilk 4 tanesini ücretsiz önizleme olarak seç
    // Önce Açık olan Kamu ilanlarına bak, yetmezse genel Açık ilanlara, yetmezse mevcut kanallara bak
    var candidates = channels
        .where((c) => c.status == "Açık" && c.sectorType == "KAMU")
        .toList();
    if (candidates.length < 4) {
      candidates = channels.where((c) => c.status == "Açık").toList();
    }
    if (candidates.isEmpty) {
      candidates = List.from(channels);
    }

    final selected = candidates.take(4).map((c) => c.id).toList();

    if (selected.isNotEmpty) {
      await prefs.setStringList("free_preview_ids", selected);
      if (mounted) {
        setState(() {
          _freeAnnouncementIds = selected.toSet();
          _freeIdsInitialized = true;
        });
      }
    }
  }

  bool _isChannelLocked(ChannelAlarm ch) {
    if (_effectiveVip) return false;
    if (_unlockedWithAdsChannelIds.contains(ch.id)) return false;
    return !_freeAnnouncementIds.contains(ch.id);
  }


  int _selectedTabIndex = 0; // 0: İlanlar, 1: Sınav Takvimi, 2: Sonuç & Mülakat
  String _selectedSector = "Tümü"; // "Tümü", "Kamu", "Normal"
  String _selectedCategory = "Tümü";
  String _selectedKpss = "Tümü";
  String _selectedEducation = "Tümü";
  String _selectedStatus = "Tümü"; // "Tümü", "Açık", "Yakında", "Kapalı"
  String _searchQuery = "";
  final TextEditingController _searchController = TextEditingController();

  int get _activeFilterCount {
    int count = 0;
    if (_selectedSector != "Tümü") count++;
    if (_selectedCategory != "Tümü") count++;
    if (_selectedKpss != "Tümü") count++;
    if (_selectedEducation != "Tümü") count++;
    if (_selectedStatus != "Tümü") count++;
    if (_searchQuery.trim().isNotEmpty) count++;
    return count;
  }

  static const List<String> kAllSectors = [
    "Tümü",
    "Kamu",
    "Normal",
  ];

  static const List<String> kAllStatuses = [
    "Tümü",
    "Açık",
    "Yakında",
    "Kapalı",
  ];

  static const List<String> kAllCategories = [
    "Tümü",
    "Askeri & Emniyet",
    "Bakanlıklar",
    "Belediyeler & Mahalli İdareler",
    "Üniversiteler & Akademik",
    "İŞKUR & Kamu İşçi",
    "KİT & Bankalar",
    "ÖSYM & Sınavlar",
  ];

  static const List<String> kAllKpssStatuses = [
    "Tümü",
    "KPSS'li",
    "KPSS'siz",
    "Muaf",
  ];

  static const List<String> kAllEducationLevels = [
    "Tümü",
    "Okuryazar",
    "Lise",
    "Ön Lisans",
    "Lisans",
  ];

  int get _ilanCount => _channels.where((c) => c.contentType == "ILAN").length;
  int get _sinavCount => _channels.where((c) => c.contentType == "SINAV").length;
  int get _sonucMulakatCount => _channels.where((c) => c.contentType == "MULAKAT" || c.contentType == "SONUC").length;

  int get _kamuCount => _channels.where((c) => c.sectorType == "KAMU").length;
  int get _normalCount => _channels.where((c) => c.sectorType == "OZEL" || c.sectorType == "NORMAL").length;

  int get _openCount => _channels.where((c) => c.status == "Açık").length;
  int get _upcomingCount => _channels.where((c) => c.status == "Yakında").length;
  int get _closedCount => _channels.where((c) => c.status == "Kapalı").length;

  List<ChannelAlarm> get _filteredChannels {
    final query = _searchQuery.trim().toLowerCase();

    final list = _channels.where((c) {
      // 1. Canlı Arama (Metin Arama: Başlık, Kurum, Unvan, Şehir, Açıklama, Kategori)
      if (query.isNotEmpty) {
        final matchTitle = c.title.toLowerCase().contains(query);
        final matchOrg = c.organization.toLowerCase().contains(query);
        final matchPos = c.position.toLowerCase().contains(query);
        final matchCity = c.city.toLowerCase().contains(query);
        final matchDesc = c.description.toLowerCase().contains(query);
        final matchCat = c.category.toLowerCase().contains(query);
        if (!matchTitle && !matchOrg && !matchPos && !matchCity && !matchDesc && !matchCat) {
          return false;
        }
      }

      // 2. Kategori Önceliği (Filtreleme Çakışmasını Önleme)
      // Belirli bir kategori seçildiyse (örn: "ÖSYM & Sınavlar"), sekme kısıtlaması nedeniyle 0 sonuç kalmasını engelle
      if (_selectedCategory != "Tümü") {
        if (c.category != _selectedCategory) return false;
      } else {
        // Kategori "Tümü" iken sekmeye göre filtrele
        if (_selectedStatus == "Yakında") {
          if (_selectedTabIndex == 1 && c.contentType != "SINAV") return false;
        } else if (_selectedStatus == "Açık") {
          if (_selectedTabIndex == 1 && c.contentType != "SINAV") return false;
        } else {
          if (_selectedTabIndex == 0 && c.contentType != "ILAN") return false;
          if (_selectedTabIndex == 1 && c.contentType != "SINAV") return false;
          if (_selectedTabIndex == 2 && c.contentType != "MULAKAT" && c.contentType != "SONUC") return false;
        }
      }

      // 3. Başvuru Durumu (Açık, Yakında, Kapalı)
      if (_selectedStatus != "Tümü" && c.status != _selectedStatus) return false;

      // 4. Sektör Türü (Kamu / Normal)
      if (_selectedSector == "Kamu" && c.sectorType != "KAMU") return false;
      if (_selectedSector == "Normal" && c.sectorType != "OZEL" && c.sectorType != "NORMAL") return false;

      // 5. KPSS Durumu
      if (_selectedKpss != "Tümü" && c.kpssStatus != _selectedKpss) return false;

      // 6. Öğrenim Seviyesi
      if (_selectedEducation != "Tümü") {
        if (_selectedEducation == "Lisans" && !c.educationLevel.contains("Lisans")) return false;
        if (_selectedEducation == "Ön Lisans" && !c.educationLevel.contains("Ön Lisans")) return false;
        if (_selectedEducation == "Lise" && !c.educationLevel.contains("Lise")) return false;
        if ((_selectedEducation == "Okuryazar" || _selectedEducation == "İlköğretim") &&
            !c.educationLevel.contains("Okuryazar") && !c.educationLevel.contains("İlköğretim")) {
          return false;
        }
      }

      // 7. Akıllı KPSS Puanı Eşleşmesi (Kullanıcı "Sadece Puanımın Yettikleri"ni seçtiyse)
      if (_onlyEligibleKpss && _userKpssScore > 0) {
        if (!c.isEligibleForKpss(_userKpssScore, education: _userKpssEducation)) {
          return false;
        }
      }

      return true;
    }).toList();

    // ⚡ En Güncel İlanlar: En son eklenenler ve en yeni tarihli olanlar en başta listelenir
    if (_sortByNewest) {
      list.sort((a, b) => b.parsedDate.compareTo(a.parsedDate));
    }

    // 🔓 Ücretsiz kullanıcılar için açık olan 4 sabit ilan en başta gösterilsin
    if (!_effectiveVip) {
      list.sort((a, b) {
        final aFree = _freeAnnouncementIds.contains(a.id);
        final bFree = _freeAnnouncementIds.contains(b.id);
        if (aFree && !bFree) return -1;
        if (!aFree && bFree) return 1;
        return 0;
      });
    }

    return list;
  }

  Widget _buildMainTab(int index, String label, IconData icon, int count) {
    final isSelected = _selectedTabIndex == index;
    return Expanded(
      child: GestureDetector(
        onTap: () {
          setState(() {
            _selectedTabIndex = index;
          });
        },
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 200),
          padding: const EdgeInsets.symmetric(vertical: 8),
          decoration: BoxDecoration(
            color: isSelected ? AppTheme.primaryBlue : Colors.transparent,
            borderRadius: BorderRadius.circular(10),
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Row(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  Icon(icon, size: 15, color: isSelected ? Colors.white : Colors.white60),
                  const SizedBox(width: 5),
                  Text(
                    label,
                    style: TextStyle(
                      color: isSelected ? Colors.white : Colors.white70,
                      fontWeight: isSelected ? FontWeight.w900 : FontWeight.w600,
                      fontSize: 12,
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 2),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 1),
                decoration: BoxDecoration(
                  color: isSelected ? Colors.white.withValues(alpha: 0.25) : const Color(0xFF1E293B),
                  borderRadius: BorderRadius.circular(8),
                ),
                child: Text(
                  "$count",
                  style: TextStyle(
                    color: isSelected ? Colors.white : Colors.amber,
                    fontSize: 10,
                    fontWeight: FontWeight.w900,
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildSectorTab(String sectorKey, String label) {
    final isSelected = _selectedSector == sectorKey;
    return Expanded(
      child: GestureDetector(
        onTap: () {
          setState(() {
            _selectedSector = sectorKey;
          });
        },
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 200),
          padding: const EdgeInsets.symmetric(vertical: 8),
          decoration: BoxDecoration(
            color: isSelected ? const Color(0xFF2563EB) : Colors.transparent,
            borderRadius: BorderRadius.circular(12),
          ),
          child: Center(
            child: Text(
              label,
              style: TextStyle(
                color: isSelected ? Colors.white : Colors.white70,
                fontWeight: isSelected ? FontWeight.w900 : FontWeight.w600,
                fontSize: 11,
              ),
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildStatusQuickChip(String statusKey, String label, Color activeColor) {
    final isSel = _selectedStatus == statusKey;
    return GestureDetector(
      onTap: () {
        setState(() {
          _selectedStatus = statusKey;
        });
      },
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 150),
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
        decoration: BoxDecoration(
          color: isSel ? activeColor.withValues(alpha: 0.25) : const Color(0xFF131E33),
          borderRadius: BorderRadius.circular(8),
          border: Border.all(
            color: isSel ? activeColor : const Color(0xFF1E2D4A),
            width: isSel ? 1.5 : 1.0,
          ),
        ),
        child: Text(
          label,
          style: TextStyle(
            fontSize: 11,
            fontWeight: isSel ? FontWeight.bold : FontWeight.w500,
            color: isSel ? Colors.white : Colors.white60,
          ),
        ),
      ),
    );
  }

  Widget _buildNewestSortChip() {
    return GestureDetector(
      onTap: () {
        setState(() {
          _sortByNewest = !_sortByNewest;
        });
      },
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 150),
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
        decoration: BoxDecoration(
          gradient: _sortByNewest
              ? const LinearGradient(colors: [Color(0xFFF59E0B), Color(0xFFD97706)])
              : null,
          color: _sortByNewest ? null : const Color(0xFF131E33),
          borderRadius: BorderRadius.circular(8),
          border: Border.all(
            color: _sortByNewest ? Colors.amber : const Color(0xFF1E2D4A),
            width: _sortByNewest ? 1.5 : 1.0,
          ),
          boxShadow: _sortByNewest
              ? [
                  BoxShadow(
                    color: Colors.amber.withValues(alpha: 0.35),
                    blurRadius: 6,
                    offset: const Offset(0, 2),
                  ),
                ]
              : null,
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(
              Icons.bolt,
              size: 13,
              color: _sortByNewest ? const Color(0xFF0F172A) : Colors.amber,
            ),
            const SizedBox(width: 4),
            Text(
              "⚡ En Güncel",
              style: TextStyle(
                fontSize: 11,
                fontWeight: FontWeight.w900,
                color: _sortByNewest ? const Color(0xFF0F172A) : Colors.white70,
              ),
            ),
          ],
        ),
      ),
    );
  }

  void _showFilterModal() {
    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      backgroundColor: const Color(0xFF0F172A),
      shape: const RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(24))),
      builder: (ctx) => StatefulBuilder(
        builder: (context, setModalState) {
          final count = _filteredChannels.length;
          return Container(
            constraints: BoxConstraints(
              maxHeight: MediaQuery.of(context).size.height * 0.85,
            ),
            child: SingleChildScrollView(
              physics: const BouncingScrollPhysics(),
              padding: const EdgeInsets.fromLTRB(20, 16, 20, 30),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Center(
                    child: Container(
                      width: 40,
                      height: 4,
                      decoration: BoxDecoration(color: Colors.white24, borderRadius: BorderRadius.circular(2)),
                    ),
                  ),
                  const SizedBox(height: 14),
                  Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      const Text(
                        "Filtreleme & Arama",
                        style: TextStyle(fontSize: 16, fontWeight: FontWeight.bold, color: Colors.white),
                      ),
                      TextButton.icon(
                        icon: const Icon(Icons.refresh, size: 14, color: Colors.amber),
                        onPressed: () {
                          setState(() {
                            _selectedSector = "Tümü";
                            _selectedCategory = "Tümü";
                            _selectedKpss = "Tümü";
                            _selectedEducation = "Tümü";
                            _selectedStatus = "Tümü";
                            _searchQuery = "";
                            _searchController.clear();
                          });
                          setModalState(() {});
                        },
                        label: const Text("Tümünü Sıfırla", style: TextStyle(color: Colors.amber, fontWeight: FontWeight.bold, fontSize: 12)),
                      ),
                    ],
                  ),
                  const SizedBox(height: 12),
                  const Text("Sektör / Kurum Türü", style: TextStyle(fontSize: 12, fontWeight: FontWeight.bold, color: Colors.white70)),
                  const SizedBox(height: 6),
                  Wrap(
                    spacing: 6,
                    runSpacing: 6,
                    children: kAllSectors.map((sec) {
                      final sel = _selectedSector == sec;
                      return ChoiceChip(
                        label: Text(sec == "Tümü" ? "🌐 Tümü" : (sec == "Kamu" ? "🏛️ Kamu İlanları" : "🏢 Normal (Özel Sektör)")),
                        selected: sel,
                        onSelected: (v) {
                          setState(() => _selectedSector = sec);
                          setModalState(() {});
                        },
                        selectedColor: const Color(0xFF2563EB),
                        backgroundColor: const Color(0xFF1E293B),
                        labelStyle: TextStyle(color: sel ? Colors.white : Colors.white70, fontSize: 11, fontWeight: sel ? FontWeight.bold : FontWeight.normal),
                      );
                    }).toList(),
                  ),
                  const SizedBox(height: 14),
                  const Text("Kategori", style: TextStyle(fontSize: 12, fontWeight: FontWeight.bold, color: Colors.white70)),
                  const SizedBox(height: 6),
                  Wrap(
                    spacing: 6,
                    runSpacing: 6,
                    children: kAllCategories.map((cat) {
                      final sel = _selectedCategory == cat;
                      return ChoiceChip(
                        label: Text(cat),
                        selected: sel,
                        onSelected: (v) {
                          setState(() => _selectedCategory = cat);
                          setModalState(() {});
                        },
                        selectedColor: AppTheme.primaryBlue,
                        backgroundColor: const Color(0xFF1E293B),
                        labelStyle: TextStyle(color: sel ? Colors.white : Colors.white70, fontSize: 11, fontWeight: sel ? FontWeight.bold : FontWeight.normal),
                      );
                    }).toList(),
                  ),
                  const SizedBox(height: 14),
                  const Text("KPSS Durumu", style: TextStyle(fontSize: 12, fontWeight: FontWeight.bold, color: Colors.white70)),
                  const SizedBox(height: 6),
                  Wrap(
                    spacing: 6,
                    runSpacing: 6,
                    children: kAllKpssStatuses.map((k) {
                      final sel = _selectedKpss == k;
                      return ChoiceChip(
                        label: Text(k),
                        selected: sel,
                        onSelected: (v) {
                          setState(() => _selectedKpss = k);
                          setModalState(() {});
                        },
                        selectedColor: const Color(0xFFF59E0B),
                        backgroundColor: const Color(0xFF1E293B),
                        labelStyle: TextStyle(color: sel ? const Color(0xFF0F172A) : Colors.white70, fontSize: 11, fontWeight: sel ? FontWeight.bold : FontWeight.normal),
                      );
                    }).toList(),
                  ),
                  const SizedBox(height: 14),
                  const Text("Öğrenim Seviyesi", style: TextStyle(fontSize: 12, fontWeight: FontWeight.bold, color: Colors.white70)),
                  const SizedBox(height: 6),
                  Wrap(
                    spacing: 6,
                    runSpacing: 6,
                    children: kAllEducationLevels.map((e) {
                      final sel = _selectedEducation == e;
                      return ChoiceChip(
                        label: Text(e),
                        selected: sel,
                        onSelected: (v) {
                          setState(() => _selectedEducation = e);
                          setModalState(() {});
                        },
                        selectedColor: const Color(0xFF10B981),
                        backgroundColor: const Color(0xFF1E293B),
                        labelStyle: TextStyle(color: sel ? Colors.white : Colors.white70, fontSize: 11, fontWeight: sel ? FontWeight.bold : FontWeight.normal),
                      );
                    }).toList(),
                  ),
                  const SizedBox(height: 14),
                  const Text("Başvuru Durumu (Tarihe Göre)", style: TextStyle(fontSize: 12, fontWeight: FontWeight.bold, color: Colors.white70)),
                  const SizedBox(height: 6),
                  Wrap(
                    spacing: 6,
                    runSpacing: 6,
                    children: kAllStatuses.map((s) {
                      final sel = _selectedStatus == s;
                      Color chipColor = const Color(0xFF22C55E);
                      if (s == "Yakında") chipColor = const Color(0xFF3B82F6);
                      if (s == "Kapalı") chipColor = const Color(0xFF64748B);
                      if (s == "Tümü") chipColor = AppTheme.primaryBlue;

                      return ChoiceChip(
                        label: Text(s == "Kapalı" ? "Bitenler (Kapalı)" : (s == "Yakında" ? "Yakında Başlayacaklar" : (s == "Açık" ? "Açık İlanlar" : "Tümü"))),
                        selected: sel,
                        onSelected: (v) {
                          setState(() => _selectedStatus = s);
                          setModalState(() {});
                        },
                        selectedColor: chipColor,
                        backgroundColor: const Color(0xFF1E293B),
                        labelStyle: TextStyle(color: sel ? Colors.white : Colors.white70, fontSize: 11, fontWeight: sel ? FontWeight.bold : FontWeight.normal),
                      );
                    }).toList(),
                  ),
                  const SizedBox(height: 20),
                  SizedBox(
                    width: double.infinity,
                    child: ElevatedButton(
                      style: ElevatedButton.styleFrom(
                        backgroundColor: AppTheme.primaryBlue,
                        padding: const EdgeInsets.symmetric(vertical: 14),
                        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                      ),
                      onPressed: () => Navigator.pop(context),
                      child: Text(
                        "Filtreleri Uygula ($count İlan)",
                        style: const TextStyle(fontWeight: FontWeight.bold, color: Colors.white, fontSize: 13),
                      ),
                    ),
                  ),
                ],
              ),
            ),
          );
        },
      ),
    );
  }

  // 🎯 AKILLI KPSS PUANI & ALIM TABLOSU EŞLEŞME DİYALOĞU
  void _showKpssScoreDialog() {
    double tempScore = _userKpssScore > 0 ? _userKpssScore : 70.0;
    String tempEducation = _userKpssEducation;
    String tempType = _userKpssType;
    final scoreController = TextEditingController(text: tempScore.toStringAsFixed(1));

    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (ctx) {
        return StatefulBuilder(
          builder: (context, setModalState) {
            return Container(
              padding: EdgeInsets.only(
                left: 20,
                right: 20,
                top: 20,
                bottom: MediaQuery.of(context).viewInsets.bottom + 24,
              ),
              decoration: const BoxDecoration(
                color: Color(0xFF0F172A),
                borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
              ),
              child: SingleChildScrollView(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Center(
                      child: Container(
                        width: 40,
                        height: 4,
                        decoration: BoxDecoration(
                          color: Colors.white24,
                          borderRadius: BorderRadius.circular(2),
                        ),
                      ),
                    ),
                    const SizedBox(height: 16),
                    Row(
                      children: [
                        Container(
                          padding: const EdgeInsets.all(8),
                          decoration: BoxDecoration(
                            color: Colors.amber.withValues(alpha: 0.2),
                            borderRadius: BorderRadius.circular(10),
                          ),
                          child: const Icon(Icons.military_tech_rounded, color: Colors.amber, size: 24),
                        ),
                        const SizedBox(width: 12),
                        const Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                "🎯 KPSS Puanı & Akıllı Eşleşme",
                                style: TextStyle(color: Colors.white, fontSize: 16, fontWeight: FontWeight.bold),
                              ),
                              Text(
                                "Puanına uyan yüzlerce kamu alımını anında yeşil gör!",
                                style: TextStyle(color: Colors.white70, fontSize: 12),
                              ),
                            ],
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 20),
                    const Text(
                      "Öğrenim Seviyeniz:",
                      style: TextStyle(color: Colors.white70, fontSize: 12, fontWeight: FontWeight.bold),
                    ),
                    const SizedBox(height: 8),
                    Row(
                      children: ["Lisans", "Ön Lisans", "Lise"].map((edu) {
                        final isSel = tempEducation == edu;
                        return Expanded(
                          child: GestureDetector(
                            onTap: () {
                              setModalState(() {
                                tempEducation = edu;
                                if (edu == "Lisans") tempType = "P3 - Lisans";
                                if (edu == "Ön Lisans") tempType = "P93 - Ön Lisans";
                                if (edu == "Lise") tempType = "P94 - Ortaöğretim";
                              });
                            },
                            child: Container(
                              margin: const EdgeInsets.symmetric(horizontal: 4),
                              padding: const EdgeInsets.symmetric(vertical: 10),
                              decoration: BoxDecoration(
                                color: isSel ? AppTheme.primaryBlue : const Color(0xFF1E293B),
                                borderRadius: BorderRadius.circular(10),
                                border: Border.all(
                                  color: isSel ? const Color(0xFF38BDF8) : Colors.transparent,
                                ),
                              ),
                              alignment: Alignment.center,
                              child: Text(
                                edu,
                                style: TextStyle(
                                  color: isSel ? Colors.white : Colors.white70,
                                  fontWeight: FontWeight.bold,
                                  fontSize: 12,
                                ),
                              ),
                            ),
                          ),
                        );
                      }).toList(),
                    ),
                    const SizedBox(height: 16),
                    Text(
                      "KPSS Puan Türü: $tempType",
                      style: const TextStyle(color: Color(0xFF38BDF8), fontSize: 12, fontWeight: FontWeight.w600),
                    ),
                    const SizedBox(height: 12),
                    const Text(
                      "KPSS Puanınızı Girin (Örn: 72.50):",
                      style: TextStyle(color: Colors.white70, fontSize: 12, fontWeight: FontWeight.bold),
                    ),
                    const SizedBox(height: 8),
                    Container(
                      padding: const EdgeInsets.symmetric(horizontal: 16),
                      decoration: BoxDecoration(
                        color: const Color(0xFF1E293B),
                        borderRadius: BorderRadius.circular(12),
                        border: Border.all(color: const Color(0xFF334155)),
                      ),
                      child: Row(
                        children: [
                          Expanded(
                            child: TextField(
                              controller: scoreController,
                              keyboardType: const TextInputType.numberWithOptions(decimal: true),
                              style: const TextStyle(color: Colors.white, fontSize: 18, fontWeight: FontWeight.bold),
                              decoration: const InputDecoration(
                                border: InputBorder.none,
                                hintText: "70.00",
                                hintStyle: TextStyle(color: Colors.white38),
                              ),
                              onChanged: (val) {
                                final parsed = double.tryParse(val.replaceAll(',', '.'));
                                if (parsed != null) {
                                  setModalState(() {
                                    tempScore = parsed.clamp(0.0, 100.0);
                                  });
                                }
                              },
                            ),
                          ),
                          Container(
                            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                            decoration: BoxDecoration(
                              color: const Color(0xFF22C55E).withValues(alpha: 0.2),
                              borderRadius: BorderRadius.circular(8),
                            ),
                            child: Text(
                              "${tempScore.toStringAsFixed(1)} Puan",
                              style: const TextStyle(color: Color(0xFF22C55E), fontWeight: FontWeight.bold, fontSize: 13),
                            ),
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(height: 12),
                    Slider(
                      value: tempScore.clamp(50.0, 100.0),
                      min: 50.0,
                      max: 100.0,
                      divisions: 100,
                      activeColor: AppTheme.primaryBlue,
                      inactiveColor: const Color(0xFF334155),
                      onChanged: (val) {
                        setModalState(() {
                          tempScore = val;
                          scoreController.text = val.toStringAsFixed(1);
                        });
                      },
                    ),
                    const SizedBox(height: 16),
                    SizedBox(
                      width: double.infinity,
                      height: 48,
                      child: ElevatedButton(
                        style: ElevatedButton.styleFrom(
                          backgroundColor: const Color(0xFF22C55E),
                          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                        ),
                        onPressed: () async {
                          final parsed = double.tryParse(scoreController.text.replaceAll(',', '.')) ?? tempScore;
                          final finalScore = parsed.clamp(0.0, 100.0);
                          await CacheService.saveUserKpssProfile(
                            score: finalScore,
                            kpssType: tempType,
                            education: tempEducation,
                          );
                          if (mounted) {
                            setState(() {
                              _userKpssScore = finalScore;
                              _userKpssType = tempType;
                              _userKpssEducation = tempEducation;
                            });
                            Navigator.pop(ctx);
                            ScaffoldMessenger.of(context).showSnackBar(
                              SnackBar(
                                content: Text("🎯 KPSS Puanı ($finalScore) kaydedildi! $_matchingKpssCount ilan puanına yetiyor."),
                                backgroundColor: const Color(0xFF22C55E),
                              ),
                            );
                          }
                        },
                        child: const Text(
                          "Puanımı Kaydet ve İlanları Eşleştir",
                          style: TextStyle(color: Colors.white, fontWeight: FontWeight.bold, fontSize: 14),
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            );
          },
        );
      },
    );
  }

  // 🎯 AKILLI KPSS EŞLEŞTİRME KARTI / BANNER
  Widget _buildKpssMatcherBanner() {
    if (_userKpssScore <= 0) {
      return Padding(
        padding: const EdgeInsets.fromLTRB(16, 4, 16, 8),
        child: Container(
          padding: const EdgeInsets.all(12),
          decoration: BoxDecoration(
            gradient: const LinearGradient(
              colors: [Color(0xFF1E3A8A), Color(0xFF0F172A)],
              begin: Alignment.topLeft,
              end: Alignment.bottomRight,
            ),
            borderRadius: BorderRadius.circular(16),
            border: Border.all(color: Colors.amber.withValues(alpha: 0.6), width: 1.2),
          ),
          child: Row(
            children: [
              Container(
                padding: const EdgeInsets.all(8),
                decoration: BoxDecoration(
                  color: Colors.amber.withValues(alpha: 0.2),
                  shape: BoxShape.circle,
                ),
                child: const Icon(Icons.military_tech_rounded, color: Colors.amber, size: 24),
              ),
              const SizedBox(width: 10),
              const Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      "🎯 KPSS Puanını Gir, Sana Özel İlanları Yakala!",
                      style: TextStyle(color: Colors.white, fontSize: 12, fontWeight: FontWeight.bold),
                    ),
                    SizedBox(height: 2),
                    Text(
                      "Puanına yeten 200+ kamu alımını anında yeşil rozetle gör.",
                      style: TextStyle(color: Colors.white70, fontSize: 10),
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 8),
              ElevatedButton(
                style: ElevatedButton.styleFrom(
                  backgroundColor: Colors.amber,
                  padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                  shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
                  elevation: 0,
                ),
                onPressed: _showKpssScoreDialog,
                child: const Text(
                  "Puanı Gir",
                  style: TextStyle(color: Color(0xFF0F172A), fontWeight: FontWeight.w900, fontSize: 11),
                ),
              ),
            ],
          ),
        ),
      );
    }

    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 4, 16, 8),
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
        decoration: BoxDecoration(
          color: const Color(0xFF131E33),
          borderRadius: BorderRadius.circular(16),
          border: Border.all(color: const Color(0xFF22C55E).withValues(alpha: 0.5), width: 1.2),
        ),
        child: Row(
          children: [
            Container(
              padding: const EdgeInsets.all(6),
              decoration: BoxDecoration(
                color: const Color(0xFF22C55E).withValues(alpha: 0.2),
                shape: BoxShape.circle,
              ),
              child: const Icon(Icons.verified_rounded, color: Color(0xFF22C55E), size: 20),
            ),
            const SizedBox(width: 8),
            Expanded(
              child: InkWell(
                onTap: _showKpssScoreDialog,
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Text(
                          "🎯 KPSS ${_userKpssScore.toStringAsFixed(1)} (${_userKpssType.split(' ')[0]})",
                          style: const TextStyle(color: Colors.white, fontSize: 12, fontWeight: FontWeight.bold),
                        ),
                        const SizedBox(width: 4),
                        const Icon(Icons.edit, size: 12, color: Colors.white54),
                      ],
                    ),
                    Text(
                      "🟢 $_matchingKpssCount İlan Puanına Tam Uyuyor",
                      style: const TextStyle(color: Color(0xFF4ADE80), fontSize: 10, fontWeight: FontWeight.w600),
                    ),
                  ],
                ),
              ),
            ),
            InkWell(
              onTap: () async {
                final newVal = !_onlyEligibleKpss;
                await CacheService.setOnlyEligibleFilter(newVal);
                setState(() => _onlyEligibleKpss = newVal);
              },
              borderRadius: BorderRadius.circular(10),
              child: Container(
                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 5),
                decoration: BoxDecoration(
                  color: _onlyEligibleKpss ? const Color(0xFF22C55E) : const Color(0xFF1E293B),
                  borderRadius: BorderRadius.circular(10),
                  border: Border.all(
                    color: _onlyEligibleKpss ? const Color(0xFF22C55E) : const Color(0xFF334155),
                  ),
                ),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Icon(
                      _onlyEligibleKpss ? Icons.check_circle : Icons.filter_alt_outlined,
                      size: 13,
                      color: _onlyEligibleKpss ? Colors.white : Colors.white70,
                    ),
                    const SizedBox(width: 4),
                    Text(
                      _onlyEligibleKpss ? "Uygunlar" : "Tüm İlanlar",
                      style: TextStyle(
                        fontSize: 10,
                        fontWeight: FontWeight.bold,
                        color: _onlyEligibleKpss ? Colors.white : Colors.white70,
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  // 👑 VIP & PREMIUM İLAN KİLİDİ POP-UP'I (3 PAKETLİ + 2 REKLAM İZLEYEREK AÇ SEÇENEĞİ)
  void _showPremiumUpgradePopUp({ChannelAlarm? targetChannel}) {
    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.white,
      shape: const RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(28))),
      builder: (ctx) => Padding(
        padding: const EdgeInsets.all(24.0),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Container(
              width: 56,
              height: 56,
              decoration: BoxDecoration(
                gradient: const LinearGradient(colors: [Colors.amber, Colors.orange]),
                borderRadius: BorderRadius.circular(18),
                boxShadow: [BoxShadow(color: Colors.amber.withValues(alpha: 0.3), blurRadius: 10, offset: const Offset(0, 4))],
              ),
              child: const Icon(Icons.workspace_premium, color: Color(0xFF0F172A), size: 32),
            ),
            const SizedBox(height: 12),
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 4),
              decoration: BoxDecoration(color: Colors.amber.shade100, borderRadius: BorderRadius.circular(20), border: Border.all(color: Colors.amber.shade300)),
              child: const Text("👑 VIP ÖZEL İLAN & SINAV KİLİDİ", style: TextStyle(fontSize: 10, fontWeight: FontWeight.w900, color: Color(0xFF78350F))),
            ),
            const SizedBox(height: 8),
            Text(
              targetChannel != null ? "${targetChannel.organization} İlan Kilidini Açın" : "Tüm İlanların Kilidini Açın",
              textAlign: TextAlign.center,
              style: const TextStyle(fontSize: 17, fontWeight: FontWeight.w900, color: Color(0xFF0F172A)),
            ),
            const SizedBox(height: 6),
            Text(
              targetChannel != null
                  ? "Bu ilanı 2 kısa reklam izleyerek hemen açabilir veya VIP Aile Planı ile sınırsız erişebilirsiniz."
                  : "İlk 4 ilan ücretsizdir. VIP Aile Planı ile tüm ilanlar, anlık alarmlar ve özel web sitesi nöbetçisine sınırsız erişin.",
              textAlign: TextAlign.center,
              style: TextStyle(fontSize: 11, color: Colors.grey.shade600, height: 1.4),
            ),
            const SizedBox(height: 18),

            // Seçenek A: 2 Reklam İzleyerek Bu İlanın Kilidini Aç (Ücretsiz alternatif)
            if (targetChannel != null) ...[
              SizedBox(
                width: double.infinity,
                child: ElevatedButton.icon(
                  style: ElevatedButton.styleFrom(
                    backgroundColor: const Color(0xFF2563EB),
                    padding: const EdgeInsets.symmetric(vertical: 12),
                    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
                  ),
                  icon: const Icon(Icons.play_circle_fill, color: Colors.white, size: 20),
                  label: const Text(
                    "🎬 2 Reklam İzle (Bu İlanı Aç)",
                    style: TextStyle(color: Colors.white, fontWeight: FontWeight.bold, fontSize: 13),
                  ),
                  onPressed: () {
                    Navigator.pop(ctx);
                    _unlockWithTwoAds(targetChannel);
                  },
                ),
              ),
              const SizedBox(height: 14),
              const Row(
                children: [
                  Expanded(child: Divider()),
                  Padding(
                    padding: EdgeInsets.symmetric(horizontal: 10),
                    child: Text("VEYA SINIRSIZ VIP ALIN", style: TextStyle(fontSize: 10, fontWeight: FontWeight.bold, color: Colors.grey)),
                  ),
                  Expanded(child: Divider()),
                ],
              ),
              const SizedBox(height: 14),
            ],

            // 1. Paket: Yıllık VIP (En Popüler)
            InkWell(
              onTap: () async {
                Navigator.pop(ctx);
                ScaffoldMessenger.of(context).showSnackBar(
                  const SnackBar(content: Text("Google Play Store güvenli satın alma penceresi açılıyor...")),
                );
                final success = await InAppPurchaseService.instance.buyProduct(InAppPurchaseService.yearlyVipId);
                if (!success) {
                  if (mounted) {
                    Navigator.push(
                      context,
                      MaterialPageRoute(
                        builder: (c) => FamilySubscriptionScreen(
                          isVip: _effectiveVip,
                          onPlanPurchased: () {
                            setState(() => _isUserVip = true);
                            widget.onUpgradeVip?.call();
                          },
                        ),
                      ),
                    );
                  }
                }
              },
              child: Container(
                padding: const EdgeInsets.all(14),
                decoration: BoxDecoration(
                  gradient: const LinearGradient(colors: [Color(0xFF0F172A), Color(0xFF1E293B)]),
                  borderRadius: BorderRadius.circular(16),
                  border: Border.all(color: Colors.amber, width: 2),
                  boxShadow: [BoxShadow(color: Colors.amber.withValues(alpha: 0.25), blurRadius: 8, offset: const Offset(0, 3))],
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      children: [
                        Container(
                          padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
                          decoration: BoxDecoration(color: Colors.amber, borderRadius: BorderRadius.circular(6)),
                          child: const Text("👑 EN POPÜLER • %37 TASARRUF", style: TextStyle(fontSize: 9, fontWeight: FontWeight.w900, color: Color(0xFF0F172A))),
                        ),
                        const Text("299.99 ₺ / yıl", style: TextStyle(color: Colors.amber, fontWeight: FontWeight.w900, fontSize: 13)),
                      ],
                    ),
                    const SizedBox(height: 6),
                    const Text("Yıllık VIP (2 Kişilik Aile Planı)", style: TextStyle(color: Colors.white, fontWeight: FontWeight.bold, fontSize: 13)),
                    const SizedBox(height: 2),
                    const Text("1 Yıl boyunca tüm ilanlar açık, özel web sitesi nöbetçisi ve 1 arkadaş slotu.", style: TextStyle(color: Colors.white70, fontSize: 10)),
                  ],
                ),
              ),
            ),
            const SizedBox(height: 10),

            // 2. Paket: Aylık VIP
            InkWell(
              onTap: () async {
                Navigator.pop(ctx);
                ScaffoldMessenger.of(context).showSnackBar(
                  const SnackBar(content: Text("Google Play Store güvenli satın alma penceresi açılıyor...")),
                );
                final success = await InAppPurchaseService.instance.buyProduct(InAppPurchaseService.monthlyVipId);
                if (!success) {
                  if (mounted) {
                    Navigator.push(
                      context,
                      MaterialPageRoute(
                        builder: (c) => FamilySubscriptionScreen(
                          isVip: _effectiveVip,
                          onPlanPurchased: () {
                            setState(() => _isUserVip = true);
                            widget.onUpgradeVip?.call();
                          },
                        ),
                      ),
                    );
                  }
                }
              },
              child: Container(
                padding: const EdgeInsets.all(12),
                decoration: BoxDecoration(
                  color: const Color(0xFFF8FAFC),
                  borderRadius: BorderRadius.circular(14),
                  border: Border.all(color: Colors.grey.shade300),
                ),
                child: const Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text("Aylık VIP Aile Paketi (2 Kişi)", style: TextStyle(fontWeight: FontWeight.bold, fontSize: 12, color: Color(0xFF0F172A))),
                        SizedBox(height: 2),
                        Text("Tüm kilitler açık, özel web nöbetçisi, 1 arkadaş dahil.", style: TextStyle(fontSize: 10, color: Colors.black54)),
                      ],
                    ),
                    Text("39.99 ₺ / ay", style: TextStyle(fontWeight: FontWeight.w900, fontSize: 12, color: Color(0xFF0F172A))),
                  ],
                ),
              ),
            ),
            const SizedBox(height: 10),

            TextButton.icon(
              icon: const Icon(Icons.vpn_key, size: 14, color: Color(0xFF2563EB)),
              label: const Text("Promosyon / Aile Kodunuz mu Var? Kod Girin", style: TextStyle(fontSize: 11, color: Color(0xFF2563EB), fontWeight: FontWeight.bold)),
              onPressed: () {
                Navigator.pop(ctx);
                Navigator.push(
                  context,
                  MaterialPageRoute(
                    builder: (c) => FamilySubscriptionScreen(
                      isVip: _effectiveVip,
                      onPlanPurchased: () {
                        setState(() => _isUserVip = true);
                        widget.onUpgradeVip?.call();
                      },
                    ),
                  ),
                );
              },
            ),
            const SizedBox(height: 6),

            TextButton(
              onPressed: () => Navigator.pop(ctx),
              child: const Text("Şimdilik Kapat", style: TextStyle(fontSize: 11, color: Colors.grey, fontWeight: FontWeight.bold)),
            ),
          ],
        ),
      ),
    );
  }

  /// 🎬 2 Reklam İzleyerek İlan Kilidini Açma Motoru
  void _unlockWithTwoAds(ChannelAlarm channel) {
    ScaffoldMessenger.of(context).showSnackBar(
      const SnackBar(
        content: Text("🎬 1. Reklam yükleniyor (1/2)... Lütfen sonuna kadar izleyin."),
        duration: Duration(seconds: 3),
      ),
    );

    AdService.instance.showRewardedAd(
      onRewardEarned: () {
        // 1. Reklam tamamlandı, kullanıcıya bilgi ver ve 2. reklamı aç
        if (!mounted) return;
        showDialog(
          context: context,
          barrierDismissible: false,
          builder: (dialogCtx) => AlertDialog(
            backgroundColor: const Color(0xFF131E33),
            shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(18)),
            title: const Row(
              children: [
                Icon(Icons.check_circle, color: Color(0xFF22C55E), size: 24),
                SizedBox(width: 8),
                Text("1. Reklam Tamamlandı (1/2)", style: TextStyle(color: Colors.white, fontSize: 15, fontWeight: FontWeight.bold)),
              ],
            ),
            content: const Text(
              "İlanın kilidini açmak için lütfen 2. kısa reklamı da izleyin.",
              style: TextStyle(color: Color(0xFFCBD5E1), fontSize: 12),
            ),
            actions: [
              ElevatedButton.icon(
                style: ElevatedButton.styleFrom(
                  backgroundColor: const Color(0xFF22C55E),
                  shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
                ),
                icon: const Icon(Icons.play_circle_fill, size: 16),
                label: const Text("2. Reklamı İzle (Kilidi Aç)"),
                onPressed: () {
                  Navigator.pop(dialogCtx);
                  AdService.instance.showRewardedAd(
                    onRewardEarned: () async {
                      if (!mounted) return;
                      // Her 2 reklam da izlendi! İlanı yerel olarak aç
                      final prefs = await SharedPreferences.getInstance();
                      final currentList = prefs.getStringList("unlocked_with_ads_ids") ?? [];
                      if (!currentList.contains(channel.id)) {
                        currentList.add(channel.id);
                        await prefs.setStringList("unlocked_with_ads_ids", currentList);
                      }
                      setState(() {
                        _unlockedWithAdsChannelIds.add(channel.id);
                      });

                      ScaffoldMessenger.of(context).showSnackBar(
                        SnackBar(
                          backgroundColor: const Color(0xFF22C55E),
                          content: Text("🎉 Tebrikler! '${channel.organization}' ilanı kilidi açıldı."),
                        ),
                      );

                      // Kilidi açılan ilanın detay sayfasını hemen aç
                      AnnouncementDetailSheet.show(
                        context,
                        AnnouncementDetailData(
                          id: channel.id,
                          organization: channel.organization,
                          title: channel.title,
                          position: channel.position,
                          city: channel.city,
                          date: channel.date,
                          deadline: channel.deadline,
                          quota: channel.quota,
                          applicationPlace: channel.applicationPlace,
                          employmentType: channel.employmentType,
                          applicationType: channel.applicationType,
                          requirements: channel.requirements,
                          officialUrl: channel.officialUrl,
                          status: channel.status,
                          logoIcon: channel.logoIcon,
                          category: channel.category,
                          contentType: channel.contentType,
                          educationLevel: channel.educationLevel,
                          kpssStatus: channel.kpssStatus,
                          examDate: channel.examDate,
                          isVerified: channel.isVerified,
                          source: channel.source,
                          pdfProxyUrl: channel.pdfProxyUrl,
                        ),
                        isVip: true, // Reklamla açıldığı için VIP gibi göster
                      );
                    },
                    onFailure: (err) {
                      if (mounted) {
                        ScaffoldMessenger.of(context).showSnackBar(
                          SnackBar(backgroundColor: const Color(0xFFEF4444), content: Text(err)),
                        );
                      }
                    },
                  );
                },
              ),
            ],
          ),
        );
      },
      onFailure: (err) {
        if (mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(backgroundColor: const Color(0xFFEF4444), content: Text(err)),
          );
        }
      },
    );
  }

  // KALAN 1 HAK POP-UP UYARISI
  void _showLowQuotaAlert() {
    if (_effectiveVip) return;
    if (_remainingNotifications != 1) return;

    showDialog(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: const Color(0xFF131E33),
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(20),
          side: const BorderSide(color: Color(0xFFF59E0B), width: 1.5),
        ),
        title: const Row(
          children: [
            Icon(Icons.warning_amber_rounded, color: Color(0xFFF59E0B), size: 28),
            SizedBox(width: 10),
            Expanded(
              child: Text(
                "Son 1 Bildirim Hakkı!",
                style: TextStyle(color: Colors.white, fontWeight: FontWeight.bold, fontSize: 16),
              ),
            ),
          ],
        ),
        content: const Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              "Ücretsiz bildirim kotanızdan yalnızca 1 hakkınız kaldı. Yeni kamu ve KPSS ilanlarını anında yakalamak için:",
              style: TextStyle(color: Color(0xFFCBD5E1), fontSize: 13, height: 1.4),
            ),
            SizedBox(height: 12),
            Text(
              "• 🎬 Kısa bir reklam izleyerek anında +2 ek hak kazanabilirsiniz.\n• 👑 VIP Aile Planı'na geçerek 2 kişi sınırsız ve anlık bildirim alabilirsiniz.",
              style: TextStyle(color: Color(0xFF94A3B8), fontSize: 12, height: 1.5),
            ),
          ],
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: const Text("Kapat", style: TextStyle(color: Color(0xFF94A3B8))),
          ),
          OutlinedButton.icon(
            style: OutlinedButton.styleFrom(
              foregroundColor: const Color(0xFF38BDF8),
              side: const BorderSide(color: Color(0xFF38BDF8)),
              shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
            ),
            icon: const Icon(Icons.play_circle_fill, size: 16),
            label: const Text("Reklam İzle (+2 Hak)"),
            onPressed: () {
              Navigator.pop(ctx);
              AdService.instance.showRewardedAd(
                onStarted: () {
                  ScaffoldMessenger.of(context).showSnackBar(
                    const SnackBar(content: Text("🎬 Sponsorlu reklam yükleniyor ve oynatılıyor...")),
                  );
                },
                onRewardEarned: () async {
                  if (mounted) {
                    final newBonus = _bonusNotifications + 2;
                    await CacheService.saveBonusNotifications(newBonus);
                    setState(() {
                      _bonusNotifications = newBonus;
                    });
                    ScaffoldMessenger.of(context).showSnackBar(
                      SnackBar(
                        backgroundColor: Colors.green.shade700,
                        content: Text("🎉 Video tamamlandı! +2 Bildirim Alma Hakkı tanımlandı (Kalan: $_remainingNotifications)."),
                      ),
                    );
                  }
                },
                onFailure: (err) {
                  ScaffoldMessenger.of(context).showSnackBar(
                    SnackBar(backgroundColor: AppTheme.urgentRed, content: Text(err)),
                  );
                },
              );
            },
          ),
          ElevatedButton.icon(
            style: ElevatedButton.styleFrom(
              backgroundColor: const Color(0xFFF59E0B),
              foregroundColor: const Color(0xFF0F172A),
              shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
            ),
            icon: const Icon(Icons.stars, size: 16),
            label: const Text("VIP Yükselt", style: TextStyle(fontWeight: FontWeight.bold)),
            onPressed: () {
              Navigator.pop(ctx);
              Navigator.push(
                context,
                MaterialPageRoute(
                  builder: (context) => FamilySubscriptionScreen(isVip: _effectiveVip),
                ),
              );
            },
          ),
        ],
      ),
    );
  }

  // AYLIK BİLDİRİM KOTASI POP-UP'I (REKLAMLA YÜKSELEN BÖLÜM)
  void _showNotificationQuotaPopUp() {
    showModalBottomSheet(
      context: context,
      backgroundColor: Colors.white,
      shape: const RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(28))),
      builder: (ctx) => Padding(
        padding: const EdgeInsets.all(24.0),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Container(
              width: 54,
              height: 54,
              decoration: BoxDecoration(
                color: Colors.amber.shade100,
                shape: BoxShape.circle,
              ),
              child: const Icon(Icons.notifications_active, color: Colors.amber, size: 30),
            ),
            const SizedBox(height: 12),
            Text(
              _isUserVip ? "Sınırsız Bildirim (VIP)" : "Aylık Bildirim Kotası (Kalan: $_remainingNotifications / $_totalAllowedNotifications)",
              style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w900),
            ),
            const SizedBox(height: 8),
            Text(
              _isUserVip
                  ? "VIP üyeliğiniz sayesinde tüm kamu alımı ve sınav bildirimleri telefonunuza sınırsız olarak iletilir."
                  : "Ücretsiz hesaplarda ayda 10 adet anlık bildirim alma hakkınız vardır. Reklam izleyerek anında +2 ek bildirim hakkı kazanabilirsiniz!",
              textAlign: TextAlign.center,
              style: TextStyle(fontSize: 12, color: Colors.grey.shade600, height: 1.4),
            ),

            const SizedBox(height: 16),
            Container(
              padding: const EdgeInsets.all(12),
              decoration: BoxDecoration(color: const Color(0xFFF8FAFC), borderRadius: BorderRadius.circular(16)),
              child: const Column(
                children: [
                  Row(children: [Icon(Icons.check_circle, size: 16, color: Colors.green), SizedBox(width: 8), Text("Sınırsız kamu ve KPSS duyuru bildirimi", style: TextStyle(fontSize: 11, fontWeight: FontWeight.w600))]),
                  SizedBox(height: 6),
                  Row(children: [Icon(Icons.check_circle, size: 16, color: Colors.green), SizedBox(width: 8), Text("Özel web sayfası izleme (URL Watcher)", style: TextStyle(fontSize: 11, fontWeight: FontWeight.w600))]),
                  SizedBox(height: 6),
                  Row(children: [Icon(Icons.check_circle, size: 16, color: Colors.green), SizedBox(width: 8), Text("1 Öde, 2 Kişi Kullan (1 Arkadaşını Ücretsiz Ekle)", style: TextStyle(fontSize: 11, fontWeight: FontWeight.w600))]),
                ],
              ),
            ),
            const SizedBox(height: 16),
            // Seçenek 1: Sınırsız VIP Satın Al
            SizedBox(
              width: double.infinity,
              height: 46,
              child: ElevatedButton(
                style: ElevatedButton.styleFrom(
                  backgroundColor: const Color(0xFF0F172A),
                  shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
                ),
                onPressed: () {
                  Navigator.pop(ctx);
                  Navigator.push(
                    context,
                    MaterialPageRoute(
                      builder: (context) => FamilySubscriptionScreen(isVip: _effectiveVip),
                    ),
                  );
                },
                child: const Text("39.99 ₺ ile Sınırsız VIP Yap (+1 Arkadaş)", style: TextStyle(color: Colors.amber, fontWeight: FontWeight.bold, fontSize: 13)),
              ),
            ),
            const SizedBox(height: 8),
            // Seçenek 2: AdMob Ödüllü Reklam ile +2 Bildirim Hakkı Kazan
            SizedBox(
              width: double.infinity,
              height: 46,
              child: OutlinedButton.icon(
                style: OutlinedButton.styleFrom(
                  foregroundColor: const Color(0xFF1E3A8A),
                  side: const BorderSide(color: Color(0xFF2563EB), width: 1.5),
                  shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
                ),
                icon: const Icon(Icons.play_circle_fill, color: Colors.blueAccent, size: 20),
                label: const Text(
                  "🎬 Kısa Reklam İzle (+2 Bildirim Hakkı Kazan)",
                  style: TextStyle(fontWeight: FontWeight.bold, fontSize: 13),
                ),
                onPressed: () {
                  Navigator.pop(ctx);
                  AdService.instance.showRewardedAd(
                    onStarted: () {
                      ScaffoldMessenger.of(context).showSnackBar(
                        const SnackBar(
                          content: Text("🎬 Sponsorlu reklam yükleniyor ve oynatılıyor..."),
                          duration: Duration(seconds: 2),
                        ),
                      );
                    },
                    onRewardEarned: () async {
                      if (mounted) {
                        final newBonus = _bonusNotifications + 2;
                        await CacheService.saveBonusNotifications(newBonus);
                        setState(() {
                          _bonusNotifications = newBonus;
                        });
                        ScaffoldMessenger.of(context).showSnackBar(
                          SnackBar(
                            backgroundColor: Colors.green.shade700,
                            content: Text("🎉 Video tamamlandı! +2 Bildirim Alma Hakkı tanımlandı (Yeni Limit: $_totalAllowedNotifications bildirim)."),
                          ),
                        );
                      }
                    },
                    onFailure: (errorMessage) {
                      if (mounted) {
                        ScaffoldMessenger.of(context).showSnackBar(
                          SnackBar(
                            backgroundColor: AppTheme.urgentRed,
                            content: Text(errorMessage),
                          ),
                        );
                      }
                    },
                  );
                },
              ),
            ),
          ],
        ),
      ),
    );
  }

  void _toggleChannelAlarm(ChannelAlarm channel) {
    setState(() {
      channel.isAlarmActive = !channel.isAlarmActive;
    });

    final activeAlarms = _channels.where((c) => c.isAlarmActive).map((c) => c.id).toList();
    CacheService.saveActiveAlarms(activeAlarms);
    FirebaseSyncService.syncAlarms(activeAlarms);

    if (channel.isAlarmActive) {
      NotificationService.subscribeToChannel("topic_${channel.id}");
    } else {
      NotificationService.unsubscribeFromChannel("topic_${channel.id}");
    }

    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(channel.isAlarmActive
            ? "🔔 ${channel.title} radara eklendi! Firebase ve telefona kaydedildi."
            : "${channel.title} takibi kapatıldı."),
      ),
    );
  }


  @override
  Widget build(BuildContext context) {
    final filteredChannels = _filteredChannels;
    return Scaffold(
      backgroundColor: const Color(0xFF091122),
      appBar: AppBar(
        backgroundColor: const Color(0xFF0F172A),
        elevation: 0,
        iconTheme: const IconThemeData(color: Colors.white),
        titleTextStyle: const TextStyle(color: Colors.white, fontSize: 17, fontWeight: FontWeight.w900),
        title: Row(
          children: [
            ClipRRect(
              borderRadius: BorderRadius.circular(8),
              child: Image.asset(
                'assets/images/logo.png',
                width: 26,
                height: 26,
                fit: BoxFit.cover,
                errorBuilder: (_, __, ___) => const Icon(Icons.radar, color: AppTheme.primaryBlue, size: 22),
              ),
            ),
            const SizedBox(width: 8),
            const Text("KamuRadar", style: TextStyle(fontWeight: FontWeight.w900, fontSize: 17)),
            if (_isOfflineMode)
              const Padding(
                padding: EdgeInsets.only(left: 6),
                child: Icon(Icons.cloud_off, size: 15, color: Colors.amber),
              ),
            if (_isLoadingLive)
              const Padding(
                padding: EdgeInsets.only(left: 6),
                child: SizedBox(width: 12, height: 12, child: CircularProgressIndicator(strokeWidth: 2)),
              ),
          ],
        ),
        actions: [
          StreamBuilder<User?>(
            stream: AuthService.authStateChanges,
            builder: (context, snapshot) {
              final user = snapshot.data;
              if (user != null) {
                return Padding(
                  padding: const EdgeInsets.only(right: 8.0),
                  child: InkWell(
                    onTap: () => _showUserMenu(user),
                    child: CircleAvatar(
                      radius: 14,
                      backgroundColor: Colors.blue.shade100,
                      backgroundImage: user.photoURL != null ? NetworkImage(user.photoURL!) : null,
                      child: user.photoURL == null
                          ? Text(user.displayName?.substring(0, 1).toUpperCase() ?? "U",
                              style: const TextStyle(fontSize: 12, fontWeight: FontWeight.bold, color: Colors.blue))
                          : null,
                    ),
                  ),
                );
              } else {
                return IconButton(
                  icon: const Icon(Icons.account_circle_outlined, color: AppTheme.primaryBlue),
                  tooltip: "Google ile Giriş Yap",
                  onPressed: _loginWithGoogle,
                );
              }
            },
          ),
          Padding(
            padding: const EdgeInsets.only(right: 6.0),
            child: ActionChip(
              avatar: Icon(Icons.notifications_active, size: 13, color: _isUserVip ? Colors.amber.shade900 : AppTheme.primaryBlue),
              label: Text(
                _isUserVip ? "VIP Sınırsız Bildirim" : "$_remainingNotifications Bildirim Hakkı",
                style: TextStyle(fontSize: 11, fontWeight: FontWeight.bold, color: _isUserVip ? Colors.amber.shade900 : Colors.grey.shade800),
              ),
              backgroundColor: _isUserVip ? Colors.amber.shade100 : Colors.grey.shade200,
              onPressed: _showNotificationQuotaPopUp,
            ),
          ),
          IconButton(
            icon: const Icon(Icons.tune, color: AppTheme.primaryBlue, size: 20),
            tooltip: "Profil & Ayarlar",
            onPressed: () {
              Navigator.push(
                context,
                MaterialPageRoute(
                  builder: (context) => ProfileSettingsScreen(
                    isVip: _isUserVip,
                    onUpgradeVip: () => setState(() => _isUserVip = true),
                  ),
                ),
              );
            },
          ),
          const SizedBox(width: 4),
        ],

      ),
      body: SingleChildScrollView(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            // Canlı Sayaç & Bilgi Şeridi
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
              color: const Color(0xFF0F172A),
              child: Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  const Text("Gündüz Periyodik Tarama (10:00 - 22:00):", style: TextStyle(color: Colors.white70, fontSize: 11)),
                  Text(
                    _isUserVip ? "VIP Sınırsız Bildirim (2 Saatte Bir)" : "Kalan Bildirim: $_remainingNotifications / $_totalAllowedNotifications Hak",
                    style: const TextStyle(color: Colors.amber, fontWeight: FontWeight.bold, fontSize: 11),
                  ),
                ],
              ),
            ),

            // 🔍 Canlı Arama Çubuğu (İlan, Kurum, Şehir, Unvan Arama)
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 12, 16, 4),
              child: Container(
                decoration: BoxDecoration(
                  color: const Color(0xFF131E33),
                  borderRadius: BorderRadius.circular(14),
                  border: Border.all(
                    color: _searchQuery.isNotEmpty ? const Color(0xFF38BDF8) : const Color(0xFF1E2D4A),
                    width: _searchQuery.isNotEmpty ? 1.5 : 1.0,
                  ),
                ),
                child: TextField(
                  controller: _searchController,
                  style: const TextStyle(color: Colors.white, fontSize: 13),
                  decoration: InputDecoration(
                    hintText: "İlan, kurum, unvan veya şehir ara... (Örn: Polis, Hemşire, İstanbul)",
                    hintStyle: const TextStyle(color: Color(0xFF64748B), fontSize: 12),
                    prefixIcon: const Icon(Icons.search, color: Color(0xFF38BDF8), size: 20),
                    suffixIcon: _searchQuery.isNotEmpty
                        ? IconButton(
                            icon: const Icon(Icons.close, color: Colors.white70, size: 18),
                            onPressed: () {
                              _searchController.clear();
                              setState(() => _searchQuery = "");
                            },
                          )
                        : null,
                    border: InputBorder.none,
                    contentPadding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
                  ),
                  onChanged: (val) {
                    setState(() {
                      _searchQuery = val;
                    });
                  },
                ),
              ),
            ),

            // 🎯 Akıllı KPSS Puanı ve Uygun Kadro Eşleşme Banner'ı
            _buildKpssMatcherBanner(),

            // Bilgi Kutusu
            Padding(
              padding: const EdgeInsets.all(16.0),
              child: Container(
                padding: const EdgeInsets.all(12),
                decoration: BoxDecoration(
                  color: const Color(0xFF131E33),
                  borderRadius: BorderRadius.circular(16),
                  border: Border.all(color: const Color(0xFF1E2D4A)),
                ),
                child: const Row(
                  children: [
                    Icon(Icons.notifications_active, color: AppTheme.primaryBlue, size: 20),
                    SizedBox(width: 10),
                    Expanded(
                      child: Text(
                        "İlan okumakla vakit kaybetmeyin. İlgilendiğiniz alımların zilini açık bırakın; yeni ilan açıldığında gündüz periyotlarında (10:00, 12:00, 14:00, 16:00, 18:00, 20:00, 22:00) telefonunuza anında bildirim gelsin!",
                        style: TextStyle(fontSize: 11, color: Color(0xFF93C5FD), height: 1.3),
                      ),
                    ),
                  ],
                ),
              ),
            ),

            // Sektör Seçici: Kamu İlanları / Normal (Özel Sektör) / Tümü
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 0, 16, 10),
              child: Container(
                padding: const EdgeInsets.all(4),
                decoration: BoxDecoration(
                  color: const Color(0xFF0F172A),
                  borderRadius: BorderRadius.circular(16),
                  border: Border.all(color: const Color(0xFF1E2D4A)),
                ),
                child: Row(
                  children: [
                    _buildSectorTab("Tümü", "🌐 Tümü (${_channels.length})"),
                    _buildSectorTab("Kamu", "🏛️ Kamu ($_kamuCount)"),
                    _buildSectorTab("Normal", "🏢 Normal ($_normalCount)"),
                  ],
                ),
              ),
            ),

            // 3 Ana Sekme (İlanlar, Sınav Takvimi, Sonuç & Mülakat)
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 16),
              child: Container(
                padding: const EdgeInsets.all(4),
                decoration: BoxDecoration(
                  color: const Color(0xFF131E33),
                  borderRadius: BorderRadius.circular(14),
                  border: Border.all(color: const Color(0xFF1E2D4A)),
                ),
                child: Row(
                  children: [
                    _buildMainTab(0, "İlanlar", Icons.campaign_rounded, _ilanCount),
                    _buildMainTab(1, "Sınav Takvimi", Icons.event_note_rounded, _sinavCount),
                    _buildMainTab(2, "Sonuç & Mülakat", Icons.fact_check_rounded, _sonucMulakatCount),
                  ],
                ),
              ),
            ),
            const SizedBox(height: 8),

            // Kategori Çipleri (Yatay Kaydırılabilir) + Filtre Butonu
            SizedBox(
              height: 38,
              child: Row(
                children: [
                  const SizedBox(width: 16),
                  InkWell(
                    onTap: _showFilterModal,
                    borderRadius: BorderRadius.circular(10),
                    child: Container(
                      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                      decoration: BoxDecoration(
                        color: (_activeFilterCount > 0)
                            ? Colors.amber.withValues(alpha: 0.25)
                            : const Color(0xFF131E33),
                        borderRadius: BorderRadius.circular(10),
                        border: Border.all(
                          color: (_activeFilterCount > 0)
                              ? Colors.amber
                              : const Color(0xFF1E2D4A),
                        ),
                      ),
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Icon(
                            Icons.tune,
                            size: 14,
                            color: (_activeFilterCount > 0)
                                ? Colors.amber
                                : Colors.white70,
                          ),
                          const SizedBox(width: 4),
                          Text(
                            _activeFilterCount > 0 ? "Filtre ($_activeFilterCount)" : "Filtre",
                            style: TextStyle(
                              fontSize: 11,
                              fontWeight: FontWeight.bold,
                              color: (_activeFilterCount > 0)
                                  ? Colors.amber
                                  : Colors.white70,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: ListView.separated(
                      scrollDirection: Axis.horizontal,
                      padding: const EdgeInsets.only(right: 16),
                      itemCount: kAllCategories.length,
                      separatorBuilder: (_, __) => const SizedBox(width: 6),
                      itemBuilder: (context, idx) {
                        final cat = kAllCategories[idx];
                        final isSel = _selectedCategory == cat;
                        return ChoiceChip(
                          label: Text(cat),
                          selected: isSel,
                          onSelected: (val) {
                            setState(() {
                              _selectedCategory = cat;
                            });
                          },
                          selectedColor: AppTheme.primaryBlue,
                          backgroundColor: const Color(0xFF131E33),
                          labelStyle: TextStyle(
                            color: isSel ? Colors.white : Colors.white70,
                            fontSize: 11,
                            fontWeight: isSel ? FontWeight.bold : FontWeight.normal,
                          ),
                          visualDensity: VisualDensity.compact,
                          shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(10),
                            side: BorderSide(
                              color: isSel ? AppTheme.primaryBlue : const Color(0xFF1E2D4A),
                            ),
                          ),
                          showCheckmark: false,
                        );
                      },
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 10),

            // Başvuru Durumuna Göre Hızlı Filtre Butonları (Açık, Yakında, Bitenler)
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 16),
              child: SingleChildScrollView(
                scrollDirection: Axis.horizontal,
                child: Row(
                  children: [
                    _buildStatusQuickChip("Tümü", "Tümü (${_channels.length})", AppTheme.primaryBlue),
                    const SizedBox(width: 6),
                    _buildNewestSortChip(),
                    const SizedBox(width: 6),
                    _buildStatusQuickChip("Açık", "🟢 Açık ($_openCount)", const Color(0xFF22C55E)),
                    const SizedBox(width: 6),
                    _buildStatusQuickChip("Yakında", "🔵 Yakında ($_upcomingCount)", const Color(0xFF3B82F6)),
                    const SizedBox(width: 6),
                    _buildStatusQuickChip("Kapalı", "⚪ Bitenler ($_closedCount)", const Color(0xFF64748B)),
                  ],
                ),
              ),
            ),
            const SizedBox(height: 12),

            // Liste Başlığı ve Sayaç
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 16),
              child: Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  Text(
                    _selectedTabIndex == 0
                        ? "Aktif Alım İlanları (${filteredChannels.length})"
                        : _selectedTabIndex == 1
                            ? "Sınav & Başvuru Takvimi (${filteredChannels.length})"
                            : "Sonuçlar & Mülakatlar (${filteredChannels.length})",
                    style: const TextStyle(fontSize: 13, fontWeight: FontWeight.bold, color: Colors.white),
                  ),
                  Text(
                    "$_activeCount Alarm Açık",
                    style: const TextStyle(fontSize: 11, fontWeight: FontWeight.bold, color: AppTheme.primaryBlue),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 8),

            // Paywall Hatırlatma Şeridi (İlk 4 ilan ücretsiz)
            if (!_effectiveVip && filteredChannels.length > 4)
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 0, 16, 10),
                child: Container(
                  padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
                  decoration: BoxDecoration(
                    gradient: const LinearGradient(
                      colors: [Color(0xFF1E293B), Color(0xFF0F172A)],
                    ),
                    borderRadius: BorderRadius.circular(14),
                    border: Border.all(color: Colors.amber.withValues(alpha: 0.35)),
                  ),
                  child: Row(
                    children: [
                      Container(
                        padding: const EdgeInsets.all(7),
                        decoration: BoxDecoration(
                          color: Colors.amber.withValues(alpha: 0.15),
                          shape: BoxShape.circle,
                        ),
                        child: const Icon(Icons.workspace_premium, color: Colors.amber, size: 20),
                      ),
                      const SizedBox(width: 10),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            const Text(
                              "👑 İlk 4 İlan Ücretsizdir",
                              style: TextStyle(color: Colors.amber, fontWeight: FontWeight.w900, fontSize: 12),
                            ),
                            const SizedBox(height: 1),
                            Text(
                              "Kalan ${filteredChannels.length - 4} ilanın detayları için VIP'e geçin.",
                              style: const TextStyle(color: Colors.white70, fontSize: 10),
                            ),
                          ],
                        ),
                      ),
                      InkWell(
                        onTap: _showPremiumUpgradePopUp,
                        child: Container(
                          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
                          decoration: BoxDecoration(
                            color: Colors.amber,
                            borderRadius: BorderRadius.circular(10),
                          ),
                          child: const Text(
                            "VIP'e Geç",
                            style: TextStyle(
                              color: Color(0xFF0F172A),
                              fontWeight: FontWeight.w900,
                              fontSize: 11,
                            ),
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ),

            // İlan Listesi (Filtrelenmiş & İlk 4 açık, 5+ kilitli)
            if (filteredChannels.isEmpty)
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 40),
                child: Center(
                  child: Column(
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      Container(
                        padding: const EdgeInsets.all(18),
                        decoration: BoxDecoration(
                          color: const Color(0xFF131E33),
                          shape: BoxShape.circle,
                          border: Border.all(color: const Color(0xFF1E2D4A)),
                        ),
                        child: const Icon(Icons.search_off_rounded, size: 42, color: Color(0xFF38BDF8)),
                      ),
                      const SizedBox(height: 16),
                      const Text(
                        "Kriterlere Uygun İlan Bulunamadı",
                        style: TextStyle(color: Colors.white, fontWeight: FontWeight.bold, fontSize: 15),
                        textAlign: TextAlign.center,
                      ),
                      const SizedBox(height: 8),
                      const Text(
                        "Seçtiğiniz filtreleri veya arama kelimesini sıfırlayarak tüm kamu ilanlarına anında dönebilirsiniz.",
                        style: TextStyle(color: Color(0xFF94A3B8), fontSize: 12),
                        textAlign: TextAlign.center,
                      ),
                      const SizedBox(height: 18),
                      ElevatedButton.icon(
                        style: ElevatedButton.styleFrom(
                          backgroundColor: const Color(0xFF2563EB),
                          foregroundColor: Colors.white,
                          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                          padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 12),
                        ),
                        icon: const Icon(Icons.refresh, size: 16),
                        label: const Text("Tüm Filtreleri Sıfırla", style: TextStyle(fontWeight: FontWeight.bold, fontSize: 13)),
                        onPressed: () {
                          setState(() {
                            _selectedSector = "Tümü";
                            _selectedCategory = "Tümü";
                            _selectedKpss = "Tümü";
                            _selectedEducation = "Tümü";
                            _selectedStatus = "Tümü";
                            _searchQuery = "";
                            _searchController.clear();
                          });
                        },
                      ),
                    ],
                  ),
                ),
              )
            else
              ListView.builder(
              shrinkWrap: true,
              physics: const NeverScrollableScrollPhysics(),
              padding: const EdgeInsets.symmetric(horizontal: 16),
              itemCount: filteredChannels.length,
              itemBuilder: (context, index) {
                final ch = filteredChannels[index];
                final isLocked = _isChannelLocked(ch);

                final cardBody = InkWell(
                  onTap: () {
                    AnnouncementDetailSheet.show(
                      context,
                      AnnouncementDetailData(
                        id: ch.id,
                        organization: ch.organization,
                        title: ch.title,
                        position: ch.position,
                        city: ch.city,
                        date: ch.date,
                        deadline: ch.deadline,
                        quota: ch.quota,
                        applicationPlace: ch.applicationPlace,
                        employmentType: ch.employmentType,
                        applicationType: ch.applicationType,
                        requirements: ch.requirements,
                        officialUrl: ch.officialUrl,
                        status: ch.status,
                        logoIcon: ch.logoIcon,
                        category: ch.category,
                        contentType: ch.contentType,
                        educationLevel: ch.educationLevel,
                        kpssStatus: ch.kpssStatus,
                        examDate: ch.examDate,
                        minKpssScore: ch.minKpssScore,
                        userKpssScore: _userKpssScore,
                        userKpssType: _userKpssType,
                        isVerified: ch.isVerified,
                        source: ch.source,
                        pdfProxyUrl: ch.pdfProxyUrl,
                      ),
                      isVip: _effectiveVip,
                    );
                  },
                  onLongPress: isLocked ? null : () => _shareOnWhatsApp(ch),
                  borderRadius: BorderRadius.circular(16),
                  child: Container(
                    padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
                    decoration: BoxDecoration(
                      color: const Color(0xFF131E33),
                      borderRadius: BorderRadius.circular(16),
                      border: Border.all(
                        color: ch.isAlarmActive ? const Color(0xFF22C55E).withValues(alpha: 0.6) : const Color(0xFF1E2D4A),
                        width: 1.2,
                      ),
                    ),
                    child: Row(
                      children: [
                        // Beyaz dairesel logo kapsülü
                        Container(
                          width: 48,
                          height: 48,
                          decoration: const BoxDecoration(
                            color: Colors.white,
                            shape: BoxShape.circle,
                          ),
                          child: Icon(
                            ch.logoIcon,
                            color: const Color(0xFFDC2626),
                            size: 26,
                          ),
                        ),
                        const SizedBox(width: 12),
                        // Kurum, Pozisyon ve Lokasyon/Tarih Bilgisi
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Row(
                                children: [
                                  Expanded(
                                    child: Text(
                                      ch.organization,
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                      style: const TextStyle(
                                        color: Colors.white70,
                                        fontSize: 11,
                                        fontWeight: FontWeight.w600,
                                      ),
                                    ),
                                  ),
                                  const SizedBox(width: 4),
                                  Container(
                                    padding: const EdgeInsets.symmetric(horizontal: 5, vertical: 1),
                                    decoration: BoxDecoration(
                                      color: const Color(0xFF1E293B),
                                      borderRadius: BorderRadius.circular(4),
                                    ),
                                    child: Text(
                                      ch.educationLevel,
                                      style: const TextStyle(color: Color(0xFF38BDF8), fontSize: 9, fontWeight: FontWeight.bold),
                                    ),
                                  ),
                                ],
                              ),
                              const SizedBox(height: 2),
                              Text(
                                ch.position,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: const TextStyle(
                                  color: Colors.white,
                                  fontSize: 14,
                                  fontWeight: FontWeight.w900,
                                ),
                              ),
                              const SizedBox(height: 4),
                              Row(
                                children: [
                                  const Icon(Icons.location_on, size: 11, color: Colors.white54),
                                  const SizedBox(width: 2),
                                  Flexible(
                                    child: Text(
                                      ch.city,
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                      style: const TextStyle(color: Colors.white54, fontSize: 11),
                                    ),
                                  ),
                                  const SizedBox(width: 8),
                                  const Icon(Icons.access_time, size: 11, color: Colors.white54),
                                  const SizedBox(width: 2),
                                  Text(
                                    ch.date,
                                    style: const TextStyle(color: Colors.white54, fontSize: 11),
                                  ),
                                  if (_userKpssScore <= 0) ...[
                                    const SizedBox(width: 8),
                                    Text(
                                      ch.kpssStatus,
                                      style: const TextStyle(color: Color(0xFFFBBF24), fontSize: 10, fontWeight: FontWeight.bold),
                                    ),
                                  ],
                                ],
                              ),
                              if (_userKpssScore > 0) ...[
                                const SizedBox(height: 4),
                                Row(
                                  children: [
                                    Container(
                                      padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                                      decoration: BoxDecoration(
                                        color: (ch.kpssStatus == "KPSS'siz" || ch.isEligibleForKpss(_userKpssScore, education: _userKpssEducation))
                                            ? const Color(0xFF22C55E).withValues(alpha: 0.25)
                                            : Colors.amber.withValues(alpha: 0.15),
                                        borderRadius: BorderRadius.circular(4),
                                        border: Border.all(
                                          color: (ch.kpssStatus == "KPSS'siz" || ch.isEligibleForKpss(_userKpssScore, education: _userKpssEducation))
                                              ? const Color(0xFF22C55E)
                                              : Colors.amber.withValues(alpha: 0.6),
                                          width: 0.8,
                                        ),
                                      ),
                                      child: Text(
                                        (ch.kpssStatus == "KPSS'siz")
                                            ? "🟢 KPSS Şartsız"
                                            : (ch.kpssStatus.contains("Kılavuz")
                                                ? "📄 Şartları PDF'te Gör"
                                                : (ch.isEligibleForKpss(_userKpssScore, education: _userKpssEducation)
                                                    ? "🎯 Puanın Yetiyor (${ch.minKpssScore}+)"
                                                    : "⚠️ Taban: ${ch.minKpssScore}")),
                                        style: TextStyle(
                                          color: (ch.kpssStatus == "KPSS'siz" || ch.isEligibleForKpss(_userKpssScore, education: _userKpssEducation))
                                              ? const Color(0xFF4ADE80)
                                              : Colors.amber,
                                          fontSize: 9.5,
                                          fontWeight: FontWeight.bold,
                                        ),
                                      ),
                                    ),
                                  ],
                                ),
                              ],
                            ],
                          ),
                        ),
                        const SizedBox(width: 8),
                        // Bildirim Açma Butonu
                        InkWell(
                          onTap: isLocked ? null : () => _toggleChannelAlarm(ch),
                          borderRadius: BorderRadius.circular(10),
                          child: Container(
                            padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 5),
                            decoration: BoxDecoration(
                              color: ch.isAlarmActive ? const Color(0xFF22C55E).withValues(alpha: 0.2) : const Color(0xFF1E2F4D),
                              borderRadius: BorderRadius.circular(10),
                              border: Border.all(
                                color: ch.isAlarmActive ? const Color(0xFF22C55E) : const Color(0xFFF59E0B).withValues(alpha: 0.6),
                                width: 1,
                              ),
                            ),
                            child: Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                Icon(
                                  ch.isAlarmActive ? Icons.notifications_active : Icons.notifications_none,
                                  color: ch.isAlarmActive ? const Color(0xFF22C55E) : const Color(0xFFF59E0B),
                                  size: 14,
                                ),
                                const SizedBox(width: 4),
                                Text(
                                  ch.isAlarmActive ? "Açık" : "Bildirim",
                                  style: TextStyle(
                                    color: ch.isAlarmActive ? const Color(0xFF22C55E) : const Color(0xFFF59E0B),
                                    fontWeight: FontWeight.bold,
                                    fontSize: 10,
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ),
                        const SizedBox(width: 4),
                        // Durum rozeti (Açık, Yakında, Sonuç, Kapalı) + Doğrulanmış rozeti
                        Column(
                          mainAxisSize: MainAxisSize.min,
                          crossAxisAlignment: CrossAxisAlignment.end,
                          children: [
                            Container(
                              padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 4),
                              decoration: BoxDecoration(
                                color: ch.statusColor,
                                borderRadius: BorderRadius.circular(6),
                              ),
                              child: Text(
                                ch.status,
                                style: const TextStyle(
                                  color: Colors.white,
                                  fontSize: 11,
                                  fontWeight: FontWeight.w900,
                                ),
                              ),
                            ),
                            if (ch.isVerified) ...[
                              const SizedBox(height: 3),
                              const Row(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  Icon(Icons.verified, size: 10, color: Color(0xFF4ADE80)),
                                  SizedBox(width: 2),
                                  Text(
                                    "Resmî",
                                    style: TextStyle(
                                      color: Color(0xFF4ADE80),
                                      fontSize: 9,
                                      fontWeight: FontWeight.bold,
                                    ),
                                  ),
                                ],
                              ),
                            ],
                          ],
                        ),
                        const SizedBox(width: 2),
                        const Icon(Icons.chevron_right, color: Colors.white54, size: 16),
                      ],
                    ),
                  ),
                );

                if (!isLocked) {
                  return Container(
                    margin: const EdgeInsets.only(bottom: 10),
                    child: cardBody,
                  );
                }

                // 👑 VIP Kilitli Kart (Taşma yapmayan, şık ve kompakt yatay tasarım)
                return Container(
                  margin: const EdgeInsets.only(bottom: 10),
                  child: ClipRRect(
                    borderRadius: BorderRadius.circular(16),
                    child: Stack(
                      children: [
                        // Buzlu arka plan
                        ImageFiltered(
                          imageFilter: ImageFilter.blur(sigmaX: 5.0, sigmaY: 5.0),
                          child: cardBody,
                        ),
                        // Şık, taşmayan VIP Kilit Kaplaması
                        Positioned.fill(
                          child: Material(
                            color: const Color(0xFF091122).withValues(alpha: 0.85),
                            child: InkWell(
                              onTap: () {
                                _showPremiumUpgradePopUp(targetChannel: ch);
                              },
                              child: Padding(
                                padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
                                child: Row(
                                  children: [
                                    Container(
                                      width: 40,
                                      height: 40,
                                      decoration: BoxDecoration(
                                        color: Colors.amber.withValues(alpha: 0.15),
                                        shape: BoxShape.circle,
                                        border: Border.all(color: Colors.amber.withValues(alpha: 0.4)),
                                      ),
                                      child: const Icon(Icons.lock_rounded, color: Colors.amber, size: 20),
                                    ),
                                    const SizedBox(width: 12),
                                    Expanded(
                                      child: Column(
                                        mainAxisAlignment: MainAxisAlignment.center,
                                        crossAxisAlignment: CrossAxisAlignment.start,
                                        children: [
                                          const Row(
                                            children: [
                                              Text(
                                                "🔒 VIP Kilitli İlan",
                                                style: TextStyle(
                                                  fontSize: 13,
                                                  fontWeight: FontWeight.w900,
                                                  color: Colors.white,
                                                ),
                                              ),
                                              SizedBox(width: 5),
                                              Text("👑", style: TextStyle(fontSize: 11)),
                                            ],
                                          ),
                                          const SizedBox(height: 2),
                                          Text(
                                            "${ch.organization} • ${ch.category}",
                                            maxLines: 1,
                                            overflow: TextOverflow.ellipsis,
                                            style: const TextStyle(
                                              fontSize: 11,
                                              color: Colors.amber,
                                              fontWeight: FontWeight.w600,
                                            ),
                                          ),
                                        ],
                                      ),
                                    ),
                                    const SizedBox(width: 8),
                                    Container(
                                      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 7),
                                      decoration: BoxDecoration(
                                        gradient: const LinearGradient(
                                          colors: [Colors.amber, Colors.orangeAccent],
                                        ),
                                        borderRadius: BorderRadius.circular(20),
                                        boxShadow: [
                                          BoxShadow(
                                            color: Colors.amber.withValues(alpha: 0.35),
                                            blurRadius: 6,
                                            offset: const Offset(0, 2),
                                          ),
                                        ],
                                      ),
                                      child: const Row(
                                        mainAxisSize: MainAxisSize.min,
                                        children: [
                                          Icon(Icons.workspace_premium, color: Color(0xFF0F172A), size: 14),
                                          SizedBox(width: 4),
                                          Text(
                                            "Kilidi Aç",
                                            style: TextStyle(
                                              color: Color(0xFF0F172A),
                                              fontWeight: FontWeight.w900,
                                              fontSize: 11,
                                            ),
                                          ),
                                        ],
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                );
              },
            ),
            const SizedBox(height: 30),
          ],
        ),
      ),
    );
  }
}