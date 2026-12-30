# Robotic Planet Remaster — Bilgi Havuzu (Knowledge Base)

Bu doküman, projenin tüm doğrulanmış orijinal oyun verilerini, tasarım kararlarını ve gelecek genişletme (remaster) planlarını tek bir kaynakta toplar.

---

## 1. Proje Stratejisi & Temel İlkeler
- **Öncelik:** Önce orijinal *Robotic Planet* (`com.simusphere.robotic`) oyununun temel mekaniklerini ve içeriğini eksiksiz çalışır hâle getirmek, ardından remaster'a özel eklemeleri (yeni robotlar, yeni mekanikler vb.) üzerine inşa etmek.
- **Görseller:** Şimdilik kod-çizim basit geometrik şekiller (placeholder) kullanılacak. Yeni görseller kullanıcı tarafından ürettirildikçe `res://assets/` altına eklenip entegre edilecek.
- **Hedef Platform & Motor:** Godot 4.2.1 (`gl_compatibility`), Android APK (GitHub Actions `.github/workflows/build_apk.yml` üzerinden legacy export).

---

## 2. Kaynaklar (12 Tür — Orijinal)
Fiziksel bin tabanlı ekonomi: Her kaynak birim olarak binaların output/input slotlarında tutulur ve robotlar tarafından tek tek taşınır.

| ID | Anahtar | Kod | İsim | Rol / İşlev |
|---|---|---|---|---|
| 0 | `water` | `W` | Water | Temel girdi / soğutucu |
| 1 | `stone` | `S` | Stone | Temel inşaat malzemesi |
| 2 | `crystal` | `C` | Crystal | İleri teknoloji bileşeni |
| 3 | `power` | `P` | Power | Birimler için tüketilebilir güç paketi |
| 4 | `iron` | `I` | Iron | Ham demir cevheri |
| 5 | `yellow_crystal` | `Y` | Yellow Crystal | Nadir özel kristal |
| 6 | `energy` | `E` | Energy | İşlenmiş elektrik enerjisi |
| 7 | `titanium` | `T` | Titanium | Yüksek dayanımlı ileri metal |
| 8 | `fuel` | `F` | Fuel | Motorlar/fabrikalar için yakıt |
| 9 | `asphalt` | `A` | Asphalt | Yol yapımı malzemesi |
| 10 | `uranium` | `U` | Uranium | Nükleer yakıt (nadir, ileri seviye) |
| 11 | `metal` | `M` | Metal | İşlenmiş demir — ana yapı malzemesi |

---

## 3. Orijinal Binalar ve Doğrulanmış İnşa Maliyetleri
*Kaynak: Decompile Source Extraction Report (`f.java` / `d.java` katalog yapıları).*

### 3.1. Madenler (5 Tür)
| Anahtar | Kod | İsim | İnşa Maliyeti | Üretim | Girdi | Output / Input Slot | HP | İnşa Süresi | Kilit Lv | İade | Not |
|---|---|---|---|---|---|---|---|---|---|---|---|
| `water_mine` | `W` | Water Mine | 2× Stone, 1× Metal | `water` | — | 8 / 0 | 9 | 12s | 1 | %33 | Su kaynakları üzerine kurulur |
| `stone_mine` | `S` | Stone Mine | 2× Stone | `stone` | — | 8 / 0 | 8 | 10s | 1 | %33 | Taş yatakları üzerine kurulur |
| `iron_mine` | `I` | Iron Mine | 3× Stone, 1× Metal | `iron` | — | 8 / 0 | 8 | 12s | 1 | %33 | Demir cevheri madeni |
| `yellow_crystal_mine` | `Y` | Yellow Crystal Mine | 4× Stone, 2× Metal | `yellow_crystal` | — | 6 / 0 | 8 | 15s | 2 | %33 | Nadir kristal sahaları |
| `power_mine` | `F` | Power Mine | 3× Stone, 2× Metal | `power` | — | 6 / 0 | 6 | 12s | 1 | %33 | Enerji sahası |

### 3.2. Fabrikalar & İstasyonlar (7 Tür)
*Kaynak: Decompile rapor + `robotic_planet_data.json`. Üretim zincirinin kritik darboğazları `metal_factory` ve `fuel_station`dır.*

