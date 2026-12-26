# Mimari 1. Bölüm: Kapsam, Mimari, Riskler

Durum: **onay bekliyor**. Kaynak: `docs/master-prompt.txt`. Şartnameden ayrılan her nokta 2. başlıkta yazılıdır.

## 1. MVP kapsamı

Tek ana akış: *iki kişi kaydolur → ağaçlarını kurar → biri diğerini davet eder → ikisi de rıza verir → eşleşmeleri onaylar → akrabalık yolunu ve kanıtını görür → isteyen rızasını geri çeker.*

| Alan | MVP | Sonra |
|---|---|---|
| Hesap | E-posta, Google, Apple, doğrulama, parola sıfırlama, silme, dışa aktarma | |
| Ağaç | Kişi, ilişki, kaynak, belge (görsel/PDF) | GEDCOM, çoklu düzenleyici |
| Bağlantı | Davet, rıza, analiz, eşleşme onayı, sonuç, iptal | |
| Bildirim | Uygulama içi, e-posta | Push |
| Veri kaynağı | Kullanıcının girdikleri | Wikidata, FamilySearch, lisanslı veri |
| Gelir | Yok; beta ücretsiz | Abonelik, tek seferlik rapor |

## 2. Şartnamede bulunan çelişkiler ve öneriler

### 2.1 Ortak atası yaşayan kişiler bulunamaz
Eşleşme onayında yalnızca ölmüş kişiler öneriliyor. Ortak anne babası ya da büyükanne/büyükbabası hayatta olan kardeş ve kuzenler bu yüzden bulunamaz.

**Öneri:** MVP'de kural korunur. Sonuç ekranı "Yaşayan kişiler karşılaştırılmadı; yakın bir akrabalık bu yüzden görünmüyor olabilir" der. Daha eski bir ortak ata eşleşirse yol bulunur ama gerçekte daha yakın bir bağ olabilir; aynı uyarı orada da gösterilir. Alternatif: iki kullanıcının da kendi ağacında açıkça seçtiği yaşayan kişiyi eşleştirmek; bu, hukuki görüş gerektirir.

### 2.2 Gizlenen bağ ile "eksik veri" listesi
Hassas bir bağ karşı tarafa iz bırakmadan hariç tutulmalı, sonuç ise eksik veriyi göstermeli.

**Öneri:** Hariç tutulan bağ snapshot'a hiç girmez. Yalnızca ağacın sahibi "Hariç tuttuğun bilgiler sonucu etkileyebilir" uyarısını görür. Karşı taraf her sonuçta aynı genel notu görür: "Sonuç yalnızca paylaşılan bilgilere dayanır."

### 2.3 Maskeleme yolun yapısını gizlemez
"Yaşayan akraba" isimsizdir, ancak yol o kişinin varlığını ve kuşağını gösterir.

**Öneri:** Kabul edilir; rıza ekranında açıkça yazılır.

