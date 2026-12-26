# Mimari 2. Bölüm: Veritabanı, API, Güvenlik ve Gizlilik

Durum: **onay bekliyor**. Önceki: [1. bölüm](part-1.md) (onaylandı, 2026-12-26).

## 1. Şartnameye göre önerilen değişiklikler

| # | Sorun | Öneri |
|---|---|---|
| 1 | Davet token'ı `GET /invitations/{token}` adresinde; sunucu ve proxy loglarına düşer | Token yalnızca istek gövdesinde gönderilir. Davet bağlantısında `#` sonrasında taşınır, tarayıcı bu kısmı sunucuya göndermez |
| 2 | Yüklenen belgeler (ör. e-Devlet soyağacı) yaşayan kişilerin verisini içerebilir | Belgeler karşı tarafa hiç gösterilmez. Karşı taraf yalnızca kaynağın türünü, başlığını ve "belge ekli, bağımsız doğrulanmadı" notunu görür |
| 3 | Motor yalnızca ebeveyn-çocuk bağlarını geziyor, sonuçlarda ise "evlilik yoluyla" türü var | Evlilik yoluyla akrabalık (kayınlık) MVP dışında kalır. Üvey ebeveyn bağı desteklenir |
| 4 | Snapshot'ta yaşayan kişinin adı gerekli değil | Yaşayan kişi snapshot'a yalnızca anahtar ve "yaşıyor" bilgisiyle girer. Kullanıcı kendi akrabasının adını kendi ağacından görür |
| 5 | Karşı tarafın eşleşmeyi reddettiğini göstermek gerginlik yaratabilir | Yalnızca "iki taraf da onayladı" veya "onaylanmadı" gösterilir |

Şemaya eklenen tablolar: `consent_exclusions` (hariç tutulan bağlar), `idempotency_keys`, `outbox_messages` (e-postanın veritabanı işlemiyle birlikte güvenle kuyruğa alınması).

## 2. Veritabanı

Tam taslak: [schema-draft.sql](schema-draft.sql). 30 tablo; Identity ve OpenIddict tabloları bunlara dahil değil. PostgreSQL 16.16 üzerinde kuruldu, kısıtlar ve silme davranışı 15 kontrolle denendi, hepsi geçti.

### Ağaç ve kanıt

```mermaid
erDiagram
  users ||--o{ family_trees : "sahibi"
  users ||--|| user_settings : ""
  family_trees ||--o{ persons : "içerir"
  family_trees |o--o| persons : "ben"
  persons ||--o{ person_names : ""
  persons ||--o{ person_events : ""
  places |o--o{ person_events : ""
  persons ||--o{ parent_child_links : "ebeveyn"
  persons ||--o{ parent_child_links : "çocuk"
  persons ||--o{ partnerships : ""
  family_trees ||--o{ sources : ""
  sources ||--o{ documents : ""
  sources ||--o{ citations : ""
  citations }o--o| persons : ""
  citations }o--o| person_events : ""
  citations }o--o| parent_child_links : ""
  citations }o--o| partnerships : ""
```

### Bağlantı ve analiz

```mermaid
erDiagram
  users ||--o{ invitations : "gönderir"
  invitations |o--o| connections : "kabul edilince"
  connections ||--|{ connection_participants : "tam iki kişi"
  users |o--o{ connection_participants : ""
  connection_participants ||--o{ consent_records : ""
  family_trees |o--o{ consent_records : ""
  consent_records ||--o{ consent_exclusions : ""
  connections ||--o{ analysis_jobs : ""
  analysis_jobs ||--o{ tree_snapshots : ""
  analysis_jobs ||--o{ person_matches : ""
  person_matches ||--o{ match_confirmations : ""
  analysis_jobs ||--o| match_results : ""
  match_results ||--o{ match_paths : ""
  match_paths ||--o{ match_path_links : ""
```

### Kuralların uygulandığı yer

| Kural | Nerede |
|---|---|
| Başka ağacın kişisine bağ kurulamaz | Veritabanı: `(tree_id, id)` bileşik yabancı anahtar |
| Kişi kendi ebeveyni olamaz | Veritabanı |
| Bağlantıda en fazla iki kişi, kişi başına tek etkin rıza | Veritabanı |
| Bağlantı başına tek açık analiz | Veritabanı: kısmi benzersiz indeks |
| Soy döngüsü ve ikiden fazla biyolojik ebeveyn | Uygulama: ağaç satırı kilitlenip aynı işlemde kontrol edilir |
| Şüpheli yaş ve tarih | Uygulama: uyarı verir, engellemez |

