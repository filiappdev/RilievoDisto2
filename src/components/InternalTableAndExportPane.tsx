import { useMemo, useState } from 'react';
import {
  AlertTriangle,
  CheckCircle2,
  Compass,
  DoorOpen,
  FileCode2,
  FileJson,
  FileSpreadsheet,
  FileText,
  FolderArchive,
  Layers,
  Map as MapIcon,
  Trash2,
} from 'lucide-react';
import {
  evaluateWallChain,
  formatDiagonalLabel,
  parseNumericMeasureM,
  renderRoomSchematicPlanDataUrl,
  solveRoomPolygon,
} from '../services/internalGeometry';
import {
  ExportFormat,
  InternalSurveyData,
  ProjectStatus,
} from '../types/survey';

interface InternalTableAndExportPaneProps {
  internalData: InternalSurveyData;
  projectStatus: ProjectStatus;
  isExporting: boolean;
  onExport: (format: ExportFormat) => void;
  onClearAll: () => void;
  onPreviewPhoto: (path: string, title: string) => void;
}

export function InternalTableAndExportPane({
  internalData,
  projectStatus,
  isExporting,
  onExport,
  onClearAll,
  onPreviewPhoto,
}: InternalTableAndExportPaneProps) {
  const [showClearDialog, setShowClearDialog] = useState(false);
  const isClosed = projectStatus === 'CLOSED';

  const floorById = useMemo(
    () => new Map(internalData.floors.map((f) => [f.id, f])),
    [internalData.floors],
  );
  const roomById = useMemo(
    () => new Map(internalData.rooms.map((r) => [r.id, r])),
    [internalData.rooms],
  );

  const roomSummaries = useMemo(() => {
    return internalData.rooms.map((room) => {
      const floorName = floorById.get(room.floorId)?.name ?? 'Piano';
      const solved = solveRoomPolygon(room);
      const wallEvals = room.walls.map((w) => ({
        wall: w,
        evalRes: evaluateWallChain(w),
      }));
      const schematicUrl = renderRoomSchematicPlanDataUrl(
        room,
        floorName,
        internalData.passages,
        0.86,
      );
      return {
        room,
        floorName,
        solved,
        wallEvals,
        schematicUrl,
      };
    });
  }, [internalData.rooms, internalData.passages, floorById]);

  const totalWalls = internalData.rooms.reduce((s, r) => s + r.walls.length, 0);
  const measuredCount = internalData.rooms.reduce(
    (s, r) =>
      s +
      r.walls.reduce(
        (ws, w) =>
          ws +
          (parseNumericMeasureM(w.totalLengthM) !== null ? 1 : 0) +
          w.segments.filter((seg) => parseNumericMeasureM(seg.lengthM) !== null)
            .length,
        0,
      ) +
      r.diagonals.filter((d) => parseNumericMeasureM(d.lengthM) !== null).length,
    0,
  );
  const canExport = internalData.rooms.length > 0;

  return (
    <div className="space-y-3">
      {/* EXPORT BAR CARD */}
      <section className="rounded-[18px] border border-[#A8A29E]/45 bg-[#FAF9F6] p-4 dark:border-[#57534E]/60 dark:bg-[#1E1B18]">
        <div className="space-y-3">
          <div className="flex items-center justify-between gap-2">
            <h2 className="text-[13px] font-bold tracking-wide text-[#57534E] dark:text-[#A8A29E]">
              Esporta rilievo interno &amp; planimetrie
            </h2>
            <span className="font-mono text-[12px] font-bold tabular-nums text-[#1D6F42] dark:text-[#4ADE80]">
              {internalData.rooms.length}{' '}
              {internalData.rooms.length === 1 ? 'vano' : 'vani'} · {totalWalls} pareti ·{' '}
              {measuredCount} mis.
            </span>
          </div>

          {isExporting && (
            <div className="h-1.5 w-full overflow-hidden rounded-full bg-[#E5E2DC] dark:bg-[#332D28]">
              <div className="h-full w-1/2 animate-pulse rounded-full bg-[#EA580C] dark:bg-[#FB923C]" />
            </div>
          )}

          <div className="grid grid-cols-2 gap-2 sm:grid-cols-3">
            <button
              type="button"
              onClick={() => onExport('XLSX')}
              disabled={!canExport || isExporting}
              className="flex h-12 items-center justify-center gap-1.5 rounded-[10px] bg-[#1D6F42] px-3 text-xs font-bold text-white whitespace-nowrap transition-colors hover:bg-[#165A34] disabled:cursor-not-allowed disabled:opacity-45"
            >
              <FileSpreadsheet className="h-4 w-4 shrink-0" />
              <span>Excel (.xlsx)</span>
            </button>

            <button
              type="button"
              onClick={() => onExport('CSV')}
              disabled={!canExport || isExporting}
              className="flex h-12 items-center justify-center gap-1.5 rounded-[10px] bg-[#44403C] px-3 text-xs font-bold text-white whitespace-nowrap transition-colors hover:bg-[#292524] disabled:cursor-not-allowed disabled:opacity-45"
            >
              <FileText className="h-4 w-4 shrink-0" />
              <span>CSV (.csv)</span>
            </button>

            <button
              type="button"
              onClick={() => onExport('JSON')}
              disabled={!canExport || isExporting}
              className="flex h-12 items-center justify-center gap-1.5 rounded-[10px] bg-[#0F766E] px-3 text-xs font-bold text-white whitespace-nowrap transition-colors hover:bg-[#115E59] disabled:cursor-not-allowed disabled:opacity-45"
            >
              <FileJson className="h-4 w-4 shrink-0" />
              <span>JSON (.json)</span>
            </button>

            <button
              type="button"
              onClick={() => onExport('PYTHON')}
              disabled={!canExport || isExporting}
              className="flex h-12 items-center justify-center gap-1.5 rounded-[10px] bg-[#2563EB] px-3 text-xs font-bold text-white whitespace-nowrap transition-colors hover:bg-[#1D4ED8] disabled:cursor-not-allowed disabled:opacity-45"
            >
              <FileCode2 className="h-4 w-4 shrink-0" />
              <span>Script Python (.py)</span>
            </button>

            <button
              type="button"
              onClick={() => onExport('ZIP')}
              disabled={!canExport || isExporting}
              className="flex h-12 items-center justify-center gap-1.5 rounded-[10px] bg-[#EA580C] px-3 text-xs font-bold text-white whitespace-nowrap transition-colors hover:bg-[#D44E0A] disabled:cursor-not-allowed disabled:opacity-45 dark:bg-[#FB923C] dark:text-[#2B1204]"
            >
              <FolderArchive className="h-4 w-4 shrink-0" />
              <span>ZIP + Schemi/Foto</span>
            </button>

            <button
              type="button"
              onClick={() => setShowClearDialog(true)}
              disabled={measuredCount === 0 || isExporting || isClosed}
              className="flex h-12 items-center justify-center gap-1.5 rounded-[10px] border border-[#DC2626]/55 bg-transparent px-3 text-xs font-bold text-[#DC2626] whitespace-nowrap transition-colors hover:bg-[#DC2626]/10 disabled:cursor-not-allowed disabled:opacity-40 dark:border-[#F87171]/60 dark:text-[#F87171]"
            >
              <Trash2 className="h-4 w-4 shrink-0" />
              <span>Reset vani</span>
            </button>
          </div>

          {/* Schematic room plans gallery */}
          {roomSummaries.some((rs) => Boolean(rs.schematicUrl)) && (
            <div className="rounded-[12px] border border-[#A8A29E]/40 bg-[#F1EFEA] p-2.5 dark:border-[#57534E]/50 dark:bg-[#292420]">
              <p className="mb-2 flex items-center gap-1.5 text-[11px] font-bold text-[#57534E] dark:text-[#A8A29E]">
                <MapIcon className="h-3.5 w-3.5 text-[#1D6F42] dark:text-[#4ADE80]" />
                <span>Planimetrie schematiche dei vani (incluse in Excel &amp; ZIP)</span>
              </p>
              <div className="grid grid-cols-2 gap-2 sm:grid-cols-3">
                {roomSummaries.map(({ room, floorName, solved, schematicUrl }) =>
                  schematicUrl ? (
                    <button
                      key={room.id}
                      type="button"
                      onClick={() =>
                        onPreviewPhoto(schematicUrl, `${floorName} — ${room.name}`)
                      }
                      className="group relative h-24 overflow-hidden rounded-lg border border-[#A8A29E]/50 bg-white text-left dark:border-[#57534E]"
                    >
                      <img
                        src={schematicUrl}
                        alt={`Schema ${room.name}`}
                        className="h-full w-full object-cover transition-transform group-hover:scale-105"
                      />
                      <span className="absolute right-1 bottom-1 left-1 truncate rounded bg-black/78 px-1.5 py-0.5 text-[10px] font-bold text-white">
                        {room.name} · {solved.areaSqm.toFixed(1)} m²
                      </span>
                    </button>
                  ) : null,
                )}
              </div>
            </div>
          )}
        </div>
      </section>

      {/* ROOM BY ROOM SUMMARY CARDS */}
      <section className="space-y-3">
        {roomSummaries.map(({ room, floorName, solved, wallEvals }) => {
          const isOutSq =
            solved.squarenessStatus === 'OUT_OF_SQUARE' ||
            solved.squarenessStatus === 'IRREGULAR_POLYGON';
          const isSqOk =
            solved.squarenessStatus === 'SQUARED' ||
            solved.squarenessStatus === 'TRIANGULAR';
          return (
            <div
              key={room.id}
              className="rounded-[18px] border border-[#A8A29E]/45 bg-[#FAF9F6] p-4 dark:border-[#57534E]/60 dark:bg-[#1E1B18]"
            >
              <div className="flex flex-wrap items-center justify-between gap-2 border-b border-[#A8A29E]/30 pb-2.5 dark:border-[#57534E]/50">
                <div className="flex items-center gap-2">
                  <Layers className="h-4 w-4 text-[#EA580C] dark:text-[#FB923C]" />
                  <div>
                    <h3 className="text-sm font-extrabold text-[#1C1917] dark:text-[#F5F5F4]">
                      {floorName} → {room.name}
                    </h3>
                    <p className="font-mono text-[11px] text-[#57534E] dark:text-[#A8A29E]">
                      Sup.: {solved.areaSqm.toFixed(2)} m² · Perim.:{' '}
                      {solved.perimeterM.toFixed(2)} m
                      {room.ceilingHeightM?.trim()
                        ? ` · H locale: ${room.ceilingHeightM} m`
                        : ''}
                    </p>
                  </div>
                </div>

                <div
                  className={`inline-flex items-center gap-1 rounded-lg border px-2.5 py-1 text-[11px] font-bold ${
                    isOutSq
                      ? 'border-[#DC2626]/55 bg-[#DC2626]/10 text-[#991B1B] dark:text-[#FCA5A5]'
                      : isSqOk
                        ? 'border-[#1D6F42]/50 bg-[#1D6F42]/10 text-[#1D6F42] dark:text-[#4ADE80]'
                        : 'border-[#D97706]/50 bg-[#D97706]/10 text-[#92400E] dark:text-[#FDE68A]'
                  }`}
                >
                  {isOutSq ? (
                    <AlertTriangle className="h-3.5 w-3.5" />
                  ) : isSqOk ? (
                    <CheckCircle2 className="h-3.5 w-3.5" />
                  ) : (
                    <Compass className="h-3.5 w-3.5" />
                  )}
                  <span>{solved.squarenessTitle}</span>
                </div>
              </div>

              {/* Walls chain table */}
              <div className="mt-2.5 overflow-x-auto rounded-[10px] border border-[#A8A29E]/40 dark:border-[#57534E]/60">
                <table className="w-full min-w-[600px] border-collapse text-left text-xs">
                  <thead>
                    <tr className="border-b border-[#A8A29E]/35 bg-[#E5E2DC] text-[11px] font-bold text-[#57534E] dark:border-[#57534E]/60 dark:bg-[#332D28] dark:text-[#A8A29E]">
                      <th className="px-2.5 py-2">Parete</th>
                      <th className="px-2.5 py-2">Totale (m)</th>
                      <th className="px-2.5 py-2">Parziali (m)</th>
                      <th className="px-2.5 py-2">Scarto</th>
                      <th className="px-2.5 py-2">Catena misure &amp; aperture</th>
                    </tr>
                  </thead>
                  <tbody className="divide-y divide-[#A8A29E]/25 dark:divide-[#57534E]/40">
                    {wallEvals.map(({ wall, evalRes }) => {
                      const warn = evalRes.status === 'OUT_OF_TOLERANCE';
                      return (
                        <tr
                          key={wall.id}
                          className={
                            warn ? 'bg-[#FFF7ED]/70 dark:bg-[#EA580C]/10' : undefined
                          }
                        >
                          <td className="px-2.5 py-2 font-mono font-extrabold text-[#1C1917] dark:text-[#F5F5F4]">
                            {wall.code}
                          </td>
                          <td className="px-2.5 py-2 font-mono tabular-nums">
                            <div className="flex items-center gap-1.5">
                              <span>
                                {evalRes.totalM !== null
                                  ? `${evalRes.totalM.toFixed(3)}`
                                  : '—'}
                              </span>
                              {wall.totalScreenImgPath && (
                                <button
                                  type="button"
                                  onClick={() =>
                                    onPreviewPhoto(
                                      wall.totalScreenImgPath!,
                                      `${room.name} · ${wall.code} Totale`,
                                    )
                                  }
                                  className="h-6 w-6 shrink-0 overflow-hidden rounded border border-[#A8A29E]/50"
                                >
                                  <img
                                    src={wall.totalScreenImgPath}
                                    alt="Schermo totale"
                                    className="h-full w-full object-cover"
                                  />
                                </button>
                              )}
                            </div>
                          </td>
                          <td className="px-2.5 py-2 font-mono tabular-nums">
                            {evalRes.measuredPartialsCount > 0
                              ? evalRes.partialsSumM.toFixed(3)
                              : '—'}
                          </td>
                          <td className="px-2.5 py-2 font-mono font-bold tabular-nums">
                            {evalRes.deltaMm !== null ? (
                              <span
                                className={
                                  warn
                                    ? 'text-[#EA580C]'
                                    : 'text-[#1D6F42] dark:text-[#4ADE80]'
                                }
                              >
                                {evalRes.deltaMm >= 0 ? '+' : ''}
                                {evalRes.deltaMm} mm
                              </span>
                            ) : (
                              '—'
                            )}
                          </td>
                          <td className="px-2.5 py-2">
                            <div className="flex flex-wrap items-center gap-1.5">
                              {wall.segments.map((seg) => (
                                <span
                                  key={seg.id}
                                  className={`inline-flex items-center gap-1 rounded border px-1.5 py-0.5 text-[11px] ${
                                    seg.kind === 'APERTURA'
                                      ? 'border-[#0284C7]/45 bg-[#E0F2FE]/60 text-[#0369A1] dark:bg-[#0C4A6E]/35 dark:text-[#7DD3FC]'
                                      : 'border-[#A8A29E]/45 bg-[#F1EFEA] text-[#1C1917] dark:border-[#57534E] dark:bg-[#292420] dark:text-[#F5F5F4]'
                                  }`}
                                >
                                  <span className="font-bold">{seg.label}:</span>
                                  <span className="font-mono">
                                    {seg.lengthM.trim() ? `${seg.lengthM}m` : '—'}
                                  </span>
                                  {seg.kind === 'APERTURA' &&
                                    (seg.openingHeightM?.trim() ||
                                      seg.sillHeightM?.trim()) && (
                                      <span className="font-mono text-[10px] opacity-85">
                                        ({seg.openingHeightM ? `H:${seg.openingHeightM}` : ''}
                                        {seg.sillHeightM ? ` Hp:${seg.sillHeightM}` : ''})
                                      </span>
                                    )}
                                  {seg.screenImgPath && (
                                    <button
                                      type="button"
                                      onClick={() =>
                                        onPreviewPhoto(
                                          seg.screenImgPath!,
                                          `${room.name} · ${wall.code} · ${seg.label}`,
                                        )
                                      }
                                      className="h-4 w-4 overflow-hidden rounded"
                                    >
                                      <img
                                        src={seg.screenImgPath}
                                        alt="DISTO"
                                        className="h-full w-full object-cover"
                                      />
                                    </button>
                                  )}
                                  {seg.openingPhotoPath && (
                                    <button
                                      type="button"
                                      onClick={() =>
                                        onPreviewPhoto(
                                          seg.openingPhotoPath!,
                                          `Serramento · ${seg.label}`,
                                        )
                                      }
                                      className="h-4 w-4 overflow-hidden rounded ring-1 ring-[#0284C7]"
                                    >
                                      <img
                                        src={seg.openingPhotoPath}
                                        alt="Serramento"
                                        className="h-full w-full object-cover"
                                      />
                                    </button>
                                  )}
                                </span>
                              ))}
                            </div>
                          </td>
                        </tr>
                      );
                    })}
                  </tbody>
                </table>
              </div>

              {/* Diagonals row */}
              {room.diagonals.length > 0 && (
                <div className="mt-2 flex flex-wrap items-center gap-1.5 text-[11px]">
                  <span className="font-bold text-[#2563EB] dark:text-[#93C5FD]">
                    Diagonali:
                  </span>
                  {room.diagonals.map((d) => (
                    <span
                      key={d.id}
                      className="inline-flex items-center gap-1 rounded border border-[#2563EB]/40 bg-[#2563EB]/8 px-2 py-0.5 font-mono font-bold text-[#1E3A8A] dark:text-[#BFDBFE]"
                    >
                      <span>
                        {formatDiagonalLabel(
                          d.fromVertexIndex,
                          d.toVertexIndex,
                          room.walls.length,
                          d.code,
                        )}
                      </span>
                      <span>= {d.lengthM ? `${d.lengthM} m` : '—'}</span>
                    </span>
                  ))}
                </div>
              )}

              {/* Numeric Least-Squares Solver Results */}
              {solved.solverMethod === 'LEAST_SQUARES' && (
                <div className="mt-3 border-t border-[#A8A29E]/30 pt-2.5 dark:border-[#57534E]/50">
                  <div className="mb-1.5 flex flex-wrap items-center justify-between gap-2 text-[11px]">
                    <span className="font-bold text-[#1C1917] dark:text-[#F5F5F4]">
                      Solver ai minimi quadrati ({solved.solverConstraintsCount} vincoli ·{' '}
                      {solved.solverIterations} iter.)
                    </span>
                    <span className="font-mono text-[#57534E] tabular-nums dark:text-[#A8A29E]">
                      RMS:{' '}
                      <strong className="text-[#1C1917] dark:text-[#F5F5F4]">
                        {solved.solverRmsErrorMm !== null
                          ? `${solved.solverRmsErrorMm.toFixed(1)} mm`
                          : '—'}
                      </strong>{' '}
                      · Max:{' '}
                      <strong className="text-[#1C1917] dark:text-[#F5F5F4]">
                        {solved.solverMaxErrorMm !== null
                          ? `${solved.solverMaxErrorMm.toFixed(1)} mm`
                          : '—'}
                      </strong>
                    </span>
                  </div>

                  <div className="overflow-x-auto rounded-[10px] border border-[#A8A29E]/40 dark:border-[#57534E]/60">
                    <table className="w-full border-collapse text-left text-[11px]">
                      <thead>
                        <tr className="border-b border-[#A8A29E]/35 bg-[#E5E2DC] font-bold text-[#57534E] dark:border-[#57534E]/60 dark:bg-[#332D28] dark:text-[#A8A29E]">
                          <th className="px-2.5 py-1.5">Vertice</th>
                          <th className="px-2.5 py-1.5 text-right">X (m)</th>
                          <th className="px-2.5 py-1.5 text-right">Y (m)</th>
                          <th className="px-2.5 py-1.5 text-right">Angolo</th>
                        </tr>
                      </thead>
                      <tbody className="divide-y divide-[#A8A29E]/25 font-mono tabular-nums dark:divide-[#57534E]/40">
                        {solved.vertices.map((pt, idx) => {
                          const vLabel =
                            room.sketchVertices?.[idx]?.label ||
                            String.fromCharCode(65 + idx);
                          const angle = solved.anglesDeg[idx] ?? 90;
                          return (
                            <tr key={idx}>
                              <td className="px-2.5 py-1 font-sans font-semibold text-[#1C1917] dark:text-[#F5F5F4]">
                                {vLabel} (V{idx + 1})
                              </td>
                              <td className="px-2.5 py-1 text-right">
                                {pt.x.toFixed(3)}
                              </td>
                              <td className="px-2.5 py-1 text-right">
                                {pt.y.toFixed(3)}
                              </td>
                              <td className="px-2.5 py-1 text-right">
                                {angle.toFixed(1)}°
                              </td>
                            </tr>
                          );
                        })}
                      </tbody>
                    </table>
                  </div>
                </div>
              )}

              {/* CAD Openings & Wall Thickness Summary (from Disegno in scala) */}
              {room.walls.some((w) => (w.openings?.length ?? 0) > 0) && (
                <div className="mt-2.5 border-t border-[#A8A29E]/30 pt-2 text-[11px] dark:border-[#57534E]/50">
                  <span className="font-bold text-[#57534E] dark:text-[#A8A29E]">
                    Serramenti &amp; Spessori da disegno in scala:
                  </span>
                  <div className="mt-1 flex flex-wrap gap-1.5 font-mono tabular-nums">
                    {room.walls.map((w) =>
                      (w.openings ?? []).map((op) => (
                        <span
                          key={op.id}
                          className="rounded border border-[#A8A29E]/40 bg-[#F1EFEA] px-2 py-0.5 text-[#1C1917] dark:border-[#57534E] dark:bg-[#292420] dark:text-[#F5F5F4]"
                        >
                          {w.code} (sp.{w.thicknessM || '0.30'}m) · {op.label} {op.widthM}×{op.heightM}m
                          {op.kind === 'FINESTRA' ? ` Hp ${op.sillHeightM}m` : ''} @ {op.offsetM.toFixed(2)}m
                        </span>
                      )),
                    )}
                  </div>
                </div>
              )}
            </div>
          );
        })}

        {/* Passages card */}
        {internalData.passages.length > 0 && (
          <div className="rounded-[18px] border border-[#A8A29E]/45 bg-[#FAF9F6] p-4 dark:border-[#57534E]/60 dark:bg-[#1E1B18]">
            <h3 className="mb-2 flex items-center gap-1.5 text-xs font-bold text-[#57534E] dark:text-[#A8A29E]">
              <DoorOpen className="h-4 w-4 text-[#EA580C] dark:text-[#FB923C]" />
              <span>Collegamenti &amp; Spessori murari tra stanze</span>
            </h3>
            <div className="space-y-1.5">
              {internalData.passages.map((p) => {
                const fromR = roomById.get(p.fromRoomId)?.name ?? p.fromRoomId;
                const toR = roomById.get(p.toRoomId)?.name ?? p.toRoomId;
                return (
                  <div
                    key={p.id}
                    className="flex flex-wrap items-center justify-between gap-2 rounded-lg border border-[#A8A29E]/35 bg-[#F1EFEA] px-3 py-2 text-xs dark:border-[#57534E]/50 dark:bg-[#292420]"
                  >
                    <span className="font-bold">
                      {fromR} ↔ {toR} ({p.openingLabel || 'Varco'})
                    </span>
                    <span className="font-mono font-extrabold text-[#1D6F42] dark:text-[#4ADE80]">
                      Spessore: {p.wallThicknessM} m
                    </span>
                  </div>
                );
              })}
            </div>
          </div>
        )}
      </section>

      {/* Reset confirmation modal */}
      {showClearDialog && (
        <div
          role="dialog"
          aria-modal="true"
          aria-labelledby="clear-internal-title"
          className="fixed inset-0 z-50 flex items-center justify-center bg-black/60 p-4"
        >
          <div className="w-full max-w-md rounded-2xl border border-[#A8A29E]/40 bg-[#FAF9F6] p-5 dark:border-[#57534E] dark:bg-[#1E1B18]">
            <h3
              id="clear-internal-title"
              className="text-lg font-bold text-[#1C1917] dark:text-[#F5F5F4]"
            >
              Resettare i vani del rilievo interno?
            </h3>
            <p className="mt-2 text-sm text-[#57534E] dark:text-[#A8A29E]">
              Tutti i piani, le pareti, le diagonali, gli spessori e le relative
              foto interne di questo progetto saranno azzerati.
            </p>
            <div className="mt-5 flex justify-end gap-2">
              <button
                type="button"
                onClick={() => setShowClearDialog(false)}
                className="h-10 rounded-lg px-4 text-sm font-semibold text-[#57534E] hover:bg-[#E5E2DC] dark:text-[#A8A29E] dark:hover:bg-[#332D28]"
              >
                Annulla
              </button>
              <button
                type="button"
                onClick={() => {
                  setShowClearDialog(false);
                  onClearAll();
                }}
                className="h-10 rounded-lg bg-[#DC2626] px-4 text-sm font-bold text-white hover:bg-[#B91C1C]"
              >
                Sì, resetta
              </button>
            </div>
          </div>
        </div>
      )}
    </div>
  );
}
