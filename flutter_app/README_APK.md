# Rilievo Disto — App Flutter, APK GitHub Actions & Firebase App Distribution

Questa cartella (`flutter_app/`) contiene l'applicazione Flutter nativa per Android.

## 1. Build APK automatica su GitHub Actions
Ad ogni push su `main` / `master` (o avvio manuale da **Actions -> Build & Distribute Android APK (Firebase) -> Run workflow**):
1. Viene generato il file `flutter_app/build/app/outputs/flutter-apk/app-release.apk` con `--build-number` incrementale.
2. L'APK è scaricabile nella sezione **Artifacts** (`rilievo-disto-apk`) della run su GitHub.

## 2. Pubblicazione automatica su Firebase App Distribution
Il workflow `.github/workflows/build_apk.yml` pubblica automaticamente l'APK su **Firebase App Distribution** nel progetto **`rilievo-disto-app`** (Project Number `925142833898`) appena imposti questi **Repository Secrets** su GitHub (**Settings -> Secrets and variables -> Actions -> New repository secret**):

1. **`FIREBASE_APP_ID`** *(obbligatorio)*:
   - Apri Firebase Console -> progetto **`rilievo-disto-app`** -> **Impostazioni progetto -> Le tue app -> Aggiungi app Android**.
   - Inserisci come nome pacchetto: `com.example.rilievo_disto`.
   - Copia l'**ID app** generato (formato `1:925142833898:android:...`).
2. **`FIREBASE_SERVICE_ACCOUNT`** *(obbligatorio)*:
   - In Google Cloud Console (progetto **`rilievo-disto-app`**) -> **IAM e amministrazione -> Account di servizio**, crea un account di servizio con ruolo **Amministratore distribuzione app Firebase** (`roles/firebaseappdistro.admin`).
   - Genera una chiave **JSON** e incolla l'intero contenuto del file JSON nel secret `FIREBASE_SERVICE_ACCOUNT`.
3. **`FIREBASE_TESTER_GROUPS`** (o `FIREBASE_TESTERS_GROUP`, *opzionale*, in Secrets o Variables):
   - Alias esatto del gruppo tester creato in **Firebase Console -> App Distribution -> Tester e gruppi** (es. `testers`, senza spazi o virgole finali), oppure specificabile manualmente al lancio con `workflow_dispatch`.
4. **`FIREBASE_TESTERS`** (*opzionale*, in Secrets o Variables):
   - Elenco di email tester separate da virgola.

## 3. Firma Release Android (Keystore)
Per firmare l'APK con una chiave di release coerente tra un aggiornamento e l'altro, aggiungi anche questi **Repository Secrets**:
- `ANDROID_KEYSTORE_BASE64`: il file keystore `.jks` / `.p12` codificato in Base64 su una riga.
- `ANDROID_KEYSTORE_PASSWORD`: la password del keystore (usata anche come password della chiave, salvo impostare separatamente `ANDROID_KEY_PASSWORD`).
- `ANDROID_KEY_ALIAS`: l'alias della chiave (es. `rilievo-disto`).

*(Se i secret del keystore o di Firebase non sono ancora impostati, il workflow compila comunque l'APK senza fallire e lo carica negli Artifacts).*
