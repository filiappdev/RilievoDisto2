# Rilievo Disto

Applicazione Flutter nativa (Dart 3) per rilievi sul campo con distanziometro laser Leica DISTO (Classic e D5), schema vani, editor CAD in scala, planimetria multi-piano ed esportazione AutoCAD DXF, Excel, CSV, JSON, Python e ZIP.

## Funzionalità principali

- **Acquisizione Esterno / Puntuale**: Scatto o selezione foto display DISTO, lettura/estrazione misura, doppia planimetria (`PLAN 1` / `PLAN 2`) con pin georeferenziati e mirini collimati `DA` / `A` calibrabili (`Posizione X/Y`, `Scala`, `Angolo`).
- **Rilievo Interno Planimetrico**: Gestione multipiano e multivano, schizzo interattivo a mano libera o su foto con lente d'ingrandimento 2.8x, catena misure parziali/aperture/serramenti, verifica squadro e diagonali con solver ai minimi quadrati, editor CAD in scala (`ScaledPlanEditorModal`) e assemblaggio planimetria generale con calamita magnetica (`FloorPlanAssemblyPane`).
- **Archivio Cantieri & Persistenza Locale**: Gestione progetti multipli offline-first (`SharedPreferences` + file system locale), chiusura/riapertura cantieri e riepilogo in tabella.
- **Esportazione Completa**: Condivisione nativa di **AutoCAD DXF**, **Excel (.xlsx)** con immagini e planimetrie integrate, **CSV**, **JSON**, **Script Python (.py)** e **pacchetto ZIP completo**.

## Comandi Flutter

```bash
flutter pub get
flutter analyze
flutter test
flutter build apk --release
```

Vedi `README_APK.md` per i dettagli sulla build automatica e distribuzione su Firebase App Distribution tramite `.github/workflows/build_apk.yml`.
