import { Compass, Crosshair, Layers, X } from 'lucide-react';
import { SurveyMode } from '../types/survey';

interface SurveyModeModalProps {
  currentMode: SurveyMode;
  allowDismiss: boolean;
  onSelectMode: (mode: SurveyMode) => void;
  onClose?: () => void;
}

export function SurveyModeModal({
  currentMode,
  allowDismiss,
  onSelectMode,
  onClose,
}: SurveyModeModalProps) {
  return (
    <div
      role="dialog"
      aria-modal="true"
      aria-labelledby="survey-mode-title"
      className="fixed inset-0 z-50 flex items-center justify-center bg-black/65 p-4 backdrop-blur-xs"
      onClick={() => {
        if (allowDismiss && onClose) onClose();
      }}
    >
      <div
        onClick={(e) => e.stopPropagation()}
        className="w-full max-w-lg overflow-hidden rounded-[20px] border border-[#A8A29E]/55 bg-[#FAF9F6] text-[#1C1917] shadow-2xl dark:border-[#57534E] dark:bg-[#1E1B18] dark:text-[#F5F5F4]"
      >
        <div className="relative border-b-2 border-[#E30613] bg-[#26282C] px-4 py-3.5 text-white">
          <div
            aria-hidden="true"
            className="pointer-events-none absolute inset-x-0 top-1/2 h-[2px] -translate-y-1/2 bg-[#FACC15]"
          />
          <div className="relative z-10 flex items-center justify-between gap-2">
            <div>
              <h2 id="survey-mode-title" className="text-base font-extrabold">
                Tipo di rilievo della commessa
              </h2>
              <p className="text-xs text-[#D6D3D1]">
                Scegli il flusso operativo più adatto prima di iniziare
              </p>
            </div>
            {allowDismiss && onClose && (
              <button
                type="button"
                onClick={onClose}
                aria-label="Chiudi selettore modalità"
                className="flex h-9 w-9 items-center justify-center rounded-xl bg-[#1C1E22] text-white hover:bg-[#32353B]"
              >
                <X className="h-4 w-4" />
              </button>
            )}
          </div>
        </div>

        <div className="space-y-3 p-4">
          <button
            type="button"
            onClick={() => onSelectMode('PUNTUALE')}
            className={`flex w-full items-start gap-3.5 rounded-[14px] border p-3.5 text-left transition-colors ${
              currentMode === 'PUNTUALE'
                ? 'border-[#EA580C] bg-[#F1EFEA] dark:border-[#FB923C] dark:bg-[#292420]'
                : 'border-[#A8A29E]/50 bg-[#FAF9F6] hover:bg-[#F1EFEA] dark:border-[#57534E] dark:bg-[#24201C] dark:hover:bg-[#292420]'
            }`}
          >
            <div className="flex h-11 w-11 shrink-0 items-center justify-center rounded-xl bg-[#EA580C] text-white dark:bg-[#FB923C] dark:text-[#2B1204]">
              <Crosshair className="h-5 w-5" />
            </div>
            <div className="min-w-0 flex-1">
              <div className="flex items-center justify-between gap-2">
                <span className="text-sm font-extrabold">
                  Rilievo Esterno / Puntuale
                </span>
                <span className="text-[11px] font-bold text-[#EA580C] dark:text-[#FB923C]">
                  Pin &amp; Mirino
                </span>
              </div>
              <p className="mt-1 text-xs leading-relaxed text-[#57534E] dark:text-[#A8A29E]">
                Flusso classico punto-punto: pin sul reticolo della planimetria,
                foto con mirino collimato, dettatura e quota DA → A in Excel.
              </p>
            </div>
          </button>

          <button
            type="button"
            onClick={() => onSelectMode('INTERNO_PLANIMETRICO')}
            className={`flex w-full items-start gap-3.5 rounded-[14px] border p-3.5 text-left transition-colors ${
              currentMode === 'INTERNO_PLANIMETRICO'
                ? 'border-[#1D6F42] bg-[#F1EFEA] dark:border-[#4ADE80] dark:bg-[#292420]'
                : 'border-[#A8A29E]/50 bg-[#FAF9F6] hover:bg-[#F1EFEA] dark:border-[#57534E] dark:bg-[#24201C] dark:hover:bg-[#292420]'
            }`}
          >
            <div className="flex h-11 w-11 shrink-0 items-center justify-center rounded-xl bg-[#1D6F42] text-white dark:bg-[#4ADE80] dark:text-[#0F2918]">
              <Layers className="h-5 w-5" />
            </div>
            <div className="min-w-0 flex-1">
              <div className="flex items-center justify-between gap-2">
                <span className="text-sm font-extrabold">
                  Rilievo Interno / Planimetrico
                </span>
                <span className="text-[11px] font-bold text-[#1D6F42] dark:text-[#4ADE80]">
                  Piano → Vano → Pareti
                </span>
              </div>
              <p className="mt-1 text-xs leading-relaxed text-[#57534E] dark:text-[#A8A29E]">
                Catena sequenziale pareti (Totale + parziali Muro/Aperture con
                tolleranza mm), dettagli H/Hp serramenti, diagonali di squadro,
                poligono automatico e spessori murari tra stanze.
              </p>
            </div>
          </button>

          <div className="flex items-center gap-2 pt-1 text-[11px] text-[#57534E] dark:text-[#A8A29E]">
            <Compass className="h-3.5 w-3.5 shrink-0 text-[#EA580C] dark:text-[#FB923C]" />
            <span>
              Puoi sempre passare tra Esterno e Interno dalla barra in alto senza perdere i dati salvati.
            </span>
          </div>
        </div>
      </div>
    </div>
  );
}
