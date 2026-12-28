import 'package:flutter/material.dart';
import 'package:url_launcher/url_launcher.dart';
import 'package:share_plus/share_plus.dart';
import '../services/ad_service.dart';

class AnnouncementDetailData {
  final String id;
  final String organization;
  final String title;
  final String position;
  final String city;
  final String date; // Başvuru Başlangıç / Açılış Tarihi
  final String? deadline; // Son Başvuru / Kapanış Tarihi
  final String quota;
  final String employmentType;
  final String applicationPlace;
  final String applicationType;
  final List<String> requirements;
  final String officialUrl;
  final String status;
  final Color logoBgColor;
  final IconData logoIcon;
  final String? category;
  final String? contentType;
  final String? educationLevel;
  final String? kpssStatus;
  final String? examDate;
  final int? minKpssScore;
  final double? userKpssScore;
  final String? userKpssType;
  final bool isVerified;
  final String? source;
  final String? pdfProxyUrl;

  const AnnouncementDetailData({
    required this.id,
    required this.organization,
    required this.title,
    required this.position,
    this.city = "Tüm Türkiye",
    this.date = "15.10.2026",
    this.deadline,
    this.quota = "Belirtilmemiş",
    this.employmentType = "Sözleşmeli Personel",
    this.applicationPlace = "Resmî Portal",
    this.applicationType = "Online Başvuru",
    this.requirements = const [
      "Türkiye Cumhuriyeti vatandaşı olmak.",
      "Kamu haklarından mahrum bulunmamak.",
      "Sağlık açısından görevini yapmasına engel bir durumu olmamak.",
      "KPSS'den ilgili puan türünden taban puanı almış olmak.",
    ],
    required this.officialUrl,
    this.status = "Açık",
    this.logoBgColor = Colors.white,
    this.logoIcon = Icons.account_balance,
    this.category,
    this.contentType,
    this.educationLevel,
    this.kpssStatus,
    this.examDate,
    this.minKpssScore,
    this.userKpssScore,
    this.userKpssType,
    this.isVerified = false,
    this.source,
    this.pdfProxyUrl,
  });
}

class AnnouncementDetailSheet extends StatefulWidget {
  final AnnouncementDetailData item;
  final bool isVip;

  const AnnouncementDetailSheet({
    Key? key,
    required this.item,
    this.isVip = false,
  }) : super(key: key);

  static void show(BuildContext context, AnnouncementDetailData item, {bool isVip = false}) {
    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (ctx) => AnnouncementDetailSheet(item: item, isVip: isVip),
    );
  }

  @override
  State<AnnouncementDetailSheet> createState() => _AnnouncementDetailSheetState();
}

class _AnnouncementDetailSheetState extends State<AnnouncementDetailSheet> {
  bool _isFavorite = false;
  bool _isAlarmActive = true;