| Anahtar | Kod | İsim | İnşa Maliyeti | Üretim | Girdi | Output / Input Slot | HP | İnşa Süresi | Kilit Lv | İade |
|---|---|---|---|---|---|---|---|---|---|---|
| `metal_factory` | `M` | Metal Factory | 5× Stone, 4× Metal, 2× Iron | `metal` | 1× Iron, 1× Fuel | 4 / 8 | 6 | 20s | 5 | %33 |
| `energy_station` | `E` | Energy Station | 4× Stone, 3× Metal, 2× Crystal | `energy` | 1× **Yellow Crystal**, 1× Iron | 4 / 8 | 6 | 18s | 2 | %33 |
| `fuel_station` | `R` | Fuel Station | 4× Stone, 3× Metal | `fuel` | 1× Power | 4 / 6 | 6 | 15s | 2 | %33 |
| `uranium_station` | `U` | Uranium Station | 8× Stone, 6× Metal, 4× Titanium | `uranium` | 1× **Yellow Crystal**, 1× Titanium | 2 / 6 | 6 | 25s | 5 | %20 |
| `crystal_station` | `C` | Crystal Station | 4× Stone, 3× Metal | `crystal` | 1× Stone | 4 / 6 | 6 | 16s | 2 | %33 |
| `titanium_station` | `T` | Titanium Station | 6× Stone, 5× Metal, 3× Iron | `titanium` | 1× Iron, 1× Fuel | 4 / 8 | 6 | 20s | 3 | %33 |
| `asphalt_station` | `A` | Asphalt Station | 3× Stone, 2× Metal | `asphalt` | 1× Stone, 1× Fuel | 4 / 6 | 6 | 15s | 6 | %33 |

> **Önemli Düzeltme Notu:** Mevcut `GameData.gd` içinde `energy_station` ve `uranium_station` girdisi yanlışlıkla `crystal` yazılmış; doğrusu `yellow_crystal` olacak (böylece `yellow_crystal_mine` üretimi gerçek zincire bağlanır).

### 3.3. Özel Yapılar (3 Tür)
| Anahtar | Kod | İsim | İnşa Maliyeti | Üretim | Output / Input Slot | HP | İnşa Süresi | Kilit Lv | İade |
|---|---|---|---|---|---|---|---|---|---|
| `storage` | `L` | Storage Facility | 4× Stone, 2× Metal | — (Depolama & dağıtım) | 0 / 16 | 10 | 18s | 1 | %33 |
| `research_lab` | `D` | Research Lab | 10× Stone, 8× Metal, 5× Crystal | `tech` (Teknoloji & birim yükseltme) | 0 / 4 | 7 | 24s | 6 | %20 |
| `hq` | `HQ` | Headquarters | — | — | 0 / 0 | 20 | 0s | 0 | %0 |

---

## 4. Robotlar

### 4.1. Orijinal 4 Standart Robot (Temel Sürüm)
*Kaynak: Decompile Source Extraction Report + `robotic_planet_data.json`. Ana üs veya robot fabrikasından üretilir.*

| Anahtar | Kod | İsim | Üretim Maliyeti | Üretim Süresi | Taşıma Hızı (Döngü) | Hız Çarpanı | Kapasite | Kilit Lv | Rol |
|---|---|---|---|---|---|---|---|---|---|
| `build` (Worker) | `G` | Worker / Build Robot | 2× Metal, 1× Power | 25 tick | — | 1.0 | 0 | 1 | Bina inşası, onarım (`LaborAgent`), engel temizleme |
| `transporter` | `B` | Transporter | 3× Metal, 2× Power | 30 tick | 30 tick (Normal) | 1.0 | 1 | 1 | Standart kaynak taşıma (Lojistik) |
| `heavy_transporter` | `H` | Heavy Transporter | 6× Metal, 4× Fuel, 2× Crystal | 10 tick *(eski kodda 40)* | 10 tick (Hızlı) | 2.0 | 1 | 3 | Gelişmiş, çok hızlı lojistik |
| `scout` | `M` | Scout | 2× Metal, 2× Power | 15 tick *(eski kodda 20)* | Yüksek Hız | 3.0 | 0 | 2 | Harita keşfi (Sis açma / Fog of War) |

### 4.2. Remaster / Genişletme Robotları (5 Konsept — Temel Sürümden Sonra)
*Not: Orijinal decompile kodda bulunmamaktadır; temel oyun tamamlandıktan sonra eklenecek konsept birimlerdir.*

| Anahtar | Kod | İsim | Taslak Rol | Taslak Hız / Süre | Kapasite / HP | Kilit Lv |
|---|---|---|---|---|---|---|
| `saw` | `S` | Saw Robot | Haritadaki engelleri (orman/kaya) temizleme | Orta (25 tick) | Kapasite: 2 | 2 |
| `road` | `R` | Road Robot | Yol (TrafficNode) ağını otomatik döşeme, Asphalt taşıma | Yavaş (35 tick) | Kapasite: 5 Asphalt | 6 |
| `farm` | `F` | Farm Robot | Organik kaynak üretimi / su döngüsü desteği | Orta (30 tick) | Kapasite: 3 | 4 |
| `battle` | `X` | Battle Robot | Üs ve konvoy savunması, savaş birimi | Yüksek (15 tick) | HP: 20 | 5 |
| `drill` | `D` | Drill Robot | Derin yeraltı kaynaklarına (Uranium, Titanium) sondaj | Çok Yavaş (50 tick) | Kapasite: 8 | 5 |

