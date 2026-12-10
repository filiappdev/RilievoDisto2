interface SpeechRecognitionEventLike {
  results: {
    [index: number]: {
      [index: number]: {
        transcript: string;
      };
    };
  };
}

interface SpeechRecognitionErrorEventLike {
  error: string;
}

interface SpeechRecognitionLike {
  lang: string;
  interimResults: boolean;
  maxAlternatives: number;
  continuous: boolean;
  onresult: ((event: SpeechRecognitionEventLike) => void) | null;
  onerror: ((event: SpeechRecognitionErrorEventLike) => void) | null;
  onend: (() => void) | null;
  start: () => void;
  stop: () => void;
  abort: () => void;
}

type SpeechRecognitionCtor = new () => SpeechRecognitionLike;

function getSpeechRecognitionCtor(): SpeechRecognitionCtor | null {
  const win = window as unknown as {
    SpeechRecognition?: SpeechRecognitionCtor;
    webkitSpeechRecognition?: SpeechRecognitionCtor;
  };
  return win.SpeechRecognition ?? win.webkitSpeechRecognition ?? null;
}

export class VoiceDictationController {
  private recognition: SpeechRecognitionLike | null = null;

  isAvailable(): boolean {
    return getSpeechRecognitionCtor() !== null;
  }

  startListening(params: {
    onResult: (text: string) => void;
    onError: (message: string) => void;
    onEnded: () => void;
  }): void {
    this.stopListening();
    const Ctor = getSpeechRecognitionCtor();
    if (!Ctor) {
      params.onError('Riconoscimento vocale non disponibile su questo browser.');
      params.onEnded();
      return;
    }

    const sr = new Ctor();
    this.recognition = sr;
    sr.lang = 'it-IT';
    sr.interimResults = false;
    sr.maxAlternatives = 1;
    sr.continuous = false;

    let ended = false;
    const finish = () => {
      if (ended) return;
      ended = true;
      this.recognition = null;
      params.onEnded();
    };

    sr.onresult = (event) => {
      const transcript = event.results?.[0]?.[0]?.transcript?.trim() ?? '';
      if (transcript) {
        params.onResult(transcript);
      }
      finish();
    };

    sr.onerror = (event) => {
      const msg = (() => {
        switch (event.error) {
          case 'audio-capture':
            return 'Errore acquisizione audio microfono.';
          case 'not-allowed':
          case 'service-not-allowed':
            return 'Permesso microfono negato per la dettatura vocale.';
          case 'network':
            return 'Connessione assente per la dettatura vocale.';
          case 'no-speech':
            return 'Nessuna parola rilevata. Riprova.';
          case 'aborted':
            return '';
          default:
            return `Servizio dettatura non disponibile (${event.error}).`;
        }
      })();
      if (msg) params.onError(msg);
      finish();
    };

    sr.onend = () => {
      finish();
    };

    try {
      sr.start();
    } catch {
      params.onError('Impossibile avviare il riconoscimento vocale.');
      finish();
    }
  }

  stopListening(): void {
    if (this.recognition) {
      try {
        this.recognition.stop();
      } catch {
        // ignore stop errors
      }
      this.recognition = null;
    }
  }
}
