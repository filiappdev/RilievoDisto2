# Rilievo Disto

Applicazione web React + TypeScript per rilievi sul campo con distanziometro laser Leica DISTO (Classic e D5).

## Funzionalità principali

- **Acquisizione misura & OCR display**: Acquisizione foto da fotocamera browser o galleria, pre-elaborazione contrasto dedicata per `DISTO Classic` e `DISTO D5` ed estrazione automatica della misura tramite Tesseract.js (`Leggi OCR`).
- **Dettatura vocale (it-IT)**: Inserimento vocale tramite Web Speech API per i campi `Misura da punto`, `A punto` e `Note`, più copia rapida dell'ultimo `A punto`.
- **Mirino collimato interattivo (DA / A)**: Acquisizione live con mirino trascinabile oppure calibrazione di precisione (`Posizione X`, `Posizione Y`, `Scala`, `Angolo`) con salvataggio dell'immagine collimata e conservazione del file originale per modifiche successive.
- **Persistenza locale**: Salvataggio automatico su IndexedDB (punti e foto) e `localStorage` (cantiere, modello DISTO, tema chiaro/scuro).
- **Esportazione completa**: Generazione e download diretto di file **Excel (.xlsx)**, **CSV (.csv)** e **pacchetto ZIP completo** (`CSV + JSON + XLSX + cartella foto/`).

## Avvio locale

```bash
npm install
npm run dev
```

L'applicazione viene eseguita su `http://localhost:3000`.

## Build e verifica

```bash
npm run build
npm run lint
```