---

## 5. Oyun Mekanikleri & Sistem Notları
*Kaynak: Decompile analizleri ve eski `GameData.gd` taslak dokümantasyonu.*

- **Üretim Döngüsü:** Taban döngü `3000 ms` (3 saniye). %100 verimlilikte dakikada maks. 20 birim.
- **Verimlilik Formülü:** `Success_Delivery / (Success_Delivery + Wait_Time)`. HUD grafikleri için son `50` döngü (`efficiency_history_buffer`) tutulur.
- **İnşaat Aşamaları:** `Skeleton -> Construction -> Complete`. Worker (`build`) robotu tamir işini de üstlenir.
- **Yıkım İadesi:** Standart binalar `%33` (`0.33`), özel/ileri binalar (`uranium_station`, `research_lab`) `%20` (`0.20`).
- **Yol & Yerleştirme:**
  - Robotlar yalnızca yol ağı (`TrafficNode` / `ROAD`) üzerinde hareket eder; yol döşeme aracı A→B iki nokta seçerek engellerin ve binaların etrafından yol çeker.
  - Orijinalde 1 tile içinde 4 sub-tile yapısı ve engel tipleri (`Rocks`, `Craters`, `Existing Buildings`) bulunur.
  - Harita boyutu: Min `32`, Varsayılan `56`, Maks `76`.
- **Gerçek Oynanış Döngüsü (Ana Bina / Maden Robotu / Taşıyıcı Akışı):**
  - **Ana Bina (HQ) Merkez Rolü:** Tüm işi biten, boşta kalan veya bağlı olduğu binası yıkılan robotlar yolları kullanarak **Ana Binaya (HQ) dönüp bekler**. HQ aynı zamanda taşıyıcıların kaynak getirdiği ana depo merkezidir.
  - **Maden Binası & Madenci (Mining) Robot Akışı:**
    1. Maden binası inşa edildiğinde Ana Binadan (HQ) bir **madenci robot** çıkıp yolları kullanarak çalışacağı maden binasına gider.
    2. Maden binasının yakın çevresinde uygun doğal maden/kaynak yatağı varsa oraya gidip kazar ve çıkardığı kaynağı **kendi maden binasına depolar**.
    3. **Transporter robotlar**, yolları kullanarak maden binalarındaki kaynakları **Ana Binaya (HQ)** veya ihtiyacı olan fabrikalara/depolara taşır.
    4. Maden binası yıkılırsa veya bölgedeki iş biterse madenci robot yolu kullanarak **HQ'ya geri döner**.
- **Hız Seçenekleri:** `0.0` (Pause), `1.0`, `2.0`, `4.0`.
- **Denge Referansları (Eski Taslaktan Not):**
  - Oyuncu başı maks. birim: `50`, maks. bina: `30`, varsayılan görüş menzili: `5.0` tile, pathfinding cache: `256`.
  - AI zorluk çarpanları: `easy` (0.8 kaynak / 0.7 inşa / 30s saldırı), `normal` (1.0 / 1.0 / 20s), `hard` (1.3 / 1.2 / 15s).
- **Ses & Müzik Yuvaları (Gelecek Aşama):**
  - SFX: `unit_move`, `unit_attack`, `unit_death`, `building_place`, `building_complete`, `building_destroy`, `resource_collect`, `menu_click`, `victory`, `defeat`.
  - Müzik: `menu`, `gameplay`, `battle`.
- **Planlanan Sistem Mimarisi (Eski `GameManager.gd` taslağından):**
  - Modüller: `MapSystem`, `ResourceManager`, `UnitManager`, `BuildingManager`, `AIPlayer`, `UIManager` (HUD), `AudioManager`.
  - **Save / Load Tasarımı:** `user://saves/slot_<N>.robotic` dosyaları (`timestamp`, `map_size`, `ai_difficulty`, `map_seed`, `resources`, `units`, `buildings` durumlarının serileştirilmesi).
  - **Kazanma / Kaybetme:** Player HQ yıkılırsa `game_lost`, AI HQ yıkılırsa `game_won` → oyun duraklatılır ve sonuç sinyali/sesi tetiklenir.
  - *(Uygulama Notu: Hız kontrolü için `Engine.time_scale` yerine sistemlere `scaled_delta` geçmek kamera/UI akıcılığını korur.)*
