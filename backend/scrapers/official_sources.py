import re
import hashlib
from datetime import datetime
from typing import List
from models import Announcement, AnnouncementCategory

class OfficialSourcesScraper:
    """
    Etik ve Deterministik Kamu İlanı Tarayıcısı:
    - Yalnızca gerçekten canlı kaynaktan doğrulanabilen ilanları döndürür.
    - Sahte/tahmini son başvuru tarihi veya uydurma günlük bildirim üretmez.
    - Deterministik SHA-256 ID kullanarak aynı ilanın tekrar bildirilmesini engeller.
    """

    _IGNORED_PHRASES = (
        "arşiv", "arsiv", "iletişim", "iletisim", "hakkımızda", "hakkimizda",
        "ana sayfa", "anasayfa", "mevzuat", "sıkça sorulan", "yardım", "yardim",
        "kullanim", "kullanım", "gizlilik", "çerez", "cerez", "abone",
    )

    _RECRUITMENT_KEYWORDS = (
        "alım", "alimi", "alımı", "personel", "sözleşmeli", "sozlesmeli",
        "müfettiş", "mufettis", "uzman", "memur", "işçi", "isci",
        "zabıt katibi", "zabit katibi", "hemşire", "hemsire", "doktor",
        "subay", "astsubay", "polis", "bekçi", "bekci", "öğretmen", "ogretmen",
        "kpss", "yerleştirme", "yerlestirme", "atama", "akademisyen", "araştırma görevlisi",
    )

    @staticmethod
    def _clean_text(text: str) -> str:
        return re.sub(r"\s+", " ", (text or "").strip())

    @classmethod
    def _make_stable_id(cls, prefix: str, title: str, url: str) -> str:
        key = f"{title.lower().strip()}|{url.lower().strip()}"
        digest = hashlib.sha256(key.encode("utf-8")).hexdigest()[:12]
        return f"{prefix}-{digest}"

    @classmethod
    def _is_relevant_announcement(cls, text: str) -> bool:
        low = text.lower()
        if len(text) < 18:
            return False
        if any(bad in low for bad in cls._IGNORED_PHRASES):
            return False
        return any(kw in low for kw in cls._RECRUITMENT_KEYWORDS)

    @staticmethod
    def scrape_jandarma() -> List[Announcement]:
        """
        Doğrudan HTML doğrulaması yapılmadığı için sahte/günlük tarihli kart üretmez.
        Gerçek duyurular Resmî Gazete tarayıcısından veya admin panelinden girilir.
        """
        return []

    @staticmethod
    def scrape_msu() -> List[Announcement]:
        """Sahte/sabit günlük ilan ve sahte tarih üretimi devre dışı bırakıldı."""
        return []

    @staticmethod
    def scrape_osym() -> List[Announcement]:
        """Sahte/sabit günlük ilan ve sahte tarih üretimi devre dışı bırakıldı."""
        return []

    @classmethod
    def scrape_resmi_gazete(cls) -> List[Announcement]:
        """T.C. Resmî Gazete Çeşitli İlanlar ve personel alım duyurularını canlı tarar."""
        results: List[Announcement] = []
        seen_ids = set()
        now = datetime.now()

        try:
            import httpx
            from bs4 import BeautifulSoup

            url = "https://www.resmigazete.gov.tr"
            headers = {
                "User-Agent": "Mozilla/5.0 (compatible; KamuRadarBot/1.0; +https://kamuradar.app)"
            }
            with httpx.Client(timeout=10, follow_redirects=True) as client:
                resp = client.get(url, headers=headers)
                if resp.status_code == 200:
                    soup = BeautifulSoup(resp.text, "html.parser")
                    for a_tag in soup.find_all("a", href=True):
                        raw_text = cls._clean_text(a_tag.get_text(" ", strip=True))
                        if not cls._is_relevant_announcement(raw_text):
                            continue

                        href = a_tag["href"].strip()
                        if href.startswith("#") or href.lower().startswith("javascript:"):
                            continue
                        if not href.startswith("http"):
                            href = f"https://www.resmigazete.gov.tr/{href.lstrip('/')}"

                        ann_id = cls._make_stable_id("rg-live", raw_text, href)
                        if ann_id in seen_ids:
                            continue
                        seen_ids.add(ann_id)

                        clean_title = raw_text[:120] + ("..." if len(raw_text) > 120 else "")
                        results.append(
                            Announcement(
                                id=ann_id,
                                title=clean_title,
                                organization="T.C. Resmî Gazete",
                                category=AnnouncementCategory.BAKANLIKLAR,
                                summary=(
                                    f"Resmî Gazete'de yayımlanan duyuru: {raw_text}. "
                                    "Kesin başvuru tarihleri ve özel şartlar için resmî ilan metnini kontrol ediniz."
                                ),
                                requirements=[
                                    "Kesin başvuru şartları ve tarihler için resmî bağlantıyı inceleyiniz."
                                ],
                                application_start=None,
                                application_deadline=None,
                                official_url=href,
                                published_at=now.strftime("%Y-%m-%d %H:%M"),
                                scanned_at_12pm=now.strftime("%Y-%m-%d %H:%M"),
                                is_hot=True,
                            )
                        )
                        if len(results) >= 10:
                            break
        except Exception as e:
            print(f"Resmî Gazete canlı tarama notu: {e}")

        # Bağlantı başarısızsa veya yeni ilan yoksa sahte/jenerik ilan UYDURMA.
        return results

    @staticmethod
    def scrape_iskur_kamu() -> List[Announcement]:
        """Doğrudan canlı ayrıştırma eklenene kadar sahte/tekrarlı ilan üretmez."""
        return []

    @staticmethod
    def scrape_kariyer_kapisi() -> List[Announcement]:
        """Doğrudan canlı ayrıştırma eklenene kadar sahte/tekrarlı ilan üretmez."""
        return []
