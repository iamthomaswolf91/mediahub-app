# MediaHub

Flutter kliens (Android és iOS) egy saját üzemeltetésű médiaszerverhez: filmek, sorozatok, e-könyvek, hangoskönyvek és fájlok egy appban. A szerver nem része ennek a tárolónak, nélküle az app nem használható.

A könyvkatalógus az [Open Library](https://openlibrary.org) nyilvános API-jából jön.

## Futtatás

```
cp lib/config_local.example.dart lib/config_local.dart   # ide írd a szervered címét
flutter pub get
flutter run
```

A cím fordításkor is megadható: `--dart-define=API_BASE=https://…`

A Dart-csomagnév, a csomagazonosító és a belépési séma történeti okból tér el az app nevétől.

## iOS-build Mac nélkül

A `.github/workflows/ios.yml` a GitHub macOS-gépén aláíratlan `.ipa` fájlt készít. Lépések: [docs/ios-telepites.md](docs/ios-telepites.md).