- **Orijinal Java Kaynak Referansı (`robotic_planet_data.json` & decompile):**
  - Paketler: `com.simusphere.robotic` (`RoboticPlanetActivity`, `CrashActivity`, `RoboticReceiver`), `pka.util.ai.search.grid` (`GridPath`, A* grid arama, `XYNONE` geçersiz koordinat), `pka.android.opengl.texture` (`Subtexture`, `QuadSubtexture`).
  - **Tile-Locking:** Bina yerleştirilirken ilgili karo (ve gerekirse komşu alt karolar) kilitlenir; `TrafficNode` yol bağlantısı zorunludur.
  - **Kaynak ID Doğrulaması:** `Energy Station` = `(5, 4) -> 6` (`yellow_crystal` + `iron` -> `energy`), `Uranium Station` = `(5, 7) -> 10` (`yellow_crystal` + `titanium` -> `uranium`), `Metal Factory` = `(4, 8) -> 11`, `Titanium Station` = `(4, 8) -> 7`, `Asphalt Station` = `(1, 8) -> 9`, `Crystal Station` = `(1) -> 2`, `Fuel Station` = `(3) -> 8`.

- **Orijinal Ekran Görüntülerinden Doğrulanan Kritik Sistemler (Base, Robot Factory, Charging Station):**
  - **Ana Üs (`Base` / `HQ`) & Başlangıç Robotları:**
    - Başlangıçta HQ'daki robot sayısı ve çeşidi, o seviyenin zorluğuna ve o dünyanın baskın elementlerine göre belirlenir (ücretsiz sınırsız robot spawn edilmez).
    - Base panelinde mevcut 7 robot türü sayısı (`Transporter`, `Build`, `Saw`, `Drill`, `Farm`, `Battle`, `Road`), `Available Space` doluluk çubuğu ve 12 kaynak türü stoğu (`STORAGE`) görünür.
    - **Base İstasyonu (Depo):** Toplanan kaynakların/madenlerin biriktirilmesi ve dağıtılması için ek depolama binası.
  - **Robot Factory (Robot Üretimi — Zorunlu Bina):**
    - Yeni robot **yalnızca `Robot Factory` kurulduğunda** üretilebilir (HQ tek başına ücretsiz robot üretmez).
    - **Reçete:** `1× Microchip + 1× Metal → 1× Robot` (`Inbound` 8 slot, `Production Orders` robot sipariş kuyruğu, `Outbound` 4 slot).
    - **Microchip Üretim Zinciri:** `Crystal` + `Ore (Iron)` maden istasyonları → `Drill / Mining` robotların bunları toplaması → `Microchip Factory` (`1× Crystal + 1× Ore → 1× Microchip`) → `Robot Factory`.
    - Fabrika panelinde `Workload` (verimlilik), `Armor`, `Inbound`, `Production Orders`, `Outbound` bölümleri bulunur.
  - **Charging Station (Şarj İstasyonu):**
    - Robotların pil/şarjı vardır; çalıştıkça azalır.
    - Şarjı kritik seviyeye düşen robot, dolum için yollar üzerinden **Charging Station**'a uğrayıp şarj olduktan sonra görevine devam eder.
  - **Orijinal Sekmeli İnşa Menüsü:** `Resources` (`Granite`, `Wood`, `Ore`, `Crystal`, `Oil Rig`, `Farm`), `Factories` (`Cement`, `Metal`, `Microchip`, `Ammunition`, `Robot Factory`, `Refinery`, `Missile`, `Asphalt`), `Battle`, `Other` (`Base`, `Charging Station`, vb.).

---

## 6. Kalan Tasarım Kararları & Sonraki Adımlar
- [x] 12 kaynak türü ve ID eşlemeleri doğrulandı
- [x] 14 bina inşa maliyeti ve tüm üretim reçeteleri doğrulandı
- [x] Robot üretim akışı netleşti: `Robot Factory` (`Microchip + Metal`), `Microchip Factory` (`Crystal + Ore`)
- [x] `Charging Station` (robot pil/şarj) ve `Base Station` (depo) rolleri netleşti
- [x] Seviye bazlı başlangıç robot filosu (sınırsız spawn yok) kuralı netleşti
- [ ] Bölüm / Dünya (`LevelData`) hedefleri, zorluk-robot dağılımı ve `Mission Code` sistemi
- [ ] Araştırma (`research_lab`) teknoloji ağacı ve etkileri
- [ ] Düşman AI & savaş (`Battle` sekmesi, `Ammunition` / `Missile` / `Battle Robot`)
- [ ] Yeni görsel asset'ler hazır olduğunda `res://assets/` entegrasyonu