Her ağaç değişikliği `family_trees.revision` değerini artırır. Tamamlanmış sonuç, snapshot'taki değerden farklıysa "güncel değil" olarak işaretlenir.

### Snapshot'a neler girer?

"Ben" kişisinden yukarı doğru en fazla 12 kuşak ata; ayrıca yakın akraba sinyali için ataların **ölmüş** eş ve çocukları. Notlar, belgeler, ağacın geri kalanı ve hariç tutulan bağlar girmez. Bir ataya yalnızca hariç tutulan bağ üzerinden ulaşılıyorsa o ata da girmez.

### Saklama süreleri

| Veri | Süre |
|---|---|
| Hesap, ağaç, kaynak, belge | Kullanıcı silene kadar; hesap silinince en geç 30 gün |
| Snapshot, eşleşme, sonuç, yol | Rıza geri çekilince erişim hemen kapanır, en geç 30 günde silinir |
| Yanıtlanmamış eşleşme onayı | 30 gün sonra analiz iptal edilir, verisi silinir |
| Kabul edilmemiş davet | Bitiş tarihinden 30 gün sonra |
| Rıza kaydı (aile verisi olmadan) | Öneri: 3 yıl; **hukukçu onaylamalı** |
| Denetim kaydı | 12 ay |
| Uygulama logu | 30 gün |
| Dışa aktarma dosyası | 7 gün |
| Bildirim | 90 gün |
| Idempotency anahtarı | 24 saat |
| Gönderilmiş outbox kaydı | 7 gün |
| Yedek | 30 gün |

Yedekten geri dönülürse `deletion_requests` ve iptal edilen bağlantılar yeniden uygulanmadan sistem açılmaz. Bunun için bu iki liste yedekten ayrı bir yerde de tutulur.

## 3. API sözleşmesi

Taban adres `/api/v1`. OpenAPI belgesi koddan üretilir, mobil istemci ondan oluşturulur.

### Ortak kurallar

- Kimlik: `Authorization: Bearer`. Hesap uçları dışında hepsi zorunlu kılar.
- Hata: RFC 9457 `application/problem+json`; sabit `code` alanı ve `traceId` içerir. Metni mobil uygulama `code` ile yerelleştirir.
- Listeler: `?cursor=&limit=` (varsayılan 50, en fazla 200); yanıt `{ items, nextCursor }`.
- Düzenleme çakışması: `ETag` ve `If-Match`; uyuşmazsa 412, başlık yoksa 428.
- `Idempotency-Key`: analiz başlatma, davet oluşturma ve dışa aktarmada zorunlu.
- Sahip olunmayan kaynak: 404. Böylece varlığı sızmaz.

### Uçlar

| Alan | Uçlar |
|---|---|
| Hesap (anonim) | `POST /account/register`, `/verify-email`, `/resend-verification`, `/forgot-password`, `/reset-password` |
| Kullanıcı | `GET PATCH DELETE /users/me` · `GET PUT /users/me/privacy` · `POST /users/me/exports` · `GET /users/me/exports/{id}` |
| Ağaç | `GET POST /trees` · `GET PATCH DELETE /trees/{id}` · `GET /trees/{id}/graph` · `PUT /trees/{id}/self` |
| Kişi | `GET POST /trees/{id}/persons` · `GET PATCH DELETE /persons/{id}` |
| İlişki | `POST /trees/{id}/parent-child-links` · `PATCH DELETE /parent-child-links/{id}` · `POST /trees/{id}/partnerships` · `PATCH DELETE /partnerships/{id}` |
| Kanıt | `GET POST /trees/{id}/sources` · `PATCH DELETE /sources/{id}` · `POST /citations` · `DELETE /citations/{id}` · `POST /documents` · `GET DELETE /documents/{id}` |
| Davet | `POST /invitations` · `POST /invitations/resolve`, `/accept`, `/decline` (token gövdede) · `DELETE /invitations/{id}` |
| Bağlantı | `GET /connections` · `GET /connections/{id}` · `GET /connections/{id}/consent-preview?treeId=` · `POST DELETE /connections/{id}/consent` |
| Analiz | `GET POST /connections/{id}/analyses` · `GET /analyses/{id}` · `GET /analyses/{id}/matches` · `POST /matches/{id}/confirm`, `/reject` · `GET /analyses/{id}/result` · `GET /analyses/{id}/evidence` |
| Bildirim | `GET /notifications` · `POST /notifications/{id}/read` |

