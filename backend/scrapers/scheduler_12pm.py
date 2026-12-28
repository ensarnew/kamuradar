import time
from datetime import datetime, timedelta, timezone
from typing import Dict, Any, List, Optional
from database import db
from scrapers.official_sources import OfficialSourcesScraper
from scrapers.custom_url_watcher import CustomUrlWatcherService
from services.date_checker import DateCheckerService
from services.firebase_service import FirebaseNotificationService


class Daily12PMScheduler:
    """
    Anti-Spam & Etik Tarama Zamanlayıcısı:
    - En az 2 saat (120 dk) sunucu cooldown korumasına sahiptir; aynı saat içinde
      art arda tetiklense bile tekrar tarayıp kullanıcıya bildirim yağdırmaz.
    - Sabit/eski ilanlar için 'bugün başladı!' diye tekrarlı bildirim atmaz.
    - Sadece GERÇEKTEN YENİ tespit edilen ilanlar veya değişiklik bulunan özel takip
      linkleri için tek seferlik, dedup korumalı bildirim gönderir.
    """

    COOLDOWN_MINUTES = 120
    _last_run_utc: Optional[datetime] = None
    _notified_announcement_ids: set = set()

    last_run_timestamp: str = "Henüz çalıştırılmadı"
    last_run_stats: Dict[str, Any] = {
        "status": "ready",
        "duration_seconds": 0.0,
        "scanned_public_sources": 0,
        "scanned_custom_links": 0,
        "open_announcements_today": 0,
        "new_announcements_found": 0,
        "notifications_sent_count": 0,
        "custom_changes_detected": 0,
        "cpu_usage_minutes_today": 0.0,
    }

    @classmethod
    def reset_cooldown_for_testing(cls) -> None:
        cls._last_run_utc = None
        cls._notified_announcement_ids.clear()

    @classmethod
    def run_daily_12pm_batch(
        cls,
        simulated_html_changes: Dict[str, str] = None,
        check_date=None,
        force: bool = False,
    ) -> Dict[str, Any]:
        """
        Gündüz tarama işlemini cooldown, dedup ve gerçek değişiklik kontrolüyle çalıştırır.
        """
        now_utc = datetime.now(timezone.utc)
        bypass_cooldown = force or (check_date is not None)

        # 0. Sunucu Cooldown Koruması (dakika başı tetiklenmeyi engeller)
        if not bypass_cooldown and cls._last_run_utc is not None:
            elapsed = now_utc - cls._last_run_utc
            if elapsed < timedelta(minutes=cls.COOLDOWN_MINUTES):
                remaining_min = int((timedelta(minutes=cls.COOLDOWN_MINUTES) - elapsed).total_seconds() // 60) + 1
                return {
                    "status": "skipped_cooldown",
                    "executed_at": cls.last_run_timestamp,
                    "retry_after_minutes": remaining_min,
                    "notifications_sent_count": 0,
                    "new_announcements_found": 0,
                    "message": f"Son tarama yakın zamanda yapıldı. Spam önleme nedeniyle {remaining_min} dakika sonra tekrar taranabilir.",
                    "last_run_stats": cls.last_run_stats,
                }

        start_time = time.time()
        cls._last_run_utc = now_utc
        simulated_html_changes = simulated_html_changes or {}

        # 1. Süresi bitenleri temizle
        purged_expired_count = 0
        try:
            purged_expired_count = db.purge_expired_announcements(today_str=check_date)
        except Exception as e:
            print(f"Purge hatası: {e}")

        # 2. Yalnızca gerçek yeni ilanları tespit et
        existing_ids = set(db.announcements.keys())
        all_scanned = []
        new_real_items = []

        for scraper_func, name in [
            (OfficialSourcesScraper.scrape_jandarma, "Jandarma"),
            (OfficialSourcesScraper.scrape_msu, "MSU"),
            (OfficialSourcesScraper.scrape_osym, "OSYM"),
            (OfficialSourcesScraper.scrape_resmi_gazete, "Resmi Gazete"),
            (OfficialSourcesScraper.scrape_iskur_kamu, "ISKUR"),
            (OfficialSourcesScraper.scrape_kariyer_kapisi, "Kariyer Kapisi"),
        ]:
            try:
                items = scraper_func()
                if items:
                    all_scanned.extend(items)
                    for item in items:
                        is_brand_new = item.id not in existing_ids
                        db.announcements[item.id] = item
                        if is_brand_new:
                            new_real_items.append(item)
                            existing_ids.add(item.id)
            except Exception as e:
                print(f"{name} kazıma hatası: {e}")

        # Canlı taranan YENİ ilanları Firestore'a kaydet (eski/aynı ilanları sürekli yazma)
        saved_firestore_count = 0
        if new_real_items:
            try:
                saved_firestore_count = FirebaseNotificationService.save_announcements_to_firestore(new_real_items)
            except Exception as e:
                print(f"Firestore eşitleme hatası: {e}")

        # 3. Açık ilan sayısı & yalnızca daha önce bildirilmemiş BUGÜN başlayan ilanlar
        open_today_count = 0
        notifications_sent: List[Dict[str, Any]] = []

        try:
            new_ids = {it.id for it in new_real_items}
            for ann_id, ann in list(db.announcements.items()):
                if not (ann.application_start and ann.application_deadline):
                    continue
                date_range_str = f"{ann.application_start} - {ann.application_deadline}"
                date_status = DateCheckerService.check_is_open_today(date_range_str, current_date=check_date)

                if date_status["is_open"]:
                    open_today_count += 1

                # Sadece TAM BUGÜN başlayan ve daha önce bildirim atılmamış ilan için
                # özel alarm konusuna (topic_{ann_id}) tek seferlik bildirim gönder
                if (
                    date_status["is_started_today"]
                    and ann_id not in cls._notified_announcement_ids
                    and (ann_id in new_ids or check_date is not None)
                ):
                    cat_val = getattr(ann.category, "value", str(ann.category))
                    notif_res = FirebaseNotificationService.notify_announcement_opened_today(
                        title=ann.title,
                        organization=ann.organization,
                        official_url=ann.official_url,
                        category=cat_val,
                        announcement_id=ann_id,
                    )
                    if notif_res.get("status") in ("sent", "simulated"):
                        cls._notified_announcement_ids.add(ann_id)
                        notifications_sent.append({
                            "announcement_id": ann_id,
                            "title": ann.title,
                            "firebase_status": notif_res.get("status", "unknown"),
                            "topic": notif_res.get("topic"),
                        })
        except Exception as e:
            print(f"Tarih karşılaştırma döngü hatası: {e}")

        # 4. Özel Link Takipçileri (SADECE gerçek değişiklik olduğunda bildirim at!)
        updated_custom_links = []
        watcher_scan_reports = []
        today_tag = datetime.now().strftime("%Y-%m-%d")
        try:
            CustomUrlWatcherService.load_watchers_from_firestore()
            for watcher_id, watcher in list(db.custom_watchers.items()):
                try:
                    incoming_content = simulated_html_changes.get(watcher_id, None)
                    has_update, message = CustomUrlWatcherService.scan_watcher_12pm(watcher, incoming_content)

                    report_item = {
                        "id": watcher.id,
                        "label": watcher.label,
                        "url": watcher.url,
                        "has_update": has_update,
                        "message": message,
                    }
                    watcher_scan_reports.append(report_item)

                    if has_update:
                        updated_custom_links.append(report_item)
                        target_token = getattr(watcher, "fcm_token", None)
                        if target_token:
                            FirebaseNotificationService.send_push_notification(
                                topic=f"watcher_{watcher.id}",
                                title=f"Özel Takip Güncellemesi: {watcher.label}",
                                body=message,
                                data={
                                    "url": watcher.url,
                                    "watcher_id": watcher.id,
                                    "type": "custom_watcher",
                                },
                                dedup_key=f"watcher_update:{watcher.id}:{today_tag}",
                            )

                    if FirebaseNotificationService._initialized:
                        from firebase_admin import firestore
                        db_client = firestore.client()
                        db_client.collection("custom_watchers").document(watcher.id).set({
                            "last_checked_12pm": f"Sunucu Taraması ({datetime.now().strftime('%H:%M')})",
                            "last_scanned_result": message,
                            "has_update": has_update,
                            "last_scan_timestamp": firestore.SERVER_TIMESTAMP,
                        }, merge=True)
                except Exception as e:
                    print(f"Watcher tekil tarama hatası ({watcher_id}): {e}")
        except Exception as e:
            print(f"Watcher genel tarama hatası: {e}")

        # 5. Genel Özet Bildirimi: SADECE gerçekten yeni ilan bulunduysa 1 adet gönder!
        digest_res = {"status": "skipped_no_new_items"}
        if new_real_items:
            try:
                digest_res = FirebaseNotificationService.notify_daily_scan_completed(
                    open_count=open_today_count,
                    new_count=len(new_real_items),
                    sample_title=new_real_items[0].title,
                )
            except Exception as e:
                print(f"Özet bildirim hatası: {e}")

        duration = round(time.time() - start_time, 2)
        now_dt = datetime.now()
        current_time_str = now_dt.strftime("%Y-%m-%d %H:%M")
        cls.last_run_timestamp = current_time_str
        cls.last_run_stats = {
            "status": "success",
            "executed_at": cls.last_run_timestamp,
            "duration_seconds": max(duration, 0.01),
            "purged_expired_count": purged_expired_count,
            "scanned_public_sources": len(all_scanned),
            "scanned_custom_links": len(db.custom_watchers),
            "open_announcements_today": open_today_count,
            "new_announcements_found": len(new_real_items),
            "saved_to_firestore": saved_firestore_count,
            "notifications_sent_count": len(notifications_sent),
            "notifications_sent": notifications_sent,
            "daily_digest_status": digest_res.get("status"),
            "custom_changes_detected": len(updated_custom_links),
            "updated_custom_links": updated_custom_links,
            "cpu_usage_minutes_today": round(max(duration, 0.01) / 60, 4),
            "message": (
                f"Tarama tamamlandı: {len(new_real_items)} yeni ilan bulundu, "
                f"{len(updated_custom_links)} özel takip güncellendi. "
                + ("Özet bildirimi gönderildi." if digest_res.get("status") in ("sent", "simulated") else "Yeni ilan olmadığı için gereksiz bildirim gönderilmedi.")
            ),
        }

        return cls.last_run_stats