### 2.4 Sürümler
npm'deki en yeni sürümler Expo ile uyumlu sürümler değildir. Expo'nun kendi listesi esas alınır (2026-12-26'da kontrol edildi):

| Paket | npm'de en yeni | Kullanılacak (Expo 58) |
|---|---|---|
| expo | 58.1.5 | ~58.1.5 |
| react-native | 0.89.1 | 0.88.2 |
| typescript | 7.1.2 | ~6.0.3 |
| react-native-reanimated | 4.9.0 | 4.7.1 |
| react-native-svg | 15.16.2 | 15.16.0 |

NuGet sürümleri ve lisansları **doğrulanmadı**; Sprint 1'de paket sabitlenmeden önce kontrol edilir.

## 3. Sistem mimarisi

```mermaid
flowchart TB
  M[Mobil: Expo] -->|HTTPS, OIDC + PKCE| A[Kinora.Api]
  A --> P[Kinora.Application]
  W[Kinora.Worker] --> P
  P --> D[Kinora.Domain]
  P --> K[Kinora.KinshipEngine]
  A -. kayıt .-> I[Kinora.Infrastructure]
  W -. kayıt .-> I
  I -->|arayüzleri uygular| P
  I --> DB[(PostgreSQL)]
  I --> S[(Nesne deposu)]
  I --> E[E-posta sağlayıcısı]
```

Api ve Worker ayrı süreçlerdir ama aynı kod tabanını ve veritabanını paylaşır.

### Bağımlılık kuralları (mimari testlerle denetlenir)
- `Domain` ve `KinshipEngine` hiçbir projeye bağlı değildir. `Application`, varlıkları motorun girdi modeline çevirir.
- `KinshipEngine` veritabanı, ağ ve saat kullanmaz. "Bugün" bilgisi girdi olarak verilir.
- Yetki kontrolü `Application` katmanındadır; Api ve Worker aynı kuraldan geçer.

### Analiz akışı

```mermaid
sequenceDiagram
  participant A as Kullanıcı A
  participant API
  participant DB as PostgreSQL
  participant W as Worker
  participant B as Kullanıcı B
  A->>API: Davet oluştur
  B->>API: Kabul et, rıza ver
  A->>API: Rıza ver, analiz başlat
  API->>DB: Snapshot + iş (tek işlem)
  API-->>A: 202 + durum adresi
  W->>DB: İşi al, rızayı kontrol et
  W->>DB: Eşleşme adaylarını yaz
  A->>API: Adayları onayla / reddet
  B->>API: Adayları onayla / reddet
  W->>DB: Rızayı yeniden kontrol et, sonucu yaz
```

Rıza, iş alınırken ve sonuç yazılırken aynı işlem içinde tekrar kontrol edilir. Böylece analiz sürerken geri çekilen rıza sonuç üretmez.

## 4. Temel kararlar

| Karar | Gerekçe | Bedeli |
|---|---|---|
| Modüler monolit | Küçük ekip, tek işlem sınırı | Modül sınırları testle korunmalı |
| İş kuyruğu PostgreSQL'de (`FOR UPDATE SKIP LOCKED`) | Snapshot ve iş aynı işlemde yazılır; ek servis yok | Çok yüksek hacme uygun değil; beta için yeterli |
| Kişi tek ağaca ait | Sahiplik ve gizlilik net | Aynı birey birden çok kez kayıtlı olur |
| Yalnızca iki ilişki türü saklanır | Çelişen veri oluşmaz | Kardeş, kuzen vb. hesaplanmalı |
| Değişmez snapshot | Sonuç tekrar üretilebilir, rıza kapsamı kesin | Ek depolama ve silme işi |
| ASP.NET Core Identity + OpenIddict | Veri bizde kalır, .NET ile uyumlu | Güvenlik bakımı bize ait; alternatif yönetilen bir servis |
| Graf veritabanı yok | 12 kuşaklık gezinme bellekte yapılır | Küresel graf araması gerekirse yeniden değerlendirilir |

## 5. Repo yapısı

```text
kinora/
├─ backend/
│  ├─ src/
│  │  ├─ Kinora.Api/
│  │  ├─ Kinora.Application/
│  │  ├─ Kinora.Domain/
│  │  ├─ Kinora.Infrastructure/
│  │  ├─ Kinora.KinshipEngine/
│  │  └─ Kinora.Worker/
│  ├─ tests/
│  │  ├─ Kinora.KinshipEngine.Tests/
│  │  ├─ Kinora.Application.Tests/
│  │  ├─ Kinora.Api.IntegrationTests/
│  │  └─ Kinora.Architecture.Tests/
│  └─ Kinora.slnx
├─ mobile/            Expo uygulaması
│  └─ src/            app, features, components, theme, i18n, api
├─ infra/             docker-compose ve Dockerfile'lar
├─ docs/
│  ├─ architecture/
│  ├─ decisions/
│  └─ STATUS.md
└─ .github/workflows/
```

Tek repo: API sözleşmesi ve mobil istemci aynı değişiklikte güncellenir.

## 6. Riskler

| # | Risk | Olasılık | Etki | Önlem |
|---|---|---|---|---|
| 1 | Betada çoğu çift bağlantı bulamaz | Yüksek | Yüksek | Geniş aile veya aynı köyden gruplarla beta; bağlantısız da faydalı ağaç deneyimi |
| 2 | Yanlış kişi eşleşmesi | Orta | Yüksek | Kesinlik öncelikli eşik, iki taraflı onay, etiketli sentetik veri |
| 3 | Üçüncü kişilerin verisi (KVKK/GDPR) | Yüksek | Yüksek | Maskeleme, veri azaltma, beta öncesi hukukçu görüşü |
| 4 | Evlatlık gibi hassas bilginin açığa çıkması | Orta | Yüksek | Karşılaştırma öncesi uyarı, iz bırakmadan hariç tutma |
| 5 | Kullanıcı üç kuşak veri girmekten sıkılır | Yüksek | Yüksek | Hızlı giriş, sonraki en iyi adım, GEDCOM'un beta sonrası ilk iş olması |
| 6 | Kimlik sunucusunu kendimiz işletmek | Orta | Yüksek | Hazır kütüphane, güvenlik testleri, hız sınırı |
| 7 | Büyük ağacın telefonda yavaşlaması | Orta | Orta | Görünür alanı çizme, 500 kişiyle erken ölçüm |
| 8 | MVP kapsamının büyümesi | Yüksek | Orta | Şartnamenin 3. maddesi sınırdır |

## 7. Açık sorular

Onay için yanıt gerekenler:

1. **Yaşayan ortak ata (2.1):** Öneri, MVP'de karşılaştırmamak.
2. **Kimlik doğrulama:** Öneri, OpenIddict.
3. **Barındırma ve veri bölgesi:** Öneri, AB bölgesi. Türkiye'deki kullanıcıların verisinin yurt dışına aktarımı KVKK açısından hukukçuya sorulmalı.

Beta öncesine kadar bekleyebilenler:

4. Apple Developer ve Google Play hesapları kimin adına açılacak?
5. E-posta sağlayıcısı hangisi olacak?
6. Marka adı ve alan adı uygunluğu araştırıldı mı?
