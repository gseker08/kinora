# 0002: Kimlik doğrulama için ASP.NET Core Identity ve OpenIddict

Durum: kabul edildi, 2026-12-26

**Karar:** Kimlik sunucusu uygulamanın içinde çalışır; mobil uygulama Authorization Code + PKCE kullanır.

**Gerekçe:** Kullanıcı verisi bizde kalır, .NET ile uyumludur, lisansı Apache-2.0'dır. **Sonuç:** Güvenlik güncellemeleri bizim sorumluluğumuzdadır.