`GET /trees/{id}/graph` parametreleri: `rootPersonId`, `up`, `down`. Yalnızca istenen kuşakların kişi ve bağlarını döndürür.

### Önemli davranışlar

**Kayıt ve parola sıfırlama:** E-posta kayıtlı olsun olmasın aynı 202 yanıtı döner.

**Rıza verme**

```json
POST /connections/{id}/consent
{ "treeId": "…", "textVersion": "2026-12", "excludedLinkIds": ["…"] }
```

**Analiz başlatma:** İki etkin rıza yoksa `409 consent_required`. "Ben" kişisi seçilmemişse `409 self_person_required`. Yalnızca isteği yapan kendi eksiğini ayrıntılı görür. Başarılıysa 202 ve `Location: /analyses/{id}`.

**Sonuç**

```json
{
  "outcome": "connected",
  "isOutdated": false,
  "livingRelativesNotCompared": true,
  "paths": [{
    "relationship": { "code": "cousin", "degree": 1, "removed": 0, "fullness": "full" },
    "pathClass": "biological",
    "evidenceLevel": "moderate",
    "commonAncestors": [{ "displayName": "John Smith", "recordSimilarity": 91, "coverage": 75 }],
    "you":   [{ "displayName": "Mary Smith" }],
    "other": [{ "displayName": null, "masked": "living_relative" }]
  }]
}
```

API ilişki adını metin olarak değil kod olarak döndürür. Mobil uygulama adı dile göre üretir (amca/dayı ayrımı için ara kişilerin cinsiyeti de gerekir; bilinmiyorsa "amca veya dayı" yazılır).

**Rızayı geri çekme:** `DELETE /connections/{id}/consent` tek işlemde bağlantıyı kapatır, açık analizi iptal eder ve silme tarihini yazar. Aynı isteğin tekrarı hata vermez.

## 4. Kimlik doğrulama

1. Mobil uygulama sistem tarayıcısında `/connect/authorize` adresini PKCE (S256) ile açar.
2. Kullanıcı e-posta, Google veya Apple ile girer.
3. Uygulama kodu token ile değiştirir ve cihazın güvenli deposunda saklar.

| Konu | Karar |
|---|---|
| Erişim token'ı | 10 dakika |
| Yenileme token'ı | Her kullanımda değişir; 30 gün kullanılmazsa, her durumda 90 günde biter. Eski token tekrar kullanılırsa oturum ailesi kapatılır |
| Dönüş adresi | Doğrulanmış `https` uygulama bağlantısı; özel şema kullanılmaz |
| Parola | En az 12 karakter, sızmış parola listesiyle kontrol; zorunlu karakter türü yok |
| Google/Apple e-postası mevcut hesapla aynı | Otomatik birleştirilmez; önce mevcut hesaba giriş istenir |
| Hassas işlem (silme, dışa aktarma, e-posta değiştirme) | Son 5 dakikada yeniden giriş gerekir |
| Hesap silme | Tüm token'lar hemen iptal edilir; Apple token'ı Apple tarafında da iptal edilir |

## 5. Yetkilendirme ve maskeleme

Her kullanım durumu kaynağı kullanıcıyla birlikte sorgular (`where id = … and owner_id = …`); "önce getir, sonra kontrol et" yapılmaz. Varsayılan ret.

| Kaynak | Sahip | Bağlantının diğer üyesi | Başkası |
|---|---|---|---|
| Ağaç, kişi, not, belge | Tam | Yok | Yok |
| Eşleşme adayı (ölmüş kişi) | Görür | Ad, tarih, yer | Yok |
| Yoldaki ölmüş kişi | Görür | Ad, tarih, yer, kaynak türü ve başlığı | Yok |
| Yoldaki yaşayan kişi | Kendi ağacından görür | "Yaşayan akraba" | Yok |
| Hariç tutulan bağ | Görür | Hiçbir iz | Yok |

Maskeleme tek bir sunucu bileşeninde yapılır; mobil uygulamaya gizli veri hiç gönderilmez. Yaşama durumu sonuç gösterilirken yeniden hesaplanır: kişi sonradan "yaşıyor" olarak düzeltilirse hemen maskelenir.

Yaşama durumu bilinmeyen kişi, doğumu 110 yıldan eski değilse veya doğum tarihi yoksa yaşıyor sayılır.

## 6. Tehdit modeli