  void _toggleAlarm() {
    setState(() {
      _isAlarmActive = !_isAlarmActive;
    });
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(_isAlarmActive
            ? "🔔 ${widget.item.position} için bildirim alarmı açıldı! Saat 12:00'de bildirim iletilecektir."
            : "🔕 ${widget.item.position} takibi kapatıldı."),
      ),
    );
  }

  String _sanitizeUrl(String url) {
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

  Future<void> _handleApply({String? overrideUrl}) async {
    void openUrl() async {
      final rawTarget = (overrideUrl != null && overrideUrl.isNotEmpty)
          ? overrideUrl
          : widget.item.officialUrl;
      final safeUrl = _sanitizeUrl(rawTarget);
      final uri = Uri.parse(safeUrl);
      try {
        await launchUrl(uri, mode: LaunchMode.externalApplication);
      } catch (_) {
        if (mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(content: Text("Yönlendiriliyor: $safeUrl")),
          );
        }
      }
    }

    // VIP kullanıcılar reklamsız doğrudan resmî ilana / PDF'e gider!
    if (widget.isVip) {
      openUrl();
      return;
    }

    AdService.instance.showInterstitialAd(
      onComplete: openUrl,
    );
  }

  Color get _statusColor {
    switch (widget.item.status) {
      case "Açık":
        return const Color(0xFF22C55E); // Yeşil
      case "Yakında":
        return const Color(0xFF3B82F6); // Mavi
      case "Sonuç":
        return const Color(0xFFEF4444); // Kırmızı
      case "Kapalı":
      default:
        return const Color(0xFF64748B); // Gri
    }
  }

  Widget _buildBadge(String text, Color color) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.15),
        borderRadius: BorderRadius.circular(6),
        border: Border.all(color: color.withValues(alpha: 0.5), width: 1),
      ),
      child: Text(
        text,
        style: TextStyle(
          color: color,
          fontSize: 10,
          fontWeight: FontWeight.bold,
        ),
      ),
    );
  }

  Future<void> _shareOnWhatsApp() async {
    final item = widget.item;
    final shareText = "📢 ${item.organization} - ${item.position}!\n\n"
        "👥 Kadro Sayısı: ${item.quota}\n"
        "📅 Son Başvuru: ${item.date}\n"
        "🏛️ Başvuru Yeri: ${item.applicationPlace}\n\n"
        "🔗 Resmî Başvuru Adresi:\n${item.officialUrl}\n\n"
        "🔔 Tüm kamu alımlarını ve KPSS takvimini anında takip etmek için KamuRadar'ı indir:\n"
        "https://play.google.com/store/apps/details?id=com.kamuradar.app";

    final whatsappUrl = "whatsapp://send?text=${Uri.encodeComponent(shareText)}";
    final uri = Uri.parse(whatsappUrl);
    try {
      if (await canLaunchUrl(uri)) {
        await launchUrl(uri, mode: LaunchMode.externalApplication);
      } else {
        await Share.share(shareText, subject: item.position);
      }
    } catch (_) {
      await Share.share(shareText, subject: item.position);
    }
  }

  void _toggleFavorite() {
    setState(() {
      _isFavorite = !_isFavorite;
    });
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(_isFavorite
            ? "🔖 ${widget.item.position} favorilere eklendi!"
            : "Favorilerden çıkarıldı."),
        duration: const Duration(seconds: 2),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final item = widget.item;

    return DraggableScrollableSheet(
      initialChildSize: 0.92,
      minChildSize: 0.5,
      maxChildSize: 0.96,
      builder: (context, scrollController) {
        return Container(
          decoration: const BoxDecoration(
            color: Color(0xFF091122), // Koyu modern arka plan
            borderRadius: BorderRadius.vertical(top: Radius.circular(28)),
          ),
          child: Column(
            children: [
              // Tutamaç çizgisi
              Container(
                margin: const EdgeInsets.only(top: 10, bottom: 6),
                width: 42,
                height: 4,
                decoration: BoxDecoration(
                  color: Colors.white24,
                  borderRadius: BorderRadius.circular(2),
                ),
              ),

              // Kapat butonu ve üst bar
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 16.0, vertical: 4.0),
                child: Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    IconButton(
                      icon: const Icon(Icons.close, color: Colors.white70),
                      onPressed: () => Navigator.pop(context),
                    ),
                    const Text(
                      "İlan Detayı",
                      style: TextStyle(
                        color: Colors.white70,
                        fontSize: 14,
                        fontWeight: FontWeight.bold,
                      ),
                    ),
                    IconButton(
                      icon: Icon(
                        _isFavorite ? Icons.bookmark : Icons.bookmark_border,
                        color: _isFavorite ? const Color(0xFF38BDF8) : Colors.white70,
                      ),
                      onPressed: _toggleFavorite,
                    ),
                  ],
                ),
              ),

              // Kaydırılabilir İçerik
              Expanded(
                child: ListView(
                  controller: scrollController,
                  padding: const EdgeInsets.fromLTRB(16, 4, 16, 20),
                  children: [
                    // 1. Üst Başlık & Logo Kartı
                    Container(
                      padding: const EdgeInsets.all(14),
                      decoration: BoxDecoration(
                        color: const Color(0xFF131E33),
                        borderRadius: BorderRadius.circular(18),
                        border: Border.all(color: const Color(0xFF1F2E4D)),
                      ),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Row(
                            crossAxisAlignment: CrossAxisAlignment.center,
                            children: [
                              // Beyaz dairesel logo kapsülü
                              Container(
                                width: 52,
                                height: 52,
                                decoration: const BoxDecoration(
                                  color: Colors.white,
                                  shape: BoxShape.circle,
                                ),
                                child: Icon(
                                  item.logoIcon,
                                  color: const Color(0xFFDC2626), // Kırmızı resmî amblem tonu
                                  size: 28,
                                ),
                              ),
                              const SizedBox(width: 14),
                              Expanded(
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Text(
                                      item.organization,
                                      style: const TextStyle(
                                        color: Colors.white70,
                                        fontSize: 12,
                                        fontWeight: FontWeight.w600,
                                      ),
                                    ),
                                    const SizedBox(height: 2),
                                    Text(
                                      item.position,
                                      style: const TextStyle(
                                        color: Colors.white,
                                        fontSize: 17,
                                        fontWeight: FontWeight.w900,
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                              // Durum rozeti (Açık, Yakında, Sonuç, Kapalı)
                              Container(
                                padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                                decoration: BoxDecoration(
                                  color: _statusColor,
                                  borderRadius: BorderRadius.circular(8),
                                ),
                                child: Text(
                                  item.status,
                                  style: const TextStyle(
                                    color: Colors.white,
                                    fontWeight: FontWeight.w900,
                                    fontSize: 11,
                                  ),
                                ),
                              ),
                            ],
                          ),
                          if (item.category != null || item.educationLevel != null || item.kpssStatus != null || item.examDate != null)
                            Padding(
                              padding: const EdgeInsets.only(top: 10),
                              child: Wrap(
                                spacing: 6,
                                runSpacing: 6,
                                children: [
                                  if (item.category != null)
                                    _buildBadge(item.category!, const Color(0xFF38BDF8)),
                                  if (item.contentType != null)
                                    _buildBadge(item.contentType!, const Color(0xFFA78BFA)),
                                  if (item.educationLevel != null)
                                    _buildBadge("🎓 ${item.educationLevel}", const Color(0xFF34D399)),
                                  if (item.kpssStatus != null)
                                    _buildBadge("📋 ${item.kpssStatus}", const Color(0xFFFBBF24)),
                                  if (item.examDate != null)
                                    _buildBadge("🗓️ Sınav: ${item.examDate}", const Color(0xFFF472B6)),
                                ],
                              ),
                            ),
                        ],
                      ),
                    ),

                    const SizedBox(height: 12),

                    // 2. 3'lü İstatistik Şeridi (Kadro Sayısı | Son Başvuru | Başvuru Yeri)
                    Container(
                      padding: const EdgeInsets.symmetric(vertical: 14, horizontal: 10),
                      decoration: BoxDecoration(
                        color: const Color(0xFF131E33),
                        borderRadius: BorderRadius.circular(18),
                        border: Border.all(color: const Color(0xFF1F2E4D)),
                      ),
                      child: Row(
                        children: [
                          // Kadro Sayısı
                          Expanded(
                            child: Column(
                              children: [
                                const Icon(Icons.people_outline, color: Color(0xFF60A5FA), size: 20),
                                const SizedBox(height: 4),
                                const Text(
                                  "Kadro Sayısı",
                                  style: TextStyle(color: Colors.white60, fontSize: 10, fontWeight: FontWeight.w600),
                                ),
                                const SizedBox(height: 2),
                                Text(
                                  item.quota,
                                  textAlign: TextAlign.center,
                                  style: const TextStyle(color: Colors.white, fontSize: 14, fontWeight: FontWeight.w900),
                                ),
                              ],
                            ),
                          ),
                          Container(width: 1, height: 36, color: const Color(0xFF1F2E4D)),
                          // Son Başvuru
                          Expanded(
                            child: Column(
                              children: [
                                const Icon(Icons.calendar_month_outlined, color: Color(0xFFEF4444), size: 20),
                                const SizedBox(height: 4),
                                const Text(
                                  "Son Başvuru",
                                  style: TextStyle(color: Colors.white60, fontSize: 10, fontWeight: FontWeight.w600),
                                ),
                                const SizedBox(height: 2),
                                Text(
                                  item.deadline ?? item.date,
                                  textAlign: TextAlign.center,
                                  style: const TextStyle(color: Color(0xFFFCA5A5), fontSize: 13, fontWeight: FontWeight.w900),
                                ),
                              ],
                            ),
                          ),
                          Container(width: 1, height: 36, color: const Color(0xFF1F2E4D)),
                          // Başvuru Yeri
                          Expanded(
                            child: Column(
                              children: [
                                const Icon(Icons.language, color: Color(0xFF60A5FA), size: 20),
                                const SizedBox(height: 4),
                                const Text(
                                  "Başvuru Yeri",
                                  style: TextStyle(color: Colors.white60, fontSize: 10, fontWeight: FontWeight.w600),
                                ),
                                const SizedBox(height: 2),
                                Text(
                                  item.applicationPlace,
                                  textAlign: TextAlign.center,
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: const TextStyle(color: Colors.white, fontSize: 13, fontWeight: FontWeight.w900),
                                ),
                              ],
                            ),
                          ),
                        ],
                      ),
                    ),

                    const SizedBox(height: 12),

                    // 🎯 KPSS Puanı ve Uygunluk Analizi
                    _buildKpssEligibilityCard(),

                    // 2.5 Başvuru Takvimi & Açılış - Kapanış Tarihi Kartı
                    Container(
                      padding: const EdgeInsets.all(16),
                      decoration: BoxDecoration(
                        color: const Color(0xFF0F172A),
                        borderRadius: BorderRadius.circular(18),
                        border: Border.all(color: const Color(0xFF1E293B)),
                      ),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          const Row(
                            children: [
                              Icon(Icons.date_range, color: Color(0xFF38BDF8), size: 18),
                              SizedBox(width: 8),
                              Text(
                                "Başvuru Takvimi & Tarihler",
                                style: TextStyle(color: Colors.white, fontSize: 13, fontWeight: FontWeight.w900),
                              ),
                            ],
                          ),
                          const SizedBox(height: 12),
                          Row(
                            children: [
                              // Açılış Tarihi
                              Expanded(
                                child: Container(
                                  padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
                                  decoration: BoxDecoration(
                                    color: const Color(0xFF131E33),
                                    borderRadius: BorderRadius.circular(12),
                                    border: Border.all(color: const Color(0xFF22C55E).withValues(alpha: 0.3)),
                                  ),
                                  child: Column(
                                    crossAxisAlignment: CrossAxisAlignment.start,
                                    children: [
                                      const Row(
                                        children: [
                                          Icon(Icons.play_circle_fill, color: Color(0xFF22C55E), size: 14),
                                          SizedBox(width: 6),
                                          Text(
                                            "Başvuru Açılış",
                                            style: TextStyle(color: Color(0xFF86EFAC), fontSize: 10, fontWeight: FontWeight.w600),
                                          ),
                                        ],
                                      ),
                                      const SizedBox(height: 4),
                                      Text(
                                        item.date,
                                        style: const TextStyle(color: Colors.white, fontSize: 14, fontWeight: FontWeight.w900),
                                      ),
                                    ],
                                  ),
                                ),
                              ),
                              const SizedBox(width: 10),
                              // Kapanış Tarihi
                              Expanded(
                                child: Container(
                                  padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
                                  decoration: BoxDecoration(
                                    color: const Color(0xFF131E33),
                                    borderRadius: BorderRadius.circular(12),
                                    border: Border.all(color: const Color(0xFFEF4444).withValues(alpha: 0.3)),
                                  ),
                                  child: Column(
                                    crossAxisAlignment: CrossAxisAlignment.start,
                                    children: [
                                      const Row(
                                        children: [
                                          Icon(Icons.timer, color: Color(0xFFEF4444), size: 14),
                                          SizedBox(width: 6),
                                          Text(
                                            "Son Başvuru (Kapanış)",
                                            style: TextStyle(color: Color(0xFFFCA5A5), fontSize: 10, fontWeight: FontWeight.w600),
                                          ),
                                        ],
                                      ),
                                      const SizedBox(height: 4),
                                      Text(
                                        item.deadline ?? item.date,
                                        style: const TextStyle(color: Colors.white, fontSize: 14, fontWeight: FontWeight.w900),
                                      ),
                                    ],
                                  ),
                                ),
                              ),
                            ],
                          ),
                        ],
                      ),
                    ),

                    const SizedBox(height: 12),

                    // 3. Kurum Bilgileri Kartı
                    Container(
                      padding: const EdgeInsets.all(16),
                      decoration: BoxDecoration(
                        color: const Color(0xFF131E33),
                        borderRadius: BorderRadius.circular(18),
                        border: Border.all(color: const Color(0xFF1F2E4D)),
                      ),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          const Text(
                            "Kurum Bilgileri",
                            style: TextStyle(color: Colors.white, fontSize: 14, fontWeight: FontWeight.w900),
                          ),
                          const SizedBox(height: 12),
                          _buildInfoRow("Kurum Adı", item.organization),
                          _buildInfoRow("İlan Türü", item.employmentType),
                          _buildInfoRow("Pozisyon", item.position),
                          _buildInfoRow("Şehir", item.city),
                          _buildInfoRow("Başvuru Şekli", item.applicationType),
                        ],
                      ),
                    ),

                    const SizedBox(height: 12),

                    // 4. Genel Şartlar Kartı
                    Container(
                      padding: const EdgeInsets.all(16),
                      decoration: BoxDecoration(
                        color: const Color(0xFF131E33),
                        borderRadius: BorderRadius.circular(18),
                        border: Border.all(color: const Color(0xFF1F2E4D)),
                      ),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          const Text(
                            "Genel Şartlar",
                            style: TextStyle(color: Colors.white, fontSize: 14, fontWeight: FontWeight.w900),
                          ),
                          const SizedBox(height: 10),
                          ...item.requirements.map(
                            (req) => Padding(
                              padding: const EdgeInsets.only(bottom: 6.0),
                              child: Row(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  const Text("• ", style: TextStyle(color: Color(0xFF60A5FA), fontSize: 14, fontWeight: FontWeight.bold)),
                                  Expanded(
                                    child: Text(
                                      req,
                                      style: const TextStyle(color: Colors.white70, fontSize: 12, height: 1.4),
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),

                    const SizedBox(height: 12),

                    // Resmî Kaynak & Sorumluluk Reddi Kutusu
                    Container(
                      padding: const EdgeInsets.all(12),
                      decoration: BoxDecoration(
                        color: const Color(0xFF0F172A),
                        borderRadius: BorderRadius.circular(14),
                        border: Border.all(color: const Color(0xFF334155)),
                      ),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Row(
                            children: [
                              Icon(
                                item.isVerified ? Icons.verified : Icons.verified_outlined,
                                color: item.isVerified ? const Color(0xFF22C55E) : const Color(0xFF38BDF8),
                                size: 16,
                              ),
                              const SizedBox(width: 6),
                              Expanded(
                                child: Text(
                                  item.isVerified
                                      ? "Doğrulanmış Resmî Kaynak (${item.source == 'kamuilan_sbb' ? 'T.C. Kamu İlan Portalı' : item.source == 'osym_live' ? 'ÖSYM' : 'Resmî Gazete'})"
                                      : "Resmî Bilgi Kaynağı",
                                  style: TextStyle(
                                    color: item.isVerified ? const Color(0xFF4ADE80) : const Color(0xFF38BDF8),
                                    fontSize: 12,
                                    fontWeight: FontWeight.bold,
                                  ),
                                ),
                              ),
                            ],
                          ),
                          const SizedBox(height: 6),
                          InkWell(
                            onTap: _handleApply,
                            child: Text(
                              _sanitizeUrl(item.officialUrl),
                              style: const TextStyle(
                                color: Color(0xFF60A5FA),
                                fontSize: 11,
                                decoration: TextDecoration.underline,
                              ),
                            ),
                          ),
                          if (item.pdfProxyUrl != null && item.pdfProxyUrl!.isNotEmpty) ...[
                            const SizedBox(height: 10),
                            SizedBox(
                              width: double.infinity,
                              child: OutlinedButton.icon(
                                style: OutlinedButton.styleFrom(
                                  foregroundColor: const Color(0xFF4ADE80),
                                  side: const BorderSide(color: Color(0xFF22C55E)),
                                  shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
                                  padding: const EdgeInsets.symmetric(vertical: 10),
                                ),
                                icon: const Icon(Icons.picture_as_pdf, size: 18),
                                label: const Text(
                                  "Resmî İlan PDF Belgesini Aç",
                                  style: TextStyle(fontSize: 12, fontWeight: FontWeight.bold),
                                ),
                                onPressed: () => _handleApply(overrideUrl: item.pdfProxyUrl),
                              ),
                            ),
                          ],
                          const SizedBox(height: 6),
                          const Text(
                            "KamuRadar bağımsız bir takip platformudur; herhangi bir devlet kurumunu temsil etmez. Başvurular doğrudan ilgili kurumun resmî web adresi üzerinden yapılır.",
                            style: TextStyle(color: Color(0xFF94A3B8), fontSize: 10, height: 1.3),
                          ),
                        ],
                      ),
                    ),

                    const SizedBox(height: 20),

                    // 5. Eylem Butonları
                    // 🔔 [Bildirim Alarmı Aç / Kapat]
                    SizedBox(
                      width: double.infinity,
                      height: 48,
                      child: ElevatedButton.icon(
                        style: ElevatedButton.styleFrom(
                          backgroundColor: _isAlarmActive
                              ? const Color(0xFF22C55E).withValues(alpha: 0.2)
                              : const Color(0xFF0F244A),
                          side: BorderSide(
                            color: _isAlarmActive
                                ? const Color(0xFF22C55E)
                                : const Color(0xFFF59E0B),
                            width: 1.2,
                          ),
                          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
                          elevation: 0,
                        ),
                        icon: Icon(
                          _isAlarmActive ? Icons.notifications_active : Icons.notifications_none,
                          color: _isAlarmActive ? const Color(0xFF22C55E) : const Color(0xFFF59E0B),
                          size: 20,
                        ),
                        label: Text(
                          _isAlarmActive ? "Bildirim Alarmı Açık (Tıkla ve Kapat)" : "Bu İlanın Bildirim Alarmını Aç",
                          style: TextStyle(
                            color: _isAlarmActive ? const Color(0xFF22C55E) : const Color(0xFFF59E0B),
                            fontSize: 13,
                            fontWeight: FontWeight.w900,
                          ),
                        ),
                        onPressed: _toggleAlarm,
                      ),
                    ),

                    const SizedBox(height: 10),

                    // 🔵 [✉️ Başvuru Yap]
                    SizedBox(
                      width: double.infinity,
                      height: 50,
                      child: ElevatedButton(
                        style: ElevatedButton.styleFrom(
                          backgroundColor: const Color(0xFF1E88E5), // Canlı mavi
                          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
                          elevation: 3,
                        ),
                        onPressed: _handleApply,
                        child: const Row(
                          mainAxisAlignment: MainAxisAlignment.center,
                          children: [
                            Icon(Icons.mail_outline, color: Colors.white, size: 20),
                            SizedBox(width: 8),
                            Text(
                              "Başvuru Yap",
                              style: TextStyle(color: Colors.white, fontSize: 15, fontWeight: FontWeight.w900),
                            ),
                          ],
                        ),
                      ),
                    ),

                    const SizedBox(height: 10),

                    // 🟢 [💬 WhatsApp'ta Paylaş] (Doğrudan WhatsApp Kişi Seçimini Açar)
                    SizedBox(
                      width: double.infinity,
                      height: 48,
                      child: ElevatedButton(
                        style: ElevatedButton.styleFrom(
                          backgroundColor: const Color(0xFF25D366), // WhatsApp yeşili
                          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
                          elevation: 2,
                        ),
                        onPressed: _shareOnWhatsApp,
                        child: const Row(
                          mainAxisAlignment: MainAxisAlignment.center,
                          children: [
                            Icon(Icons.chat_bubble_outline, color: Colors.white, size: 20),
                            SizedBox(width: 8),
                            Text(
                              "WhatsApp'ta Paylaş",
                              style: TextStyle(color: Colors.white, fontSize: 14, fontWeight: FontWeight.w900),
                            ),
                          ],
                        ),
                      ),
                    ),

                    const SizedBox(height: 10),

                    // 🔖 [Favorilere Ekle]
                    SizedBox(
                      width: double.infinity,
                      height: 48,
                      child: OutlinedButton(
                        style: OutlinedButton.styleFrom(
                          backgroundColor: const Color(0xFF0C172E),
                          side: const BorderSide(color: Color(0xFF1F2E4D), width: 1.2),
                          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
                        ),
                        onPressed: _toggleFavorite,
                        child: Row(
                          mainAxisAlignment: MainAxisAlignment.center,
                          children: [
                            Icon(
                              _isFavorite ? Icons.bookmark : Icons.bookmark_border,
                              color: const Color(0xFF38BDF8),
                              size: 20,
                            ),
                            const SizedBox(width: 8),
                            Text(
                              _isFavorite ? "Favorilerden Kaldır" : "Favorilere Ekle",
                              style: const TextStyle(
                                color: Colors.white,
                                fontSize: 14,
                                fontWeight: FontWeight.w700,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                    const SizedBox(height: 16),
                  ],
                ),
              ),
            ],
          ),
        );
      },
    );
  }

  Widget _buildKpssEligibilityCard() {
    final item = widget.item;
    final int minScore = item.minKpssScore ?? (item.kpssStatus == "KPSS'siz" ? 0 : 60);
    final double userScore = item.userKpssScore ?? 0.0;
    final String kType = item.userKpssType ?? "P3 - Lisans";

    final bool isNoKpss = item.kpssStatus == "KPSS'siz" || minScore == 0;
    final bool isEligible = isNoKpss || (userScore > 0 && userScore >= minScore);

    return Container(
      margin: const EdgeInsets.only(bottom: 12),
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: isEligible
            ? const Color(0xFF064E3B).withValues(alpha: 0.35)
            : const Color(0xFF78350F).withValues(alpha: 0.35),
        borderRadius: BorderRadius.circular(16),
        border: Border.all(
          color: isEligible
              ? const Color(0xFF10B981)
              : Colors.amber,
          width: 1.2,
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(
                isEligible ? Icons.verified : Icons.info_outline,
                color: isEligible ? const Color(0xFF34D399) : Colors.amber,
                size: 20,
              ),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  isNoKpss
                      ? "🎯 KPSS Şartsız Alım (Herkes Başvurabilir)"
                      : (isEligible && userScore > 0
                          ? "✅ KPSS Puanınız Bu Kadroya Yetiyor!"
                          : (userScore > 0
                              ? "⚠️ Taban Puanın Altındasınız"
                              : "🎯 KPSS Taban Puan Şartı")),
                  style: TextStyle(
                    color: isEligible ? const Color(0xFF34D399) : Colors.amber,
                    fontWeight: FontWeight.bold,
                    fontSize: 13,
                  ),
                ),
              ),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                decoration: BoxDecoration(
                  color: const Color(0xFF0F172A),
                  borderRadius: BorderRadius.circular(8),
                ),
                child: Text(
                  isNoKpss ? "Şartsız" : "Taban: $minScore",
                  style: const TextStyle(color: Colors.white, fontWeight: FontWeight.bold, fontSize: 11),
                ),
              ),
            ],
          ),
          const SizedBox(height: 8),
          Text(
            isNoKpss
                ? "Bu ilan için KPSS puanı aranmamaktadır. Genel başvuru şartlarını sağlayan adaylar doğrudan başvuru yapabilir."
                : (userScore > 0
                    ? (isEligible
                        ? "Tebrikler! Sizin puanınız ($userScore), bu kadro için aranan taban puanı ($minScore) karşılıyor."
                        : "Bu kadro en az $minScore puan talep etmektedir. Kayıtlı puanınız: $userScore ($kType).")
                    : "Bu alım için aranan tahmini taban KPSS puanı $minScore'dir. Kendi puanınızı ana ekrandan kaydederek anında yeşil eşleşme görün."),
            style: const TextStyle(color: Colors.white70, fontSize: 11, height: 1.3),
          ),
        ],
      ),
    );
  }

  Widget _buildInfoRow(String label, String value) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 8.0),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SizedBox(
            width: 110,
            child: Text(
              label,
              style: const TextStyle(color: Colors.white60, fontSize: 12, fontWeight: FontWeight.w600),
            ),
          ),
          const Text(": ", style: TextStyle(color: Colors.white60, fontSize: 12)),
          Expanded(
            child: Text(
              value,
              style: const TextStyle(color: Colors.white, fontSize: 12, fontWeight: FontWeight.w700),
            ),
          ),
        ],
      ),
    );
  }
}
