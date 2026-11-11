# Cove

MacBook çentiği (notch) için kişisel yardımcı: müzik, sistem durumu, bildirimler, Bluetooth cihazları, denetim masası, pano geçmişi, Beyin'e hızlı not ve disk temizliği.

## Derleme (Xcode gerekmez)

```bash
./scripts/build-app.sh          # build/Cove.app üretir
./scripts/build-app.sh --kur    # /Applications/Cove.app'e kurar ve başlatır
```

İmza: ilk kurulumda bir kez `./scripts/imza-kur.sh` çalıştır (kalıcı kendinden imzalı sertifika; izinler derlemeler arasında korunur).
Simge: `./scripts/simge-uret.sh` → `Resources/Cove.icns`.

## Modüller
- `Sources/Cove` — uygulama, notch, menü çubuğu, ayarlar paneli
- `CoveSystem` CPU/RAM/disk · `CoveMedia` müzik/takvim/hava · `CoveExport` Premiere/AME export takibi
- `CoveDevices` Bluetooth · `CoveControls` ses/parlaklık/Wi‑Fi · `CoveNotify` bildirimler
- `CoveExtras` pano, kamera/mikrofon, hızlı not · `CoveCleaner` temizlik (yalnız Çöp'e taşır)

Temizlik kuralları kısmen Purge'den (MIT) uyarlanmıştır. Tasarım Sapphire'dan esinlenmiştir; kod kopyalanmamıştır.
