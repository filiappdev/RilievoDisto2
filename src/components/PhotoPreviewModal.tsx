import { useEffect, useState } from 'react';
import { Maximize2, X, ZoomIn, ZoomOut } from 'lucide-react';

interface PhotoPreviewModalProps {
  imagePath: string;
  title: string;
  onDismiss: () => void;
}

export function PhotoPreviewModal({
  imagePath,
  title,
  onDismiss,
}: PhotoPreviewModalProps) {
  const [scale, setScale] = useState(1);
  const [offset, setOffset] = useState({ x: 0, y: 0 });
  const [dragging, setDragging] = useState(false);
  const [lastPointer, setLastPointer] = useState({ x: 0, y: 0 });

  useEffect(() => {
    const onKeyDown = (e: KeyboardEvent) => {
      if (e.key === 'Escape') onDismiss();
    };
    window.addEventListener('keydown', onKeyDown);
    return () => window.removeEventListener('keydown', onKeyDown);
  }, [onDismiss]);

  const resetZoom = () => {
    setScale(1);
    setOffset({ x: 0, y: 0 });
  };

  const adjustZoom = (delta: number) => {
    const next = Math.min(5, Math.max(1, scale + delta));
    setScale(next);
    if (next <= 1) setOffset({ x: 0, y: 0 });
  };

  return (
    <div
      role="dialog"
      aria-modal="true"
      className="fixed inset-0 z-50 flex flex-col bg-black text-white safe-area-bottom"
    >
      <div className="flex items-center justify-between gap-2 pl-[max(0.75rem,env(safe-area-inset-left,0px))] pr-[max(0.75rem,env(safe-area-inset-right,0px))] pt-[max(0.625rem,env(safe-area-inset-top,0px))] pb-2.5">
        <h2 className="min-w-0 flex-1 truncate text-base font-bold">{title}</h2>

        <div className="flex items-center gap-1">
          <button
            type="button"
            onClick={() => adjustZoom(-0.5)}
            aria-label="Riduci zoom"
            className="flex h-11 w-11 items-center justify-center rounded-xl text-white hover:bg-white/10"
          >
            <ZoomOut className="h-5 w-5" />
          </button>
          <button
            type="button"
            onClick={() => adjustZoom(0.5)}
            aria-label="Aumenta zoom"
            className="flex h-11 w-11 items-center justify-center rounded-xl text-white hover:bg-white/10"
          >
            <ZoomIn className="h-5 w-5" />
          </button>
          <button
            type="button"
            onClick={resetZoom}
            aria-label="Ripristina zoom"
            title="Ripristina zoom"
            className="flex h-11 w-11 items-center justify-center rounded-xl text-white hover:bg-white/10"
          >
            <Maximize2 className="h-5 w-5" />
          </button>
          <button
            type="button"
            onClick={onDismiss}
            aria-label="Chiudi anteprima"
            className="flex h-11 w-11 items-center justify-center rounded-xl text-white hover:bg-white/10"
          >
            <X className="h-5 w-5" />
          </button>
        </div>
      </div>

      <div
        onWheel={(e) => {
          e.preventDefault();
          adjustZoom(e.deltaY < 0 ? 0.3 : -0.3);
        }}
        onPointerDown={(e) => {
          if (scale <= 1) return;
          setDragging(true);
          setLastPointer({ x: e.clientX, y: e.clientY });
          e.currentTarget.setPointerCapture(e.pointerId);
        }}
        onPointerMove={(e) => {
          if (!dragging || scale <= 1) return;
          const dx = e.clientX - lastPointer.x;
          const dy = e.clientY - lastPointer.y;
          setLastPointer({ x: e.clientX, y: e.clientY });
          setOffset((prev) => ({ x: prev.x + dx, y: prev.y + dy }));
        }}
        onPointerUp={() => setDragging(false)}
        onPointerCancel={() => setDragging(false)}
        className={`flex min-h-0 flex-1 items-center justify-center overflow-hidden p-2 ${
          scale > 1 ? 'cursor-grab active:cursor-grabbing' : ''
        }`}
      >
        <img
          src={imagePath}
          alt={title}
          draggable={false}
          style={{
            transform: `translate(${offset.x}px, ${offset.y}px) scale(${scale})`,
          }}
          className="max-h-full max-w-full select-none object-contain transition-transform duration-75"
        />
      </div>
    </div>
  );
}
