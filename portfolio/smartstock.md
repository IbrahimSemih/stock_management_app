# SmartStock – Akıllı Stok Takip

**Açıklama:** Küçük işletmelerin ürünlerini, stok hareketlerini ve raporlarını telefondan yönetmesini sağlayan stok takip uygulaması.

**Tür:** Mobil (Android)

**İkon:** `icon.png` (512×512, saydam arka plan)

## Öne çıkan özellikler

- **Barkod ve QR ile hızlı işlem:** Kamerayla tarayarak ürünü bulma veya yeni ürün ekleme.
- **Stok hareketi ve kritik stok takibi:** Nedeni ve tarihiyle kaydedilen giriş/çıkışlar, güne göre geçmiş ve belirlenen eşiğe inen ürünler için uygulama içi uyarı.
- **Raporlama:** Seçilen döneme göre hareket grafiği, en çok hareket gören ürünler ve kategoriye göre stok değeri; ürün listesini PDF ve Excel'e aktarma.
- **Cihazda veri, dosyayla yedek:** Veriler cihazda SQLite'ta tutulur, tek dosyayla yedeklenip geri yüklenir; istenirse bir kopyası Firebase'e gönderilir. Her hesabın verisi ayrıdır.

## Kullanılan teknolojiler

Flutter · Dart · Provider · SQLite (sqflite) · Firebase Authentication · Cloud Firestore · Material 3

## Bağlantılar

- Google Play: https://play.google.com/store/apps/details?id=com.devisb.stock_management
- GitHub: https://github.com/IbrahimSemih/stock_management_app

## Ekran görüntüleri

1. `screenshots/01-ana-sayfa.png` – Ana sayfa
2. `screenshots/02-urunler.png` – Ürün listesi
3. `screenshots/03-urun-detayi.png` – Ürün detayı
4. `screenshots/04-raporlar.png` – Raporlar
5. `screenshots/05-koyu-tema.png` – Koyu tema
