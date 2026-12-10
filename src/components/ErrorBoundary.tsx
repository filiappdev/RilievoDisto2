import { Component, ErrorInfo, ReactNode } from 'react';

interface Props {
  children: ReactNode;
}

interface State {
  hasError: boolean;
  message: string;
}

export class ErrorBoundary extends Component<Props, State> {
  state: State = {
    hasError: false,
    message: '',
  };

  static getDerivedStateFromError(error: Error): State {
    return {
      hasError: true,
      message: error.message || 'Errore imprevisto dell’applicazione.',
    };
  }

  componentDidCatch(error: Error, info: ErrorInfo): void {
    console.error('Application ErrorBoundary caught:', error, info);
  }

  render() {
    if (this.state.hasError) {
      return (
        <div className="flex min-h-screen items-center justify-center bg-[#ECEAE6] p-6 text-[#1C1917] dark:bg-[#141210] dark:text-[#F5F5F4]">
          <div className="w-full max-w-md rounded-2xl border border-[#A8A29E]/50 bg-[#FAF9F6] p-6 dark:border-[#57534E] dark:bg-[#1E1B18]">
            <h1 className="text-lg font-bold">Si è verificato un errore</h1>
            <p className="mt-2 text-sm text-[#57534E] dark:text-[#A8A29E]">
              {this.state.message}
            </p>
            <button
              type="button"
              onClick={() => window.location.reload()}
              className="mt-4 h-10 rounded-xl bg-[#EA580C] px-4 text-sm font-bold text-white hover:bg-[#D44E0A]"
            >
              Ricarica applicazione
            </button>
          </div>
        </div>
      );
    }
    return this.props.children;
  }
}