| Tehdit | Örnek | Önlem | Test |
|---|---|---|---|
| Başkasının kaynağına erişim | Kişi kimliğini değiştirerek istek atmak | Sahiplikle sorgulama, 404 | Her uç için ikinci kullanıcıyla otomatik test |
| Tek taraflı karşılaştırma | Rıza olmadan analiz | İşlem içinde çift rıza kontrolü | Rızasız ve tek rızalı istek |
| Yarış durumu | Analiz sürerken rıza geri çekilir | Bağlantı satırı kilitlenip rıza yeniden kontrol edilir | Her aşamada iptal testi |
| Sahte ağaçla bilgi avlama | Tahmini atalar girip karşı ağacı yoklamak | Yalnızca davetle bağlantı; kullanıcı başına günde 5 analiz, bağlantı başına günde 2; adaylar iki tarafa da görünür | Sınır testi |
| Davet sızması | Bağlantının iletilmesi | Tek kullanım, 7 gün, özetlenmiş token; davet eden rızadan önce kabul edeni görür | Tekrar ve süre testi |
| Hesap ele geçirme | Parola denemesi | Hız sınırı, artan bekleme, sızmış parola kontrolü, yeni giriş e-postası | Sınır testi |
| Token çalınması | Yenileme token'ının kopyalanması | Dönen token ve tekrar kullanım tespiti | Eski token testi |
| Zararlı dosya | Sahte uzantı, zararlı PDF | İçerik imzası kontrolü, 20 MB sınırı, tarama bitmeden erişim yok, ayrı alan adından indirme | EICAR ve sahte tür testi |
| Log sızıntısı | İsim veya token'ın Sentry'ye gitmesi | İstek gövdesi loglanmaz, izin verilen alanlar listesi | Loglarda işaretli sahte veri arama |
| İçeriden erişim | Yöneticinin aile verisine bakması | Yönetim paneli yok; üretim erişimi kişiye özel ve kayıtlı | Süreç kontrolü |

**Kalan risk:** Sonucu gören kişi ekran görüntüsü alabilir. Rıza geri çekilince bu geri alınamaz; rıza ekranı bunu açıkça söyler.

### Hız sınırları (başlangıç)

Giriş: hesap ve IP başına 15 dakikada 10 · Kayıt: IP başına saatte 10 · Parola sıfırlama: hesap başına saatte 3 · Davet: günde 10 · Genel API: dakikada 120.

## 7. Şifreleme ve altyapı

- TLS 1.2 ve üzeri; HSTS.
- Veritabanı, yedek ve nesne deposunda disk şifrelemesi.
- Belgeler gizli depoda; indirme adresi 5 dakika geçerli.
- Gizli bilgiler üretimde barındırma sağlayıcısının gizli bilgi kasasında, yerelde repoya girmeyen `.env` dosyasında.
- AB bölgesinde barındırma. Sentry, e-posta ve depolama için de AB bölgesi seçilir.

## 8. Backend paketleri

2026-12-26'da NuGet üzerinden doğrulandı.

| Paket | Sürüm | Lisans |
|---|---|---|
| Microsoft.EntityFrameworkCore, Identity | 10.0.16 | MIT |
| Npgsql.EntityFrameworkCore.PostgreSQL | 10.0.4 | PostgreSQL |
| OpenIddict | 7.10.1 | Apache-2.0 |
| FluentValidation | 12.2.0 | Apache-2.0 |
| AWSSDK.S3 | 4.1.100.2 | Apache-2.0 |
| Sentry.AspNetCore | 7.1.0 | MIT |
| Testcontainers.PostgreSql | 4.17.0 | MIT |
| xunit.v3 | 4.0.4 | Apache-2.0 |

.NET 11 paketleri yayımlandı, ancak .NET 10 uzun süreli destek (LTS) sürümüdür; 10'da kalınır. `NetArchTest.Rules` paketinde lisans bilgisi görünmediğinden mimari testler için kullanılmadan önce incelenir.

## 9. Hukukçuya sorulacaklar

1. Kullanıcının girdiği yaşayan akrabalar için hukuki dayanak ve aydınlatma yükümlülüğü
2. KVKK kapsamında AB'ye veri aktarımı ve VERBİS kaydı gereği
3. Soy bilgisi ile din, etnik köken gibi özel nitelikli veri ilişkisi
4. Bir akrabanın "beni ağaçtan çıkarın" talebinin nasıl karşılanacağı
5. Rıza kaydının saklama süresi
6. 18 yaş beyanının yeterli olup olmadığı
7. Veri koruma etki değerlendirmesinin beta öncesi tamamlanması
