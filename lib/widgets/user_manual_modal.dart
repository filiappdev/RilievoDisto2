import 'package:flutter/material.dart';
import '../models/survey_models.dart';

Future<void> showUserManualModal(
  BuildContext context, {
  required SurveyMode initialMode,
}) {
  return showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    useSafeArea: true,
    backgroundColor: Colors.transparent,
    builder: (_) => _UserManualSheet(initialMode: initialMode),
  );
}

class _UserManualSheet extends StatefulWidget {
  final SurveyMode initialMode;

  const _UserManualSheet({required this.initialMode});

  @override
  State<_UserManualSheet> createState() => _UserManualSheetState();
}

class _UserManualSheetState extends State<_UserManualSheet> {
  late SurveyMode _selectedMode;

  @override
  void initState() {
    super.initState();
    _selectedMode = widget.initialMode;
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final isDark = theme.brightness == Brightness.dark;
    final sheetBg = isDark ? const Color(0xFF1A1714) : const Color(0xFFF6F4F0);
    final cardBg = isDark ? const Color(0xFF24201C) : Colors.white;
    final borderCol = isDark ? const Color(0xFF3A342E) : const Color(0xFFDCD8D0);
    final isInterno = _selectedMode == SurveyMode.internoPlanimetrico;

    return DraggableScrollableSheet(
      initialChildSize: 0.9,
      minChildSize: 0.5,
      maxChildSize: 0.96,
      expand: false,
      builder: (ctx, scrollCtrl) {
        return Container(
          decoration: BoxDecoration(
            color: sheetBg,
            borderRadius: const BorderRadius.vertical(top: Radius.circular(20)),
            border: Border(top: BorderSide(color: borderCol)),
          ),
          child: Column(
            children: [
              const SizedBox(height: 8),
              Container(
                width: 40,
                height: 4,
                decoration: BoxDecoration(
                  color: Colors.grey.withAlpha(110),
                  borderRadius: BorderRadius.circular(2),
                ),
              ),
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 12, 8, 8),
                child: Row(
                  children: [
                    Container(
                      padding: const EdgeInsets.all(8),
                      decoration: BoxDecoration(
                        color: const Color(0xFFE30613).withAlpha(24),
                        borderRadius: BorderRadius.circular(10),
                      ),
                      child: const Icon(
                        Icons.menu_book_outlined,
                        color: Color(0xFFE30613),
                        size: 22,
                      ),
                    ),
                    const SizedBox(width: 10),
                    const Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            'Manuale operativo',
                            style: TextStyle(
                              fontSize: 17,
                              fontWeight: FontWeight.w800,
                            ),
                          ),
                          Text(
                            'Guida rapida alle schede e alle funzioni di Rilievo Disto',
                            style: TextStyle(
                              fontSize: 11.5,
                              color: Color(0xFF64748B),
                            ),
                          ),
                        ],
                      ),
                    ),
                    IconButton(
                      onPressed: () => Navigator.of(context).pop(),
                      icon: const Icon(Icons.close),
                      tooltip: 'Chiudi manuale',
                    ),
                  ],
                ),
              ),
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 16),
                child: SegmentedButton<SurveyMode>(
                  showSelectedIcon: false,
                  segments: const [
                    ButtonSegment(
                      value: SurveyMode.puntuale,
                      icon: Icon(Icons.location_on_outlined, size: 16),
                      label: Text('Esterno'),
                    ),
                    ButtonSegment(
                      value: SurveyMode.internoPlanimetrico,
                      icon: Icon(Icons.layers_outlined, size: 16),
                      label: Text('Interno'),
                    ),
                  ],
                  selected: {_selectedMode},
                  onSelectionChanged: (s) {
                    setState(() => _selectedMode = s.first);
                  },
                ),
              ),
              const SizedBox(height: 10),
              const Divider(height: 1),
              Expanded(
                child: ListView(
                  controller: scrollCtrl,
                  padding: const EdgeInsets.fromLTRB(16, 12, 16, 28),
                  children: isInterno
                      ? _buildInternoSections(cardBg, borderCol)
                      : _buildEsternoSections(cardBg, borderCol),
                ),
              ),
            ],
          ),
        );
      },
    );
  }

  List<Widget> _buildEsternoSections(Color cardBg, Color borderCol) {
    return [
      _ManualSectionCard(
        cardBg: cardBg,
        borderCol: borderCol,
        icon: Icons.architecture,
        accent: const Color(0xFFEA580C),
        title: '1. Intestazione e dati cantiere',
        steps: const [
          'Tocca la barra del cantiere in alto per inserire titolo, data/ora, coordinate GPS e selezionare il modello Leica DISTO (D5 o Classic).',
          'Carica una o più planimetrie di riferimento dalla barra dati per posizionare i pin dei punti rilevati.',
          'Usa il tasto "Esterno / Interno" per cambiare modalità di rilievo oppure l\'icona Archivio per creare o aprire altri cantieri.',
          'Se il cantiere è chiuso (sola lettura), premi "Riapri" per sbloccare e modificare qualsiasi campo, foto o pin.',
        ],
      ),
      _ManualSectionCard(
        cardBg: cardBg,
        borderCol: borderCol,
        icon: Icons.camera_alt_outlined,
        accent: const Color(0xFFE30613),
        title: '2. Scheda Acquisizione (punti esterni)',
        steps: const [
          'Scatta o carica la foto dello schermo del DISTO per attivare la lettura OCR automatica della misura, oppure usa la dettatura vocale o la digitazione manuale.',
          'Nei riquadri foto 5 e 6, scattando dalla fotocamera compare subito in diretta il reticolo/mirino per individuare il punto misurato.',
          'Se invece carichi una foto dalla galleria, puoi posizionare o correggere il reticolo successivamente toccando la foto.',
          'Associa il punto alla planimetria selezionata e premi Salva. Per modificare un punto già salvato, toccalo nella scheda Tabella.',
        ],
      ),
      _ManualSectionCard(
        cardBg: cardBg,
        borderCol: borderCol,
        icon: Icons.radar_outlined,
        accent: const Color(0xFF15803D),
        title: '3. Scheda Triangolazioni (trilaterazione e DXF)',
        steps: const [
          'La scheda Triangolazioni si trova al secondo posto nella barra in basso (tra Acquisizione e Tabella).',
          'Tocca i pulsanti rapidi in "1. Seleziona le Stazioni" per scegliere quali punti sono le stazioni di rilievo (es. A, B, C, D); i restanti punti (es. 100, 200, 300) diventano automaticamente punti obiettivo.',
          'Nella sezione "2. Tutte le distanze misurate" visualizzi ogni misura acquisita con il tasto "+ Aggiungi" per inserire eventuali distanze base tra stazioni (es. A-B, C-D) o lati tra punti.',
          'La sezione "3. Verifica punti" controlla subito che ogni punto obiettivo (100, 200, 300...) sia oggetto di almeno 2 misure da stazioni, segnalando immediatamente eventuali misure mancanti.',
          'La sezione "4. Distanze ricavate" calcola tramite trilaterazione le distanze tra i punti (es. 100 ↔ 200, 200 ↔ 300), visibili anche nell\'anteprima CAD interattiva e scaricabili in DXF AutoCAD.',
        ],
      ),
      _ManualSectionCard(
        cardBg: cardBg,
        borderCol: borderCol,
        icon: Icons.table_chart_outlined,
        accent: const Color(0xFF0284C7),
        title: '4. Scheda Tabella e esportazione',
        steps: const [
          'Consulta le coordinate triangolate (X, Y) di stazioni e punti, le distanze ricavate (100-200, 200-300...) e tutti i punti acquisiti con foto e pin sulla planimetria.',
          'Puoi modificare a posteriori ogni campo (misura, foto, reticolo, planimetria e note) anche dopo aver riaperto un progetto chiuso.',
          'Esporta i risultati in DXF AutoCAD (con stazioni, punti, raggi e contorno ricavato), Excel (.xlsx con fogli Coordinate_Triangolate e Distanze_Ricavate), CSV, JSON, script Python o pacchetto ZIP completo.',
        ],
      ),
      _ManualSectionCard(
        cardBg: cardBg,
        borderCol: borderCol,
        icon: Icons.settings_outlined,
        accent: const Color(0xFF475569),
        title: '5. Impostazioni e archivio progetti',
        steps: const [
          'Scegli la sorgente fotografica predefinita (Fotocamera o Galleria), il modello DISTO e il tema chiaro/scuro.',
          'Dalla barra in basso puoi chiudere il cantiere, riaprirlo, crearne uno nuovo o aprire l\'Archivio Progetti per esportare o eliminare cantieri.',
        ],
      ),
    ];
  }

  List<Widget> _buildInternoSections(Color cardBg, Color borderCol) {
    return [
      _ManualSectionCard(
        cardBg: cardBg,
        borderCol: borderCol,
        icon: Icons.domain_outlined,
        accent: const Color(0xFFEA580C),
        title: '1. Piani, vani e riapertura',
        steps: const [
          'Dall\'intestazione imposti titolo cantiere, data/ora, GPS e modello DISTO.',
          'In Acquisizione gestisci i piani (Piano Terra, Piano Primo, ecc.) e i singoli vani. Puoi contrassegnare un vano come "Vano scale" per facilitare l\'allineamento tra piani.',
          'Se un progetto è chiuso, premi "Riapri" per modificare liberamente misure, foto, aperture, planimetrie e posizionamento dei vani.',
        ],
      ),
      _ManualSectionCard(
        cardBg: cardBg,
        borderCol: borderCol,
        icon: Icons.square_foot,
        accent: const Color(0xFFE30613),
        title: '2. Scheda Acquisizione (vani, pareti e aperture)',
        steps: const [
          'Modalità "Disegno": mostra il vano sempre in scala 1:1 con griglia metrica (anche con misure parziali o senza diagonali). Trascina i vertici per adattare la forma.',
          'Modalità "Foto": carica la planimetria o foto del vano; i pin restano ancorati all\'immagine e porte/finestre vengono disegnate in proporzione lungo ciascun lato.',
          'Per ogni parete inserisci il totale oppure la catena parziali con "+ Muro", "+ Finestra" e "+ Porta" (puoi anche impostare spessore muro e portefinestre).',
          'Apri "Pianta: Porte, Finestre & Spessori" per trascinare porte e finestre sulla parete con aggiornamento automatico di "Verifica misure parziali", modificare spessori costanti o variabili da inizio a fine e controllare le diagonali (es. Diagonale 1: da A a C).',
          'Su ogni porta o finestra puoi aprire "Foto & Quote" (foto intera/particolare con frecce colorate e note) e "SPALLA LUCI" (pianta dall\'alto INTERNO/ESTERNO su griglia con snap e lente di ingrandimento per Sagoma Sinistra, Sagoma Destra, modifica a monte/valle e Quota Luce / Diagonale).',
        ],
      ),
      _ManualSectionCard(
        cardBg: cardBg,
        borderCol: borderCol,
        icon: Icons.layers_outlined,
        accent: const Color(0xFF16A34A),
        title: '3. Scheda Planimetria (composizione piani)',
        steps: const [
          'Usa il pulsante verde "Inserisci tutti" per posizionare in un tocco tutti i vani del piano attivo, oppure tocca i singoli vani nel riquadro superiore per inserirli o selezionarli.',
          'Trascina i vani per accostarli: la "Calamita" aggancia automaticamente porte, linee muro, spigoli e griglia (scegli passo da 5, 10, 25 o 50 cm).',
          'Seleziona un vano per ruotarlo (-90°/-1°/+1°/+90°, slider o finestra X/Y/°), aprirlo in modifica o rimuoverlo dalla vista.',
          'Usa "Quota" per tracciare misure tra 2 punti, "Sotto" per mostrare il piano inferiore come riferimento e "Intero piano" per spostare o ruotare tutto insieme.',
          'Porte (ambra con arco di apertura), finestre (azzurre con vetro) e portefinestre (PF) compaiono in scala quando hanno una larghezza numerica inserita.',
        ],
      ),
      _ManualSectionCard(
        cardBg: cardBg,
        borderCol: borderCol,
        icon: Icons.table_chart_outlined,
        accent: const Color(0xFF0284C7),
        title: '4. Scheda Tabella, DXF e pacchetto ZIP',
        steps: const [
          'Verifica il riepilogo completo di superfici (mq), perimetri, pareti, aperture e collegamenti tra vani.',
          'Premi DXF (in Planimetria o in Tabella) per esportare il disegno CAD compatibile con AutoCAD, LibreCAD, QCAD, FreeCAD e viewer online. I layer sono separati per piano: P0_MURI, P0_PORTE_FINESTRE, P0_TESTI_QUOTE.',
          'Se nel programma CAD il disegno appare lontano o piccolo, esegui "Zoom Estensioni / Zoom All".',
          'Lo ZIP completo include file Excel, CSV, JSON, script Python, file DXF della planimetria, schemi PNG dei vani, foto quotate delle aperture e disegni delle sagome.',
        ],
      ),
      _ManualSectionCard(
        cardBg: cardBg,
        borderCol: borderCol,
        icon: Icons.tips_and_updates_outlined,
        accent: const Color(0xFF7C3AED),
        title: 'Consigli rapidi',
        steps: const [
          'Per vedere sempre porte e finestre in scala sia su Planimetria sia nel DXF, inserisci una larghezza numerica maggiore di 0 (es. 0.80 o 1,20 m).',
          'Per risultati OCR migliori sullo schermo DISTO, inquadra dritto evitando riflessi diretti sul display.',
          'In modalità Planimetria usa il pizzico con due dita per zoomare e trascinare il foglio.',
        ],
      ),
    ];
  }
}

