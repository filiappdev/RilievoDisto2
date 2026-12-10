# Rilievo Disto — App Flutter & Generazione APK

Questa cartella (`flutter_app/`) contiene l'applicazione Flutter nativa completa per Android con:
- Gestione multi-cantiere, GPS (`geolocator`) e tema chiaro/scuro persistente (`shared_preferences`).
- Rilievo **Interno Planimetrico** con schizzo a mano / foto vano da fotocamera o galleria (`image_picker`), aggiunta/rimozione vertici e diagonali suggerite.
- **Solver ai minimi quadrati (Levenberg-Marquardt)**, calcolo superficie/perimetro/angoli e controllo squadro.
- **Editor CAD in scala** con muri a doppia linea (default `0.30 m`), drag & drop magnetico di Porte e Finestre, memoria quote, ribaltamento cerniera/verso porta e quote cliccabili (`Spalletta SX`, `Pilastrino`, `Spalletta DX`).
- **Planimetria Multi-Piano** con calamita intelligente (`Porta ↔ Porta`, `Spigolo ↔ Spigolo`), carta lucido piano sottostante e spostamento in blocco dell'intero piano.
- **Export DXF AutoCAD** (`AC1015`), CSV, JSON e pacchetto ZIP condivisibile su smartphone (`share_plus`).

## Compilazione APK in locale (per il collega)
```bash
cd flutter_app
flutter create --platforms=android --org it.rilievodisto .
flutter pub get
flutter build apk --release
```
L'APK finale verrà generato in:
`flutter_app/build/app/outputs/flutter-apk/app-release.apk`

> **Nota permessi Android**: Dopo `flutter create --platforms=android .`, verificare in `android/app/src/main/AndroidManifest.xml` la presenza di `CAMERA` e `ACCESS_FINE_LOCATION` (il workflow automatico GitHub Actions `.github/workflows/build_apk.yml` li inserisce già automaticamente e produce l'APK pronto al download negli Artifacts).
