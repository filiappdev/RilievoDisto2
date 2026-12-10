# Rilievo Disto — App Flutter, APK GitHub Actions & Firebase App Distribution

Questa cartella (`flutter_app/`) contiene l'applicazione Flutter nativa per Android.

## 1. Build APK automatica su GitHub Actions
Ad ogni push su `main` / `master` (o avvio manuale da **Actions -> Build Android APK (Flutter) -> Run workflow**):
1. Viene generato il file `flutter_app/build/app/outputs/flutter-apk/app-release.apk`.
2. L'APK è subito scaricabile nella sezione **Artifacts** (`rilievo-disto-apk`) della run su GitHub.

## 2. Upload automatico su Firebase App Distribution
Il workflow `.github/workflows/build_apk.yml` carica automaticamente l'APK anche su **Firebase App Distribution** non appena aggiungi questi 2 **Repository Secrets** su GitHub (**Settings -> Secrets and variables -> Actions -> New repository secret**):
- `FIREBASE_APP_ID`: l'App ID Android dalla Console Firebase (**Impostazioni progetto -> Le tue app -> Aggiungi app Android** con package `it.rilievodisto.rilievo_disto`, formato `1:...:android:...`).
- `FIREBASE_SERVICE_ACCOUNT`: l'intero contenuto JSON della chiave di un Service Account Google Cloud con ruolo **Firebase App Distribution Admin**.

*(Finché questi due secret non sono impostati, il workflow compila comunque l'APK senza errori e te lo mette a disposizione negli Artifacts di GitHub).*