class _ManualSectionCard extends StatelessWidget {
  final Color cardBg;
  final Color borderCol;
  final IconData icon;
  final Color accent;
  final String title;
  final List<String> steps;

  const _ManualSectionCard({
    required this.cardBg,
    required this.borderCol,
    required this.icon,
    required this.accent,
    required this.title,
    required this.steps,
  });

  @override
  Widget build(BuildContext context) {
    return Container(
      margin: const EdgeInsets.only(bottom: 10),
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: cardBg,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: borderCol),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Container(
                padding: const EdgeInsets.all(6),
                decoration: BoxDecoration(
                  color: accent.withAlpha(24),
                  borderRadius: BorderRadius.circular(8),
                ),
                child: Icon(icon, size: 18, color: accent),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  title,
                  style: const TextStyle(
                    fontSize: 14,
                    fontWeight: FontWeight.w800,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 10),
          for (int i = 0; i < steps.length; i++) ...[
            if (i > 0) const SizedBox(height: 7),
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Container(
                  width: 6,
                  height: 6,
                  margin: const EdgeInsets.only(top: 6, right: 8),
                  decoration: BoxDecoration(
                    color: accent,
                    shape: BoxShape.circle,
                  ),
                ),
                Expanded(
                  child: Text(
                    steps[i],
                    style: const TextStyle(
                      fontSize: 12.8,
                      height: 1.38,
                    ),
                  ),
                ),
              ],
            ),
          ],
        ],
      ),
    );
  }
}
