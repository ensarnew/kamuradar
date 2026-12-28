import os
import json
import hashlib
import logging
from datetime import datetime, timedelta, timezone
from typing import Optional, Dict, Any

logger = logging.getLogger("kamuradar.firebase")

try:
    import firebase_admin
    from firebase_admin import credentials, messaging
    FIREBASE_INSTALLED = True
except ImportError:
    FIREBASE_INSTALLED = False

# Türkiye saati (UTC+3)
TR_TZ = timezone(timedelta(hours=3))


class FirebaseNotificationService:
    """
    Firebase Cloud Messaging (FCM) Servisi (Anti-Spam & Etik Bildirim Politikası):
    - Aynı bildirim (dedup_key veya topic+title+body) 24 saat içinde 2. kez gönderilmez.
    - Otomatik genel bildirimler ('kamuradar_all') günde maksimum 2 adet ile sınırlıdır.
    - Gece sessiz saatlerde (22:00 - 09:00 TR) otomatik bildirim gönderilmez.
    - Çift kanal (hem 'kamuradar_all' hem 'announcements') gönderimi tamamen kaldırıldı.
    - Firestore 'notifications' koleksiyonuna yalnızca benzersiz dedup_key ile yazılır.
    """

    _app = None
    _initialized = False

    # Bellek içi hızlı tekrar-engelleme ve günlük sayaçlar (Firestore ile de desteklenir)
    _sent_dedup_cache: Dict[str, datetime] = {}
    _daily_topic_counts: Dict[str, int] = {}

    # Politikalar
    DEDUP_WINDOW_HOURS = 24
    ADMIN_DOUBLE_CLICK_WINDOW_SECONDS = 90
    DAILY_AUTO_LIMIT_PER_TOPIC = {
        "kamuradar_all": 2,
        "announcements": 2,
    }
    DEFAULT_DAILY_AUTO_LIMIT = 3
    QUIET_HOUR_START = 22  # 22:00 TR
    QUIET_HOUR_END = 9     # 09:00 TR

    @classmethod
    def initialize(cls) -> bool:
        """
        Firebase Admin SDK'yı 'firebase_credentials.json' dosyasıyla başlatır.
        Dosya yoksa simülasyon modunda devam eder.
        """
        if cls._initialized:
            return True

        if not FIREBASE_INSTALLED:
            logger.info("ℹ️ firebase-admin kütüphanesi kurulu değil, simülasyon modunda çalışıyor.")
            return False

        cred_json_env = os.getenv("FIREBASE_CREDENTIALS_JSON")
        if cred_json_env:
            try:
                cred_dict = json.loads(cred_json_env)
                cred = credentials.Certificate(cred_dict)
                cls._app = firebase_admin.initialize_app(cred)
                cls._initialized = True
                logger.info("✅ Firebase Admin SDK başarıyla başlatıldı (FIREBASE_CREDENTIALS_JSON env)")
                return True
            except Exception as e:
                logger.warning(f"⚠️ FIREBASE_CREDENTIALS_JSON başlatılırken hata oluştu: {e}")

        cred_path = os.getenv("FIREBASE_CREDENTIALS_PATH", "firebase_credentials.json")
        if os.path.exists(cred_path):
            try:
                cred = credentials.Certificate(cred_path)
                cls._app = firebase_admin.initialize_app(cred)
                cls._initialized = True
                logger.info(f"✅ Firebase Admin SDK başarıyla bağlandı: {cred_path}")
                return True
            except Exception as e:
                logger.warning(f"⚠️ Firebase başlatılırken hata oluştu: {e}")
                return False
        else:
            logger.info(f"ℹ️ '{cred_path}' bulunamadı. Bildirimler konsola simüle edilecek.")
            return False

    @classmethod
    def reset_rate_limits_for_testing(cls) -> None:
        """Test ortamında rate-limit / dedup önbelleğini sıfırlar."""
        cls._sent_dedup_cache.clear()
        cls._daily_topic_counts.clear()

    @staticmethod
    def sanitize_topic(topic: str) -> str:
        import re
        tr_map = str.maketrans("çğıöşüÇĞİÖŞÜ", "cgiosuCGIOSU")
        cleaned = topic.translate(tr_map).lower()
        cleaned = re.sub(r'[^a-zA-Z0-9-_.~%]', '_', cleaned)
        cleaned = re.sub(r'_+', '_', cleaned).strip('_')
        return cleaned[:900] or "kamuradar_all"

    @classmethod
    def _now_tr(cls) -> datetime:
        return datetime.now(TR_TZ)

    @classmethod
    def is_quiet_hours(cls, now_tr: Optional[datetime] = None) -> bool:
        dt = now_tr or cls._now_tr()
        hour = dt.hour
        return hour >= cls.QUIET_HOUR_START or hour < cls.QUIET_HOUR_END

    @classmethod
    def _build_dedup_key(cls, topic: str, title: str, body: str, custom_key: Optional[str] = None) -> str:
        if custom_key:
            return hashlib.sha256(custom_key.encode("utf-8")).hexdigest()[:24]
        raw = f"{topic}|{title.strip().lower()}|{body.strip().lower()}"
        return hashlib.sha256(raw.encode("utf-8")).hexdigest()[:24]

    @classmethod
    def _prune_caches(cls, now_utc: datetime) -> None:
        cutoff = now_utc - timedelta(hours=cls.DEDUP_WINDOW_HOURS * 2)
        stale_keys = [k for k, ts in cls._sent_dedup_cache.items() if ts < cutoff]
        for k in stale_keys:
            cls._sent_dedup_cache.pop(k, None)

        today_tag = cls._now_tr().strftime("%Y-%m-%d")
        stale_counters = [k for k in cls._daily_topic_counts if not k.endswith(f":{today_tag}")]
        for k in stale_counters:
            cls._daily_topic_counts.pop(k, None)

    @classmethod
    def _check_and_reserve_send(
        cls,
        topic: str,
        title: str,
        body: str,
        dedup_key: str,
        bypass_rate_limit: bool = False,
        ignore_quiet_hours: bool = False,
    ) -> Optional[str]:
        """
        Gönderime izin verilmiyorsa sebebini string olarak döndürür; izin veriliyorsa None döner.
        """
        now_utc = datetime.now(timezone.utc)
        now_tr = cls._now_tr()
        today_tag = now_tr.strftime("%Y-%m-%d")
        cls._prune_caches(now_utc)

        # 1. Gece sessiz saat kontrolü (otomatik bildirimler 22:00 - 09:00 TR arası gitmez)
        if not ignore_quiet_hours and not bypass_rate_limit and cls.is_quiet_hours(now_tr):
            return f"quiet_hours ({now_tr.strftime('%H:%M')} TR)"

        # 2. Tekrar (dedup) kontrolü
        prev_ts = cls._sent_dedup_cache.get(dedup_key)
        window = (
            timedelta(seconds=cls.ADMIN_DOUBLE_CLICK_WINDOW_SECONDS)
            if bypass_rate_limit
            else timedelta(hours=cls.DEDUP_WINDOW_HOURS)
        )
        if prev_ts is not None and (now_utc - prev_ts) < window:
            return "duplicate_suppressed"

        # 3. Kalıcı Firestore dedup kontrolü (sunucu yeniden başlarsa bile aynı bildirimi engeller)
        if cls._initialized and FIREBASE_INSTALLED and not bypass_rate_limit:
            try:
                from firebase_admin import firestore
                db_client = firestore.client()
                log_ref = db_client.collection("notification_logs").document(dedup_key)
                log_doc = log_ref.get()
                if log_doc.exists:
                    data = log_doc.to_dict() or {}
                    sent_date = data.get("sent_date_tr")
                    if sent_date == today_tag:
                        cls._sent_dedup_cache[dedup_key] = now_utc
                        return "duplicate_suppressed_firestore"

                # Günlük otomatik topic limiti (Firestore üzerinden kalıcı)
                counter_key = f"{topic}:{today_tag}"
                limit = cls.DAILY_AUTO_LIMIT_PER_TOPIC.get(topic, cls.DEFAULT_DAILY_AUTO_LIMIT)
                counter_ref = db_client.collection("notification_daily_limits").document(counter_key)
                counter_doc = counter_ref.get()
                cloud_count = (counter_doc.to_dict() or {}).get("count", 0) if counter_doc.exists else 0
                local_count = cls._daily_topic_counts.get(counter_key, 0)
                current_count = max(cloud_count, local_count)
                if current_count >= limit:
                    cls._daily_topic_counts[counter_key] = current_count
                    return f"daily_limit_reached ({current_count}/{limit})"
            except Exception as e:
                logger.warning(f"Bildirim dedup kontrol notu: {e}")

        # 4. Bellek içi günlük topic limiti
        if not bypass_rate_limit:
            counter_key = f"{topic}:{today_tag}"
            limit = cls.DAILY_AUTO_LIMIT_PER_TOPIC.get(topic, cls.DEFAULT_DAILY_AUTO_LIMIT)
            current_count = cls._daily_topic_counts.get(counter_key, 0)
            if current_count >= limit:
                return f"daily_limit_reached ({current_count}/{limit})"
            cls._daily_topic_counts[counter_key] = current_count + 1

        cls._sent_dedup_cache[dedup_key] = now_utc
        return None

    @classmethod
    def _record_sent_firestore(cls, dedup_key: str, topic: str, title: str, body: str, data: Dict[str, str], bypass_rate_limit: bool) -> None:
        if not (cls._initialized and FIREBASE_INSTALLED):
            return
        try:
            from firebase_admin import firestore
            db_client = firestore.client()
            today_tag = cls._now_tr().strftime("%Y-%m-%d")

            # Kalıcı dedup kaydı
            db_client.collection("notification_logs").document(dedup_key).set({
                "topic": topic,
                "title": title,
                "body": body,
                "sent_date_tr": today_tag,
                "sent_at": firestore.SERVER_TIMESTAMP,
            }, merge=True)

            # Günlük sayaç güncellemesi (sadece otomatik bildirimler için)
            if not bypass_rate_limit:
                counter_key = f"{topic}:{today_tag}"
                db_client.collection("notification_daily_limits").document(counter_key).set({
                    "topic": topic,
                    "date_tr": today_tag,
                    "count": firestore.Increment(1),
                    "updated_at": firestore.SERVER_TIMESTAMP,
                }, merge=True)

            # Mobil uygulamadaki canlı listener için sabit dedup_key ile tek kayıt (çift kaydı önler)
            db_client.collection("notifications").document(dedup_key).set({
                "title": title,
                "body": body,
                "url": data.get("url", ""),
                "topic": topic,
                "dedup_key": dedup_key,
                "type": data.get("type", "announcement"),
                "fcm_sent": True,
                "data": data,
                "created_at": firestore.SERVER_TIMESTAMP,
            }, merge=True)
        except Exception as fe:
            logger.warning(f"Firestore notification log yazma notu: {fe}")

    @classmethod
    def send_push_notification(
        cls,
        topic: str,
        title: str,
        body: str,
        data: Optional[Dict[str, str]] = None,
        dedup_key: Optional[str] = None,
        bypass_rate_limit: bool = False,
        ignore_quiet_hours: bool = False,
    ) -> Dict[str, Any]:
        """
        Belirli bir konuya (Topic) anti-spam korumalı bildirim gönderir.
        """
        data = dict(data or {})
        topic = cls.sanitize_topic(topic)
        clean_title = (title or "").strip()
        clean_body = (body or "").strip()
        if not clean_title or not clean_body:
            return {"success": False, "status": "skipped_empty", "topic": topic}

        cls.initialize()
        final_dedup_key = cls._build_dedup_key(topic, clean_title, clean_body, custom_key=dedup_key)
        data["dedup_key"] = final_dedup_key

        blocked_reason = cls._check_and_reserve_send(
            topic=topic,
            title=clean_title,
            body=clean_body,
            dedup_key=final_dedup_key,
            bypass_rate_limit=bypass_rate_limit,
            ignore_quiet_hours=ignore_quiet_hours,
        )
        if blocked_reason:
            logger.info(f"🛡️ Bildirim engellendi [{topic}] ({blocked_reason}): {clean_title}")
            return {
                "success": True,
                "status": "suppressed",
                "reason": blocked_reason,
                "topic": topic,
                "dedup_key": final_dedup_key,
            }

        if cls._initialized and FIREBASE_INSTALLED:
            try:
                android_config = messaging.AndroidConfig(
                    priority="high",
                    notification=messaging.AndroidNotification(
                        channel_id="kamuradar_alerts_channel",
                        default_sound=True,
                        priority="high",
                        default_vibrate_timings=True,
                        tag=final_dedup_key,  # Android aynı tag'li bildirimi üst üste yığmaz
                        click_action=data.get("click_action", "FLUTTER_NOTIFICATION_CLICK"),
                    ),
                )

                apns_config = messaging.APNSConfig(
                    headers={"apns-collapse-id": final_dedup_key},
                    payload=messaging.APNSPayload(
                        aps=messaging.Aps(
                            sound="default",
                            badge=1,
                            content_available=True,
                        )
                    ),
                )

                message = messaging.Message(
                    notification=messaging.Notification(
                        title=clean_title,
                        body=clean_body,
                    ),
                    data={str(k): str(v) for k, v in data.items()},
                    android=android_config,
                    apns=apns_config,
                    topic=topic,
                )
                response = messaging.send(message)
                logger.info(f"🚀 Firebase bildirimi gönderildi [{topic}]: {response}")

                cls._record_sent_firestore(final_dedup_key, topic, clean_title, clean_body, data, bypass_rate_limit)

                return {
                    "success": True,
                    "status": "sent",
                    "topic": topic,
                    "dedup_key": final_dedup_key,
                    "message_id": response,
                }
            except Exception as e:
                logger.error(f"❌ Firebase gönderim hatası: {e}")
                return {
                    "success": False,
                    "status": "error",
                    "error": str(e),
                }
        else:
            sim_log = f"[FCM SİMÜLASYONU] Konu: {topic} | Key: {final_dedup_key} | Başlık: '{clean_title}' | İçerik: '{clean_body}'"
            print(sim_log)
            return {
                "success": True,
                "status": "simulated",
                "topic": topic,
                "dedup_key": final_dedup_key,
                "title": clean_title,
                "body": clean_body,
                "note": "Canlı Firebase dosyası eklendiğinde gerçek cihazlara ulaşacaktır.",
            }

    @classmethod
    def notify_announcement_opened_today(
        cls,
        title: str,
        organization: str,
        official_url: str,
        category: str = "genel",
        announcement_id: str = None,
    ) -> Dict[str, Any]:
        """
        Gerçekten yeni/bugün başlayan tekil bir ilan için TEK seferlik bildirim gönderir.
        Aynı ilan için aynı gün çift bildirim veya çift topic gönderimi engellenir.
        """
        today_tag = cls._now_tr().strftime("%Y-%m-%d")
        short_title = title.strip()
        if len(short_title) > 100:
            short_title = short_title[:97] + "..."

        notif_title = f"Yeni Resmî İlan: {organization}"
        notif_body = f"{short_title} — Başvuru şartları ve resmî adres uygulamada."

        target_topic = f"topic_{announcement_id}" if announcement_id else "kamuradar_all"
        dedup_key = f"ann_opened:{announcement_id or short_title}:{today_tag}"

        return cls.send_push_notification(
            topic=target_topic,
            title=notif_title,
            body=notif_body,
            data={
                "url": official_url,
                "organization": organization,
                "type": "announcement_opened",
                "announcement_id": announcement_id or "",
            },
            dedup_key=dedup_key,
        )

    @classmethod
    def notify_daily_scan_completed(
        cls,
        open_count: int = 0,
        new_count: int = 0,
        sample_title: Optional[str] = None,
    ) -> Dict[str, Any]:
        """
        SADECE gerçekten yeni ilan tespit edildiğinde (new_count > 0) günde en fazla 1 kez
        özet bildirim gönderir. Boş tarama bildirimi ASLA atmaz.
        """
        if new_count <= 0:
            logger.info("ℹ️ Yeni gerçek ilan yok; boş özet bildirimi gönderilmedi.")
            return {
                "success": True,
                "status": "skipped_no_new_items",
                "topic": "kamuradar_all",
            }

        today_tag = cls._now_tr().strftime("%Y-%m-%d")
        if new_count == 1 and sample_title:
            notif_title = "1 Yeni Resmî Kamu İlanı"
            notif_body = f"{sample_title[:110]} — Resmî kaynaktan doğrulayıp inceleyin."
        else:
            notif_title = f"{new_count} Yeni Resmî Kamu İlanı"
            highlight = f" Örn: {sample_title[:70]}." if sample_title else ""
            notif_body = f"Resmî kaynaklarda yeni alımlar tespit edildi.{highlight} Detaylar için dokunun."

        # SADECE 'kamuradar_all' konusuna tek bildirim (çift topic spamı kaldırıldı)
        return cls.send_push_notification(
            topic="kamuradar_all",
            title=notif_title,
            body=notif_body,
            data={
                "type": "daily_digest",
                "new_count": str(new_count),
                "open_count": str(open_count),
                "click_action": "FLUTTER_NOTIFICATION_CLICK",
            },
            dedup_key=f"daily_digest:{today_tag}:{new_count}",
        )

    @classmethod
    def notify_targeted_alarm_subscribers(
        cls,
        channel_id: str,
        title: str,
        organization: str,
        official_url: str,
        target_tokens: list,
    ) -> Dict[str, Any]:
        """
        Kişiye Özel Bildirim Motoru:
        Kullanıcı neyin bildirimini açtıysa SADECE ona gider.
        """
        notif_title = f"{organization}: Başvuru Takip Uyarısı"
        notif_body = f"Takip ettiğiniz '{title}' için güncelleme var. Resmî kaynak için dokunun."

        if not target_tokens:
            logger.info(f"ℹ️ [{channel_id}] için aktif alarm kurmuş kullanıcı bulunamadı.")
            return {"success": True, "sent_count": 0, "message": "No active alarm subscribers for this channel"}

        cls.initialize()
        sent_count = 0

        for token in target_tokens:
            if cls._initialized and FIREBASE_INSTALLED:
                try:
                    message = messaging.Message(
                        notification=messaging.Notification(
                            title=notif_title,
                            body=notif_body,
                        ),
                        data={"url": official_url, "channel_id": channel_id},
                        token=token,
                    )
                    messaging.send(message)
                    sent_count += 1
                except Exception as e:
                    logger.error(f"FCM token gönderim hatası ({token[:10]}...): {e}")
            else:
                print(f"[HEDEFLİ PUSH SİMÜLASYONU] Token: {token[:10]}... | İlan: {channel_id} | Başlık: {notif_title}")
                sent_count += 1

        logger.info(f"🎯 [{channel_id}] alarmını açmış {sent_count} kişiye özel bildirim iletildi.")
        return {
            "success": True,
            "channel_id": channel_id,
            "sent_count": sent_count,
            "title": notif_title,
        }

    @classmethod
    def save_announcements_to_firestore(cls, announcements: list) -> int:
        """
        Bot tarafından taranan canlı ilanları Firestore 'announcements' koleksiyonuna yazar.
        Tarih/durum uydurmaz; ilanın gerçek bilgisini korur.
        """
        cls.initialize()
        if not announcements:
            return 0

        saved_count = 0
        try:
            if cls._initialized and FIREBASE_INSTALLED:
                from firebase_admin import firestore
                db_client = firestore.client()
                batch = db_client.batch()

                for ann in announcements:
                    doc_id = ann.get('id') if isinstance(ann, dict) else getattr(ann, 'id', f"bot_{saved_count + 1}")
                    doc_ref = db_client.collection('announcements').document(doc_id)

                    if isinstance(ann, dict):
                        data = ann
                    else:
                        start_val = getattr(ann, 'application_start', None) or ''
                        deadline_val = getattr(ann, 'application_deadline', None) or ''
                        raw_status = getattr(ann, 'status', None)
                        if not raw_status:
                            raw_status = 'Açık' if (start_val and deadline_val) else 'Kontrol Et'
                        data = {
                            'id': ann.id,
                            'organization': ann.organization,
                            'title': ann.title,
                            'position': getattr(ann, 'position', None) or ann.title,
                            'category': getattr(ann.category, 'value', str(ann.category)),
                            'sector_type': getattr(ann, 'sector_type', 'KAMU'),
                            'sectorType': getattr(ann, 'sector_type', 'KAMU'),
                            'content_type': getattr(ann.content_type, 'value', str(ann.content_type)),
                            'contentType': getattr(ann.content_type, 'value', str(ann.content_type)),
                            'city': getattr(ann, 'city', 'Tüm Türkiye'),
                            'quota': getattr(ann, 'quota', None) or 'İlanda Belirtildi',
                            'education_level': getattr(ann, 'education_level', None) or 'İlan Kılavuzunda Belirtilir',
                            'educationLevel': getattr(ann, 'education_level', None) or 'İlan Kılavuzunda Belirtilir',
                            'kpss_status': getattr(ann, 'kpss_status', None) or 'İlan Kılavuzunda Belirtilir',
                            'kpssStatus': getattr(ann, 'kpss_status', None) or 'İlan Kılavuzunda Belirtilir',
                            'application_place': getattr(ann, 'application_place', None) or 'Resmî İlan Portalı',
                            'employment_type': getattr(ann, 'employment_type', None) or 'Kamu Personeli',
                            'application_type': getattr(ann, 'application_type', None) or 'Resmî İlanda Belirtilmiştir',
                            'date': start_val,
                            'deadline': deadline_val,
                            'official_url': getattr(ann, 'official_url', ''),
                            'officialUrl': getattr(ann, 'official_url', ''),
                            'pdf_proxy_url': getattr(ann, 'pdf_proxy_url', None) or '',
                            'summary': getattr(ann, 'summary', ''),
                            'description': getattr(ann, 'summary', ''),
                            'status': raw_status,
                            'requirements': getattr(ann, 'requirements', ['Resmî ilan metnindeki şartları inceleyiniz']),
                            'is_verified': bool(getattr(ann, 'is_verified', False)),
                            'published_at': getattr(ann, 'published_at', ''),
                            'synced_at': firestore.SERVER_TIMESTAMP,
                            'source': getattr(ann, 'source', 'kamuradar_cloud_bot'),
                        }
                    batch.set(doc_ref, data, merge=True)
                    saved_count += 1
                    if saved_count % 400 == 0:
                        batch.commit()
                        batch = db_client.batch()

                batch.commit()
                logger.info(f"☁️ Firestore: {saved_count} adet ilan 'announcements' koleksiyonuna yazıldı.")
                return saved_count
        except Exception as e:
            logger.error(f"Firestore'a ilanları yazma hatası: {e}")

        return saved_count
