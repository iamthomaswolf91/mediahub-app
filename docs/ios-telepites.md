# iOS-build és telepítés Windowsról, ingyen

## 1. Build indítása

1. Nyisd meg a tároló **Actions** fülét, balra **iOS build**.
2. **Run workflow** → zöld **Run workflow** gomb.
3. Várd meg a zöld pipát. A nyilvános tárolónál ez ingyenes.

Parancssorból: `gh workflow run ios.yml`

## 2. Az `.ipa` letöltése

Kattints a zöld futásra, és a lap alján, az **Artifacts** résznél töltsd le a `MediaHub.ipa` fájlt. Ehhez be kell jelentkezni a GitHubra. A fájl 14 napig érhető el, utána új build kell.

Ez a fájl aláíratlan: közvetlenül nem telepíthető, a következő lépés programja írja alá a te Apple ID-ddal.

## 3. Telepítés az iPhone-ra

Válassz egyet. Mindkettő ingyenes Apple ID-val működik. Az Apple ID jelszavát csak te írd be, a program saját ablakába. Aki nem a fő fiókját használná, külön Apple ID-t is létrehozhat erre.

### A) Sideloadly (egyszerűbb)

1. Telepítsd az iTunes és az iCloud **webes** (Apple-oldalról letöltött, nem Microsoft Store-os) változatát, majd a Sideloadlyt a <https://sideloadly.io> oldalról.
2. Kösd a telefont USB-kábellel a géphez, és a telefonon koppints a **Megbízom** gombra.
3. Húzd a `MediaHub.ipa` fájlt a Sideloadlyba, írd be az Apple ID-dat, majd **Start**.

### B) AltStore Classic

1. Telepítsd az iTunes **Microsoft Store-os** változatát és az AltServert a <https://altstore.io> oldalról.
2. Az AltServer ikonjánál: **Install AltStore** → a telefonod.
3. Másold a `MediaHub.ipa` fájlt a telefonra, és az AltStore-ban **My Apps** → **+**.

### Első indítás előtt a telefonon

1. **Beállítások → Általános → VPN és eszközkezelés** → a saját Apple ID-d → **Megbízom**.
2. **Beállítások → Adatvédelem és biztonság → Fejlesztői mód** → bekapcsolás, majd újraindítás. Ez a kapcsoló csak az app telepítése után jelenik meg.

## Korlátok ingyenes Apple ID-val

- Az app **7 nap** után lejár, ilyenkor újra alá kell írni. Mindkét program tudja automatikusan, ha a gép be van kapcsolva és eléri a telefont. Az adataid megmaradnak, ha nem törlöd az appot.
- Egyszerre legfeljebb **3** ilyen app lehet a telefonon.

## Hibák

| Jelenség | Teendő |
|---|---|
| „The job was not acquired by Runner” vagy sokáig sorban áll | A GitHubnál nincs szabad gép: indítsd újra, a **Run workflow** ablakban a másik géptípussal |
| „Hiányzik az API_BASE titok” | Tároló → Settings → Secrets and variables → Actions → `API_BASE` = a szerver címe |
| Az app nem indul, „nem megbízható fejlesztő” | A fenti **Megbízom** lépés kimaradt |
| Egy hét után nem nyílik meg | Lejárt: telepítsd rá újra ugyanazt az `.ipa` fájlt |
