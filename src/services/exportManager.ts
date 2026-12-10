import JSZip from 'jszip';
import {
  ExportFormat,
  InternalSurveyData,
  SurveyMode,
  SurveyPoint,
  getDistoLabel,
} from '../types/survey';
import {
  renderCompositePlanDataUrl,
  renderRowQuotaPlanDataUrl,
} from './crosshairRenderer';
import { dataUrlToUint8Array } from './imageUtils';
import {
  evaluateWallChain,
  formatDiagonalLabel,
  parseNumericMeasureM,
  renderRoomSchematicPlanDataUrl,
  solveRoomPolygon,
} from './internalGeometry';
import {
  collectGeneralPlanOverlay,
  formatPointCode,
  resolveRowPlanPins,
} from './planResolver';
import {
  XlsxCell,
  XlsxImageEntry,
  XlsxSheetInput,
  writeXlsxWorkbook,
} from './xlsxWriter';

function buildHeaders(hasAnyRefDa: boolean, hasAnyPlanImg: boolean): string[] {
  const base = [
    'ID',
    'Codice_Punto',
    'Data_Ora',
    'Modello_Disto',
    'Misura_m',
    'Misura_da_punto',
    'A_punto',
    'Note',
    'Planimetria',
    'Plan_DA_X_pct',
    'Plan_DA_Y_pct',
    'Plan_A_X_pct',
    'Plan_A_Y_pct',
    'Foto_dello_schermo',
  ];
  if (hasAnyRefDa) {
    base.push('Riferimento_punto_DA');
  }
  base.push('Riferimento_punto_A');
  if (hasAnyPlanImg) {
    base.push('Planimetria_Quota');
  }
  return base;
}

export function sanitizeName(raw: string): string {
  const clean = raw
    .trim()
    .toLowerCase()
    .replace(/[^a-z0-9]+/g, '_')
    .replace(/^_+|_+$/g, '');
  return clean || 'rilievo_disto';
}

function formatIsoLocal(timestampMillis: number): string {
  const d = new Date(timestampMillis);
  const pad = (n: number) => String(n).padStart(2, '0');
  return `${d.getFullYear()}-${pad(d.getMonth() + 1)}-${pad(d.getDate())}T${pad(d.getHours())}:${pad(d.getMinutes())}:${pad(d.getSeconds())}`;
}

function formatCode(index: number): string {
  return formatPointCode(index);
}

function parseNumericMeasure(measure: string): number | null {
  const normalized = measure.trim().replace(',', '.');
  if (!normalized) return null;
  const num = Number(normalized);
  return Number.isFinite(num) ? num : null;
}

function tryDecodeDataUrl(src: string | null | undefined): Uint8Array | null {
  if (!src) return null;
  try {
    if (src.startsWith('data:')) {
      return dataUrlToUint8Array(src);
    }
  } catch {
    return null;
  }
  return null;
}

function buildXlsxColWidths(hasAnyRefDa: boolean, hasAnyPlanImg: boolean): number[] {
  const widths = [
    6, // ID
    14, // Codice_Punto
    20, // Data_Ora
    15, // Modello_Disto
    13, // Misura_m
    24, // Misura_da_punto
    24, // A_punto
    26, // Note
    13, // Planimetria
    13, // Plan_DA_X_pct
    13, // Plan_DA_Y_pct
    13, // Plan_A_X_pct
    13, // Plan_A_Y_pct
    26, // Foto_dello_schermo
  ];
  if (hasAnyRefDa) {
    widths.push(26); // Riferimento_punto_DA
  }
  widths.push(26); // Riferimento_punto_A
  if (hasAnyPlanImg) {
    widths.push(32); // Planimetria_Quota
  }
  return widths;
}

export interface SurveyExportMetadata {
  surveyDateTime?: string;
  startCoordinates?: string;
  plan1ImgPath?: string | null;
  plan2ImgPath?: string | null;
  surveyMode?: SurveyMode;
  internalData?: InternalSurveyData;
}

export interface RowQuotaPlanExportItem {
  code: string;
  dataUrl: string;
  caption: string;
}

export async function generateRowQuotaPlanImages(
  points: SurveyPoint[],
  metadata?: SurveyExportMetadata,
): Promise<Map<number, RowQuotaPlanExportItem>> {
  const result = new Map<number, RowQuotaPlanExportItem>();
  for (let idx = 0; idx < points.length; idx++) {
    const pt = points[idx];
    const basePlanImg =
      pt.planIndex === 1 ? metadata?.plan1ImgPath : metadata?.plan2ImgPath;
    if (!basePlanImg) continue;
    const resolved = resolveRowPlanPins(points, idx);
    if (!resolved.fromParams && !resolved.toParams) continue;
    try {
      const dataUrl = await renderRowQuotaPlanDataUrl(basePlanImg, resolved, 0.86);
      const code = formatCode(idx);
      const caption = `${resolved.fromLabel} → ${resolved.toLabel}${
        resolved.measureLabel ? ` (${resolved.measureLabel})` : ''
      }`;
      result.set(idx, { code, dataUrl, caption });
    } catch {
      // ignore invalid plan image for row
    }
  }
  return result;
}

async function buildXlsxBytes(
  points: SurveyPoint[],
  projectTitle: string,
  metadata?: SurveyExportMetadata,
  plan1Composite?: string | null,
  plan2Composite?: string | null,
  rowQuotaImages?: Map<number, RowQuotaPlanExportItem>,
): Promise<Uint8Array> {
  const hasAnyRefDa = points.some((p) => Boolean(p.refDaImgPath));
  const hasAnyPlanImg = Boolean(metadata?.plan1ImgPath || metadata?.plan2ImgPath);
  const headers = buildHeaders(hasAnyRefDa, hasAnyPlanImg);
  const colWidths = buildXlsxColWidths(hasAnyRefDa, hasAnyPlanImg);
  const images: XlsxImageEntry[] = [];

  const screenCol = 13;
  const refDaCol = hasAnyRefDa ? 14 : -1;
  const refACol = hasAnyRefDa ? 15 : 14;
  const planQuotaCol = hasAnyPlanImg ? refACol + 1 : -1;

  const rows: XlsxCell[][] = points.map((pt, idx) => {
    const code = formatCode(idx);
    const numericMeasure = parseNumericMeasure(pt.measure);
    const rowIdx0 = idx + 1;
    const resolved = resolveRowPlanPins(points, idx);

    const screenBytes = tryDecodeDataUrl(pt.screenImgPath);
    if (screenBytes) {
      images.push({
        col: screenCol,
        row: rowIdx0,
        bytes: screenBytes,
        ext: 'jpg',
        maxWidthPx: 166,
        maxHeightPx: 116,
        offsetX: 10,
        offsetY: 6,
      });
    }

    let refDaBytes: Uint8Array | null = null;
    if (hasAnyRefDa && refDaCol >= 0) {
      refDaBytes = tryDecodeDataUrl(pt.refDaImgPath);
      if (refDaBytes) {
        images.push({
          col: refDaCol,
          row: rowIdx0,
          bytes: refDaBytes,
          ext: 'jpg',
          maxWidthPx: 166,
          maxHeightPx: 116,
          offsetX: 10,
          offsetY: 6,
        });
      }
    }

    const refABytes = tryDecodeDataUrl(pt.refAImgPath);
    if (refABytes) {
      images.push({
        col: refACol,
        row: rowIdx0,
        bytes: refABytes,
        ext: 'jpg',
        maxWidthPx: 166,
        maxHeightPx: 116,
        offsetX: 10,
        offsetY: 6,
      });
    }

    const rowQuotaItem = rowQuotaImages?.get(idx);
    const rowQuotaBytes = rowQuotaItem
      ? tryDecodeDataUrl(rowQuotaItem.dataUrl)
      : null;
    if (hasAnyPlanImg && planQuotaCol >= 0 && rowQuotaBytes) {
      images.push({
        col: planQuotaCol,
        row: rowIdx0,
        bytes: rowQuotaBytes,
        ext: 'jpg',
        maxWidthPx: 204,
        maxHeightPx: 114,
        offsetX: 10,
        offsetY: 6,
      });
    }

    const row: XlsxCell[] = [
      { type: 'integer', value: idx + 1 },
      { type: 'text', value: code },
      { type: 'text', value: formatIsoLocal(pt.timestampMillis) },
      { type: 'text', value: getDistoLabel(pt.distoModel) },
      numericMeasure !== null
        ? { type: 'number', value: numericMeasure }
        : { type: 'text', value: pt.measure },
      { type: 'text', value: pt.fromPoint },
      { type: 'text', value: pt.toPoint },
      { type: 'text', value: pt.notes },
      { type: 'text', value: `PLAN ${pt.planIndex}` },
      resolved.fromParams
        ? { type: 'number', value: Number(resolved.fromParams.xPct.toFixed(1)) }
        : { type: 'text', value: '' },
      resolved.fromParams
        ? { type: 'number', value: Number(resolved.fromParams.yPct.toFixed(1)) }
        : { type: 'text', value: '' },
      resolved.toParams
        ? { type: 'number', value: Number(resolved.toParams.xPct.toFixed(1)) }
        : { type: 'text', value: '' },
      resolved.toParams
        ? { type: 'number', value: Number(resolved.toParams.yPct.toFixed(1)) }
        : { type: 'text', value: '' },
      {
        type: 'text',
        value: pt.screenImgPath ? `foto/${code}_schermo.jpg` : '',
        captionStyle: Boolean(screenBytes),
      },
    ];

    if (hasAnyRefDa) {
      row.push({
        type: 'text',
        value: pt.refDaImgPath ? `foto/${code}_rif_DA.jpg` : '',
        captionStyle: Boolean(refDaBytes),
      });
    }

    row.push({
      type: 'text',
      value: pt.refAImgPath ? `foto/${code}_rif_A.jpg` : '',
      captionStyle: Boolean(refABytes),
    });

    if (hasAnyPlanImg) {
      row.push({
        type: 'text',
        value: rowQuotaItem
          ? rowQuotaItem.caption
          : `PLAN ${pt.planIndex} (nessun pin)`,
        captionStyle: Boolean(rowQuotaBytes),
      });
    }

    return row;
  });

  const sheets: XlsxSheetInput[] = [
    {
      name: 'Rilievo_Disto',
      headers,
      rows,
      colWidths,
      images,
      photoRowHeightPt: 116,
      defaultDataRowHeightPt: 24,
      freezeTopRow: true,
    },
  ];

  // Sheet 2: General Planimetria overview image(s) with all points
  const plan1Bytes = tryDecodeDataUrl(plan1Composite);
  const plan2Bytes = tryDecodeDataUrl(plan2Composite);
  if (plan1Bytes || plan2Bytes) {
    const planRows: XlsxCell[][] = [];
    const planImages: XlsxImageEntry[] = [];
    const title = projectTitle.trim() || 'Rilievo Disto';
    const dt = metadata?.surveyDateTime?.trim().replace('T', ' ') || '';
    const coords = metadata?.startCoordinates?.trim() || '';

    planRows.push([
      { type: 'text', value: `Cantiere: ${title}` },
      {
        type: 'text',
        value: [dt ? `Data: ${dt}` : '', coords ? `GPS: ${coords}` : '']
          .filter(Boolean)
          .join(' | '),
      },
    ]);

    if (plan1Bytes) {
      const imgRow0 = planRows.length + 1;
      const overlay1 = collectGeneralPlanOverlay(points, 1);
      planRows.push([
        {
          type: 'text',
          value: 'Planimetria 1 — visione generale con tutti i punti',
          captionStyle: true,
        },
        {
          type: 'text',
          value: `${overlay1.markers.length} pin · ${overlay1.segments.length} quote`,
        },
      ]);
      planImages.push({
        col: 0,
        row: imgRow0,
        bytes: plan1Bytes,
        ext: 'jpg',
        maxWidthPx: 740,
        maxHeightPx: 470,
        offsetX: 12,
        offsetY: 8,
      });
    }

    if (plan2Bytes) {
      const imgRow0 = planRows.length + 1;
      const overlay2 = collectGeneralPlanOverlay(points, 2);
      planRows.push([
        {
          type: 'text',
          value: 'Planimetria 2 — visione generale con tutti i punti',
          captionStyle: true,
        },
        {
          type: 'text',
          value: `${overlay2.markers.length} pin · ${overlay2.segments.length} quote`,
        },
      ]);
      planImages.push({
        col: 0,
        row: imgRow0,
        bytes: plan2Bytes,
        ext: 'jpg',
        maxWidthPx: 740,
        maxHeightPx: 470,
        offsetX: 12,
        offsetY: 8,
      });
    }

    sheets.push({
      name: 'Planimetrie',
      headers: ['Planimetria generale annotata', 'Dettagli'],
      rows: planRows,
      colWidths: [110, 34],
      images: planImages,
      photoRowHeightPt: 380,
      defaultDataRowHeightPt: 26,
      freezeTopRow: true,
    });
  }

  return writeXlsxWorkbook(sheets);
}

function buildCsvString(
  points: SurveyPoint[],
  hasAnyPlanImg: boolean,
): string {
  const hasAnyRefDa = points.some((p) => Boolean(p.refDaImgPath));
  const headers = buildHeaders(hasAnyRefDa, hasAnyPlanImg);
  const lines: string[] = [`\uFEFF${headers.join(';')}`];
  points.forEach((pt, idx) => {
    const code = formatCode(idx);
    const resolved = resolveRowPlanPins(points, idx);
    const fields = [
      String(idx + 1),
      code,
      formatIsoLocal(pt.timestampMillis),
      getDistoLabel(pt.distoModel),
      pt.measure.replace(',', '.'),
      pt.fromPoint,
      pt.toPoint,
      pt.notes,
      `PLAN ${pt.planIndex}`,
      resolved.fromParams ? resolved.fromParams.xPct.toFixed(1) : '',
      resolved.fromParams ? resolved.fromParams.yPct.toFixed(1) : '',
      resolved.toParams ? resolved.toParams.xPct.toFixed(1) : '',
      resolved.toParams ? resolved.toParams.yPct.toFixed(1) : '',
      pt.screenImgPath ? `foto/${code}_schermo.jpg` : '',
      ...(hasAnyRefDa
        ? [pt.refDaImgPath ? `foto/${code}_rif_DA.jpg` : '']
        : []),
      pt.refAImgPath ? `foto/${code}_rif_A.jpg` : '',
      ...(hasAnyPlanImg
        ? [
            resolved.fromParams || resolved.toParams
              ? `planimetrie/righe/${code}_quota.jpg`
              : '',
          ]
        : []),
    ];
    lines.push(fields.map((f) => `"${f.replace(/"/g, '""')}"`).join(';'));
  });
  return `${lines.join('\n')}\n`;
}

function buildJsonString(
  points: SurveyPoint[],
  projectTitle: string,
  metadata?: SurveyExportMetadata,
): string {
  const baseName = sanitizeName(projectTitle);
  const hasAnyRefDa = points.some((p) => Boolean(p.refDaImgPath));
  const hasAnyPlanImg = Boolean(metadata?.plan1ImgPath || metadata?.plan2ImgPath);
  const payload = {
    cantiere: projectTitle.trim() || 'Rilievo Disto',
    data_ora_rilievo: metadata?.surveyDateTime?.trim() || formatIsoLocal(Date.now()),
    coordinate_inizio: metadata?.startCoordinates?.trim() || '',
    planimetria_1: metadata?.plan1ImgPath
      ? `planimetrie/${baseName}_planimetria_1.jpg`
      : '',
    planimetria_2: metadata?.plan2ImgPath
      ? `planimetrie/${baseName}_planimetria_2.jpg`
      : '',
    esportato_il: formatIsoLocal(Date.now()),
    punti: points.map((pt, idx) => {
      const code = formatCode(idx);
      const numericMeasure = parseNumericMeasure(pt.measure);
      const resolved = resolveRowPlanPins(points, idx);
      return {
        ID: idx + 1,
        Codice_Punto: code,
        Data_Ora: formatIsoLocal(pt.timestampMillis),
        Modello_Disto: getDistoLabel(pt.distoModel),
        Misura_m: numericMeasure,
        Misura_da_punto: pt.fromPoint,
        A_punto: pt.toPoint,
        Note: pt.notes,
        Planimetria: `PLAN ${pt.planIndex}`,
        Plan_DA_X_pct: resolved.fromParams
          ? Number(resolved.fromParams.xPct.toFixed(1))
          : null,
        Plan_DA_Y_pct: resolved.fromParams
          ? Number(resolved.fromParams.yPct.toFixed(1))
          : null,
        Plan_A_X_pct: resolved.toParams
          ? Number(resolved.toParams.xPct.toFixed(1))
          : null,
        Plan_A_Y_pct: resolved.toParams
          ? Number(resolved.toParams.yPct.toFixed(1))
          : null,
        Foto_dello_schermo: pt.screenImgPath ? `foto/${code}_schermo.jpg` : '',
        ...(hasAnyRefDa
          ? {
              Riferimento_punto_DA: pt.refDaImgPath
                ? `foto/${code}_rif_DA.jpg`
                : '',
            }
          : {}),
        Riferimento_punto_A: pt.refAImgPath ? `foto/${code}_rif_A.jpg` : '',
        ...(hasAnyPlanImg
          ? {
              Planimetria_Quota:
                resolved.fromParams || resolved.toParams
                  ? `planimetrie/righe/${code}_quota.jpg`
                  : '',
            }
          : {}),
      };
    }),
  };
  return JSON.stringify(payload, null, 2);
}

export function buildPythonScriptString(
  points: SurveyPoint[],
  projectTitle: string,
  metadata?: SurveyExportMetadata,
): string {
  const baseName = sanitizeName(projectTitle);
  const safeTitle = (projectTitle.trim() || 'Rilievo Disto')
    .replace(/\\/g, '\\\\')
    .replace(/"/g, '\\"');
  const safeDateTime = (metadata?.surveyDateTime?.trim() || '').replace(/"/g, '\\"');
  const safeCoords = (metadata?.startCoordinates?.trim() || '').replace(/"/g, '\\"');
  const isInterno = metadata?.surveyMode === 'INTERNO_PLANIMETRICO';
  const countLabel = isInterno
    ? `${metadata?.internalData?.rooms.length ?? 0} vani interni`
    : `${points.length} punti esportati`;

  return `#!/usr/bin/env python3
# -*- coding: utf-8 -*-
"""
Script di elaborazione rilievo Leica DISTO - ${safeTitle}
Generato automaticamente da Rilievo Disto (${countLabel}).

Supporta in ingresso sia rilievi Esterni/Puntuali che Interni/Planimetrici:
  - Pacchetto ZIP completo (${baseName}_pacchetto_completo.zip)
  - Tabella Excel con foto incorporate (${baseName}.xlsx)
  - File dati JSON (${baseName}.json) o CSV (${baseName}.csv)

Esempi d'uso:
  python ${baseName}_analisi.py
  python ${baseName}_analisi.py --input ${baseName}.xlsx --estrai-foto
  python ${baseName}_analisi.py --input ${baseName}_pacchetto_completo.zip --csv-out riepilogo.csv
"""

from __future__ import annotations

import argparse
import csv
import json
import statistics
import zipfile
import xml.etree.ElementTree as ET
from pathlib import Path
from typing import Any

CANTIERE = "${safeTitle}"
DATA_ORA_RILIEVO = "${safeDateTime}"
COORDINATE_INIZIO = "${safeCoords}"
PREFISSO_FILE = "${baseName}"


def parse_float(valore: Any) -> float | None:
    if valore is None:
        return None
    testo = str(valore).strip().replace(",", ".")
    if not testo:
        return None
    try:
        return float(testo)
    except ValueError:
        return None


def carica_da_json(percorso: Path) -> tuple[dict[str, Any], list[dict[str, Any]]]:
    dati = json.loads(percorso.read_text(encoding="utf-8"))
    if isinstance(dati, dict):
        if dati.get("modalita") == "INTERNO_PLANIMETRICO":
            righe: list[dict[str, Any]] = []
            for v in dati.get("vani", []):
                piano = v.get("piano", "")
                vano = v.get("nome", "")
                for par in v.get("pareti", []):
                    for seg in par.get("segmenti", []):
                        righe.append({
                            "Piano": piano,
                            "Vano": vano,
                            "Parete": par.get("codice", ""),
                            "Totale_Parete_m": par.get("totale_m"),
                            "Scarto_mm": par.get("scarto_mm"),
                            "Stato_Chiusura": par.get("stato_chiusura", ""),
                            "Etichetta": seg.get("etichetta", ""),
                            "Tipo_Segmento": seg.get("tipo", ""),
                            "Misura_m": seg.get("misura_m"),
                        })
            return dati, righe
        return dati, list(dati.get("punti", []))
    return {"cantiere": CANTIERE}, list(dati)


def carica_da_csv(percorso: Path) -> list[dict[str, Any]]:
    with percorso.open("r", encoding="utf-8-sig", newline="") as f:
        return list(csv.DictReader(f, delimiter=";"))


def carica_da_xlsx(percorso: Path) -> list[dict[str, Any]]:
    """Legge Rilievo_Disto o Catena_Pareti da .xlsx usando openpyxl se presente o stdlib zipfile."""
    try:
        import openpyxl  # type: ignore

        wb = openpyxl.load_workbook(percorso, data_only=True)
        for cand in ("Catena_Pareti", "Rilievo_Disto"):
            if cand in wb.sheetnames:
                ws = wb[cand]
                break
        else:
            ws = wb.active
        righe = list(ws.iter_rows(values_only=True))
        if not righe:
            return []
        intestazioni = [str(c) if c is not None else f"Col_{i}" for i, c in enumerate(righe[0])]
        risultato: list[dict[str, Any]] = []
        for r in righe[1:]:
            if all(v is None or str(v).strip() == "" for v in r):
                continue
            risultato.append(dict(zip(intestazioni, r)))
        return risultato
    except ImportError:
        pass

    ns = {"m": "http://schemas.openxmlformats.org/spreadsheetml/2006/main"}
    with zipfile.ZipFile(percorso, "r") as zf:
        if "xl/worksheets/sheet1.xml" not in zf.namelist():
            return []
        root = ET.fromstring(zf.read("xl/worksheets/sheet1.xml"))

    tabella: list[list[str]] = []
    for row_el in root.findall(".//m:sheetData/m:row", ns):
        valori: list[str] = []
        for c_el in row_el.findall("m:c", ns):
            t_attr = c_el.attrib.get("t", "")
            if t_attr == "inlineStr":
                t_node = c_el.find("m:is/m:t", ns)
                valori.append(t_node.text if t_node is not None and t_node.text else "")
            else:
                v_node = c_el.find("m:v", ns)
                valori.append(v_node.text if v_node is not None and v_node.text else "")
        tabella.append(valori)

    if len(tabella) < 2:
        return []
    intestazioni = tabella[0]
    return [dict(zip(intestazioni, r + [""] * (len(intestazioni) - len(r)))) for r in tabella[1:]]


def estrai_media_da_xlsx(percorso: Path, out_dir: Path) -> list[Path]:
    out_dir.mkdir(parents=True, exist_ok=True)
    estratti: list[Path] = []
    with zipfile.ZipFile(percorso, "r") as zf:
        for nome in sorted(zf.namelist()):
            if nome.startswith("xl/media/") and not nome.endswith("/"):
                dest = out_dir / Path(nome).name
                dest.write_bytes(zf.read(nome))
                estratti.append(dest)
    return estratti


def carica_da_zip(percorso: Path, estrai_in: Path | None = None) -> tuple[dict[str, Any], list[dict[str, Any]]]:
    with zipfile.ZipFile(percorso, "r") as zf:
        if estrai_in is not None:
            estrai_in.mkdir(parents=True, exist_ok=True)
            zf.extractall(estrai_in)
        nomi = zf.namelist()
        json_name = next((n for n in nomi if n.lower().endswith(".json")), None)
        if json_name:
            dati = json.loads(zf.read(json_name).decode("utf-8"))
            if isinstance(dati, dict) and dati.get("modalita") == "INTERNO_PLANIMETRICO":
                righe: list[dict[str, Any]] = []
                for v in dati.get("vani", []):
                    for par in v.get("pareti", []):
                        for seg in par.get("segmenti", []):
                            righe.append({
                                "Piano": v.get("piano", ""),
                                "Vano": v.get("nome", ""),
                                "Parete": par.get("codice", ""),
                                "Etichetta": seg.get("etichetta", ""),
                                "Misura_m": seg.get("misura_m"),
                            })
                return dati, righe
            return dati, list(dati.get("punti", []))
        csv_name = next((n for n in nomi if n.lower().endswith(".csv")), None)
        if csv_name:
            righe_csv = zf.read(csv_name).decode("utf-8-sig").splitlines()
            return {"cantiere": CANTIERE}, list(csv.DictReader(righe_csv, delimiter=";"))
    return {"cantiere": CANTIERE}, []


def calcola_statistiche(righe: list[dict[str, Any]]) -> dict[str, Any]:
    misure = [m for pt in righe if (m := parse_float(pt.get("Misura_m"))) is not None]
    plan_counts: dict[str, int] = {}
    for pt in righe:
        pl = str(pt.get("Vano") or pt.get("Planimetria") or "N/D").strip()
        plan_counts[pl] = plan_counts.get(pl, 0) + 1

    return {
        "totale_righe": len(righe),
        "misure_valide": len(misure),
        "somma_m": round(sum(misure), 4) if misure else 0.0,
        "min_m": round(min(misure), 4) if misure else None,
        "max_m": round(max(misure), 4) if misure else None,
        "media_m": round(statistics.mean(misure), 4) if misure else None,
        "dev_std_m": round(statistics.stdev(misure), 4) if len(misure) > 1 else 0.0,
        "distribuzione": plan_counts,
    }


def stampa_report(meta: dict[str, Any], righe: list[dict[str, Any]], stats: dict[str, Any]) -> None:
    print("=" * 68)
    print(f"RILIEVO DISTO : {meta.get('cantiere') or CANTIERE}")
    if meta.get("modalita"):
        print(f"MODALITA'     : {meta.get('modalita')}")
    if meta.get("data_ora_rilievo") or DATA_ORA_RILIEVO:
        print(f"DATA / ORA    : {meta.get('data_ora_rilievo') or DATA_ORA_RILIEVO}")
    if meta.get("coordinate_inizio") or COORDINATE_INIZIO:
        print(f"COORDINATE    : {meta.get('coordinate_inizio') or COORDINATE_INIZIO}")
    print("-" * 68)
    if meta.get("modalita") == "INTERNO_PLANIMETRICO" and meta.get("vani"):
        for v in meta.get("vani", []):
            sq = v.get("squadro", {})
            print(
                f"  VANO: {v.get('piano')} -> {v.get('nome')} | "
                f"Sup: {v.get('superficie_mq', 0):.2f} m2 | "
                f"Stato: {sq.get('titolo', '')}"
            )
            for par in v.get("pareti", []):
                if par.get("stato_chiusura") == "OUT_OF_TOLERANCE":
                    print(f"    [!] Parete {par.get('codice')}: scarto {par.get('scarto_mm')} mm")
        print("-" * 68)
    print(f"Totale righe  : {stats['totale_righe']} (misure valide: {stats['misure_valide']})")
    if stats["misure_valide"] > 0:
        print(f"Somma misure  : {stats['somma_m']:.3f} m")
        print(f"Min / Max     : {stats['min_m']:.3f} m / {stats['max_m']:.3f} m")
        print(f"Media / Std   : {stats['media_m']:.3f} m / {stats['dev_std_m']:.3f} m")
    print(f"Gruppi        : {stats['distribuzione']}")
    print("-" * 68)
    for pt in righe:
        if "Parete" in pt:
            print(f"  {pt.get('Vano', ''):>10} | {pt.get('Parete', ''):>3} | {str(pt.get('Misura_m', '')):>8} m | {pt.get('Etichetta', '')}")
        else:
            cod = pt.get("Codice_Punto", "")
            mis = pt.get("Misura_m", "")
            da = pt.get("Misura_da_punto", "")
            a = pt.get("A_punto", "")
            pl = pt.get("Planimetria", "")
            print(f"  {cod:>4} | {str(mis):>8} m | {da} -> {a} [{pl}]")
    print("=" * 68)


def esporta_riepilogo_csv(punti: list[dict[str, Any]], out_csv: Path) -> None:
    if not punti:
        return
    chiavi = list(punti[0].keys())
    with out_csv.open("w", encoding="utf-8-sig", newline="") as f:
        writer = csv.DictWriter(f, fieldnames=chiavi, delimiter=";")
        writer.writeheader()
        writer.writerows(punti)
    print(f"Riepilogo CSV salvato in: {out_csv}")


def trova_input_automatico(cartella: Path) -> Path | None:
    candidati = [
        cartella / f"{PREFISSO_FILE}_pacchetto_completo.zip",
        cartella / f"{PREFISSO_FILE}.json",
        cartella / f"{PREFISSO_FILE}.xlsx",
        cartella / f"{PREFISSO_FILE}.csv",
    ]
    for c in candidati:
        if c.exists():
            return c
    for pattern in ("*_pacchetto_completo.zip", "*.json", "*.xlsx", "*.csv"):
        trovati = sorted(cartella.glob(pattern))
        if trovati:
            return trovati[0]
    return None


def main() -> None:
    parser = argparse.ArgumentParser(description="Analisi dati esportati da Rilievo Disto")
    parser.add_argument("--input", "-i", type=Path, help="File .zip, .xlsx, .json o .csv")
    parser.add_argument("--out-dir", "-o", type=Path, default=Path("output_rilievo"), help="Cartella di estrazione")
    parser.add_argument("--estrai-foto", action="store_true", help="Estrae le foto dal file .zip o .xlsx")
    parser.add_argument("--csv-out", type=Path, help="Salva un CSV riepilogativo pulito")
    args = parser.parse_args()

    sorgente = args.input or trova_input_automatico(Path.cwd())
    if sorgente is None or not sorgente.exists():
        raise SystemExit(
            f"Nessun file trovato. Specifica --input <{PREFISSO_FILE}.xlsx|json|csv|zip>"
        )

    ext = sorgente.suffix.lower()
    meta: dict[str, Any] = {"cantiere": CANTIERE, "data_ora_rilievo": DATA_ORA_RILIEVO, "coordinate_inizio": COORDINATE_INIZIO}

    if ext == ".zip":
        meta, righe = carica_da_zip(sorgente, args.out_dir if args.estrai_foto else None)
    elif ext == ".json":
        meta, righe = carica_da_json(sorgente)
    elif ext == ".xlsx":
        righe = carica_da_xlsx(sorgente)
        if args.estrai_foto:
            estratti = estrai_media_da_xlsx(sorgente, args.out_dir / "media_xlsx")
            print(f"Immagini estratte da Excel: {len(estratti)}")
    elif ext == ".csv":
        righe = carica_da_csv(sorgente)
    else:
        raise SystemExit(f"Formato non supportato: {ext}")

    stats = calcola_statistiche(righe)
    stampa_report(meta, righe, stats)

    if args.csv_out:
        esporta_riepilogo_csv(righe, args.csv_out)


if __name__ == "__main__":
    main()
`;
}

function triggerDownload(blob: Blob, fileName: string): void {
  const url = URL.createObjectURL(blob);
  const link = document.createElement('a');
  link.href = url;
  link.download = fileName;
  document.body.appendChild(link);
  link.click();
  document.body.removeChild(link);
  window.setTimeout(() => URL.revokeObjectURL(url), 1500);
}

interface InternalFlatRow {
  piano: string;
  vano: string;
  parete: string;
  totaleM: number | null;
  sommaParzialiM: number;
  scartoMm: number | null;
  statoChiusura: string;
  passo: number;
  tipoSegmento: string;
  etichetta: string;
  misuraM: number | null;
  misuraRaw: string;
  hVanoM: number | null;
  hpDavanzaleM: number | null;
  note: string;
  screenImgPath: string | null;
  openingPhotoPath: string | null;
  photoCode: string;
}

function flattenInternalRows(internalData: InternalSurveyData): InternalFlatRow[] {
  const floorById = new Map(internalData.floors.map((f) => [f.id, f.name]));
  const out: InternalFlatRow[] = [];
  let imgCounter = 1;

  internalData.rooms.forEach((room, rIdx) => {
    const piano = floorById.get(room.floorId) ?? 'Piano';
    room.walls.forEach((wall, wIdx) => {
      const ev = evaluateWallChain(wall);
      const statoLabel =
        ev.status === 'OK'
          ? 'OK'
          : ev.status === 'OUT_OF_TOLERANCE'
            ? `FUORI TOLLERANZA (>±${ev.toleranceMm}mm)`
            : ev.status;

      if (wall.totalLengthM.trim() || wall.totalScreenImgPath) {
        out.push({
          piano,
          vano: room.name,
          parete: wall.code,
          totaleM: ev.totalM,
          sommaParzialiM: Number(ev.partialsSumM.toFixed(3)),
          scartoMm: ev.deltaMm,
          statoChiusura: statoLabel,
          passo: 0,
          tipoSegmento: 'TOTALE_PARETE',
          etichetta: `Totale ${wall.code} (muro-muro)`,
          misuraM: parseNumericMeasureM(wall.totalLengthM),
          misuraRaw: wall.totalLengthM,
          hVanoM: null,
          hpDavanzaleM: null,
          note: wall.notes ?? '',
          screenImgPath: wall.totalScreenImgPath ?? null,
          openingPhotoPath: null,
          photoCode: `R${rIdx + 1}_${wall.code}_S0_${imgCounter++}`,
        });
      }

      wall.segments.forEach((seg, sIdx) => {
        const tipo =
          seg.kind === 'APERTURA'
            ? `APERTURA_${seg.openingType ?? 'FINESTRA'}`
            : 'MURO';
        out.push({
          piano,
          vano: room.name,
          parete: wall.code,
          totaleM: ev.totalM,
          sommaParzialiM: Number(ev.partialsSumM.toFixed(3)),
          scartoMm: ev.deltaMm,
          statoChiusura: statoLabel,
          passo: sIdx + 1,
          tipoSegmento: tipo,
          etichetta: seg.label,
          misuraM: parseNumericMeasureM(seg.lengthM),
          misuraRaw: seg.lengthM,
          hVanoM: parseNumericMeasureM(seg.openingHeightM),
          hpDavanzaleM: parseNumericMeasureM(seg.sillHeightM),
          note: seg.notes ?? '',
          screenImgPath: seg.screenImgPath ?? null,
          openingPhotoPath: seg.openingPhotoPath ?? null,
          photoCode: `R${rIdx + 1}_${wall.code}_P${wIdx + 1}_${sIdx + 1}_${imgCounter++}`,
        });
      });
    });
  });

  return out;
}

function buildInternalCsvString(internalData: InternalSurveyData): string {
  const headers = [
    'Piano',
    'Vano',
    'Parete',
    'Totale_Parete_m',
    'Somma_Parziali_m',
    'Scarto_mm',
    'Stato_Chiusura',
    'Passo',
    'Tipo_Segmento',
    'Etichetta',
    'Misura_m',
    'H_Vano_m',
    'Hp_Davanzale_m',
    'Note',
    'Foto_Schermo_DISTO',
    'Foto_Serramento',
  ];
  const rows = flattenInternalRows(internalData);
  const lines = [`\uFEFF${headers.join(';')}`];
  rows.forEach((r) => {
    const fields = [
      r.piano,
      r.vano,
      r.parete,
      r.totaleM !== null ? r.totaleM.toFixed(3) : '',
      r.sommaParzialiM > 0 ? r.sommaParzialiM.toFixed(3) : '',
      r.scartoMm !== null ? String(r.scartoMm) : '',
      r.statoChiusura,
      String(r.passo),
      r.tipoSegmento,
      r.etichetta,
      r.misuraM !== null ? r.misuraM.toFixed(3) : r.misuraRaw.replace(',', '.'),
      r.hVanoM !== null ? r.hVanoM.toFixed(3) : '',
      r.hpDavanzaleM !== null ? r.hpDavanzaleM.toFixed(3) : '',
      r.note,
      r.screenImgPath ? `foto_interne/${r.photoCode}_disto.jpg` : '',
      r.openingPhotoPath ? `foto_interne/${r.photoCode}_serramento.jpg` : '',
    ];
    lines.push(fields.map((f) => `"${f.replace(/"/g, '""')}"`).join(';'));
  });
  return `${lines.join('\n')}\n`;
}

function buildInternalJsonString(
  internalData: InternalSurveyData,
  projectTitle: string,
  metadata?: SurveyExportMetadata,
): string {
  const floorById = new Map(internalData.floors.map((f) => [f.id, f.name]));
  const roomById = new Map(internalData.rooms.map((r) => [r.id, r.name]));
  const payload = {
    cantiere: projectTitle.trim() || 'Rilievo Disto',
    modalita: 'INTERNO_PLANIMETRICO',
    data_ora_rilievo: metadata?.surveyDateTime?.trim() || formatIsoLocal(Date.now()),
    coordinate_inizio: metadata?.startCoordinates?.trim() || '',
    esportato_il: formatIsoLocal(Date.now()),
    piani: internalData.floors.map((f) => ({ id: f.id, nome: f.name, ordine: f.orderIndex })),
    vani: internalData.rooms.map((r) => {
      const solved = solveRoomPolygon(r);
      return {
        id: r.id,
        piano: floorById.get(r.floorId) ?? 'Piano',
        nome: r.name,
        altezza_locale_m: parseNumericMeasureM(r.ceilingHeightM),
        superficie_mq: Number(solved.areaSqm.toFixed(3)),
        perimetro_m: Number(solved.perimeterM.toFixed(3)),
        angoli_gradi: solved.anglesDeg.map((a) => Number(a.toFixed(2))),
        squadro: {
          stato: solved.squarenessStatus,
          titolo: solved.squarenessTitle,
          dettaglio: solved.squarenessDetail,
          delta_diagonali_mm: solved.diagDiffMm,
          delta_lati_opposti_mm: solved.oppositeWallsDiffMm,
          metodo_solver: solved.solverMethod,
          errore_rms_mm: solved.solverRmsErrorMm,
          errore_max_mm: solved.solverMaxErrorMm,
          vertici_calcolati_m: solved.vertices.map((pt, idx) => ({
            vertice: r.sketchVertices?.[idx]?.label || `V${idx + 1}`,
            x: Number(pt.x.toFixed(4)),
            y: Number(pt.y.toFixed(4)),
            angolo_gradi: Number((solved.anglesDeg[idx] ?? 90).toFixed(2)),
          })),
        },
        pareti: r.walls.map((w) => {
          const ev = evaluateWallChain(w);
          return {
            codice: w.code,
            nome: w.label,
            totale_m: ev.totalM,
            somma_parziali_m: Number(ev.partialsSumM.toFixed(3)),
            scarto_mm: ev.deltaMm,
            tolleranza_mm: ev.toleranceMm,
            stato_chiusura: ev.status,
            spessore_m: parseNumericMeasureM(w.thicknessM) ?? 0.3,
            serramenti: (w.openings ?? []).map((op) => ({
              etichetta: op.label,
              tipo: op.kind,
              distanza_inizio_m: op.offsetM,
              larghezza_m: parseNumericMeasureM(op.widthM),
              altezza_m: parseNumericMeasureM(op.heightM),
              altezza_da_terra_m:
                op.kind === 'PORTA' ? 0 : (parseNumericMeasureM(op.sillHeightM) ?? 0),
              cerniera: op.hingeSide ?? null,
              apertura: op.swingSide ?? null,
            })),
            segmenti: w.segments.map((s) => ({
              tipo: s.kind,
              tipo_apertura: s.openingType ?? null,
              etichetta: s.label,
              misura_m: parseNumericMeasureM(s.lengthM),
              altezza_vano_m: parseNumericMeasureM(s.openingHeightM),
              parapetto_m: parseNumericMeasureM(s.sillHeightM),
              note: s.notes ?? '',
            })),
          };
        }),
        diagonali: r.diagonals.map((d) => ({
          codice: d.code,
          da_vertice: d.fromVertexIndex + 1,
          a_vertice: d.toVertexIndex + 1,
          etichetta: formatDiagonalLabel(
            d.fromVertexIndex,
            d.toVertexIndex,
            r.walls.length,
            d.code,
          ),
          misura_m: parseNumericMeasureM(d.lengthM),
        })),
      };
    }),
    varchi_spessori: internalData.passages.map((p) => ({
      piano: floorById.get(p.floorId) ?? 'Piano',
      da_vano: roomById.get(p.fromRoomId) ?? p.fromRoomId,
      a_vano: roomById.get(p.toRoomId) ?? p.toRoomId,
      varco: p.openingLabel,
      spessore_muro_m: parseNumericMeasureM(p.wallThicknessM),
      note: p.notes ?? '',
    })),
  };
  return JSON.stringify(payload, null, 2);
}

async function buildInternalXlsxBytes(
  internalData: InternalSurveyData,
  roomSchematics: Map<string, string>,
): Promise<Uint8Array> {
  const flatRows = flattenInternalRows(internalData);
  const floorById = new Map(internalData.floors.map((f) => [f.id, f.name]));
  const roomById = new Map(internalData.rooms.map((r) => [r.id, r.name]));

  // Sheet 1: Catena_Pareti
  const chainHeaders = [
    'Piano',
    'Vano',
    'Parete',
    'Totale_Parete_m',
    'Somma_Parziali_m',
    'Scarto_mm',
    'Stato_Chiusura',
    'Passo',
    'Tipo_Segmento',
    'Etichetta',
    'Misura_m',
    'H_Vano_m',
    'Hp_Davanzale_m',
    'Note',
    'Foto_Schermo_DISTO',
    'Foto_Serramento',
  ];
  const chainImages: XlsxImageEntry[] = [];
  const chainRows: XlsxCell[][] = flatRows.map((r, idx) => {
    const rowIdx0 = idx + 1;
    const screenBytes = tryDecodeDataUrl(r.screenImgPath);
    if (screenBytes) {
      chainImages.push({
        col: 14,
        row: rowIdx0,
        bytes: screenBytes,
        ext: 'jpg',
        maxWidthPx: 164,
        maxHeightPx: 112,
        offsetX: 8,
        offsetY: 6,
      });
    }
    const openBytes = tryDecodeDataUrl(r.openingPhotoPath);
    if (openBytes) {
      chainImages.push({
        col: 15,
        row: rowIdx0,
        bytes: openBytes,
        ext: 'jpg',
        maxWidthPx: 164,
        maxHeightPx: 112,
        offsetX: 8,
        offsetY: 6,
      });
    }
    return [
      { type: 'text', value: r.piano },
      { type: 'text', value: r.vano },
      { type: 'text', value: r.parete },
      r.totaleM !== null ? { type: 'number', value: r.totaleM } : { type: 'text', value: '' },
      r.sommaParzialiM > 0
        ? { type: 'number', value: r.sommaParzialiM }
        : { type: 'text', value: '' },
      r.scartoMm !== null ? { type: 'integer', value: r.scartoMm } : { type: 'text', value: '' },
      { type: 'text', value: r.statoChiusura },
      { type: 'integer', value: r.passo },
      { type: 'text', value: r.tipoSegmento },
      { type: 'text', value: r.etichetta },
      r.misuraM !== null ? { type: 'number', value: r.misuraM } : { type: 'text', value: r.misuraRaw },
      r.hVanoM !== null ? { type: 'number', value: r.hVanoM } : { type: 'text', value: '' },
      r.hpDavanzaleM !== null
        ? { type: 'number', value: r.hpDavanzaleM }
        : { type: 'text', value: '' },
      { type: 'text', value: r.note },
      {
        type: 'text',
        value: r.screenImgPath ? `foto_interne/${r.photoCode}_disto.jpg` : '',
        captionStyle: Boolean(screenBytes),
      },
      {
        type: 'text',
        value: r.openingPhotoPath ? `foto_interne/${r.photoCode}_serramento.jpg` : '',
        captionStyle: Boolean(openBytes),
      },
    ];
  });

  // Sheet 2: Vani_Squadro_Planimetrie
  const roomHeaders = [
    'Piano',
    'Vano',
    'Superficie_mq',
    'Perimetro_m',
    'H_Locale_m',
    'Diagonali_Misurate',
    'Delta_Diag_mm',
    'Stato_Squadro',
    'Note_Squadro',
    'Planimetria_Vano',
  ];
  const roomImages: XlsxImageEntry[] = [];
  const roomRows: XlsxCell[][] = internalData.rooms.map((room, idx) => {
    const solved = solveRoomPolygon(room);
    const floorName = floorById.get(room.floorId) ?? 'Piano';
    const schematicDataUrl = roomSchematics.get(room.id) ?? null;
    const schematicBytes = tryDecodeDataUrl(schematicDataUrl);
    if (schematicBytes) {
      roomImages.push({
        col: 9,
        row: idx + 1,
        bytes: schematicBytes,
        ext: 'jpg',
        maxWidthPx: 320,
        maxHeightPx: 214,
        offsetX: 8,
        offsetY: 6,
      });
    }
    const diagText = room.diagonals
      .map(
        (d) =>
          `${formatDiagonalLabel(d.fromVertexIndex, d.toVertexIndex, room.walls.length, d.code)} = ${d.lengthM || '—'} m`,
      )
      .join('; ');
    const hLoc = parseNumericMeasureM(room.ceilingHeightM);

    return [
      { type: 'text', value: floorName },
      { type: 'text', value: room.name },
      { type: 'number', value: Number(solved.areaSqm.toFixed(2)) },
      { type: 'number', value: Number(solved.perimeterM.toFixed(2)) },
      hLoc !== null ? { type: 'number', value: hLoc } : { type: 'text', value: '' },
      { type: 'text', value: diagText },
      solved.diagDiffMm !== null
        ? { type: 'integer', value: solved.diagDiffMm }
        : { type: 'text', value: '' },
      { type: 'text', value: solved.squarenessTitle },
      { type: 'text', value: solved.squarenessDetail },
      {
        type: 'text',
        value: schematicBytes ? `${sanitizeName(floorName)}_${sanitizeName(room.name)}.jpg` : '',
        captionStyle: Boolean(schematicBytes),
      },
    ];
  });

  // Sheet 3: Diagonali_e_Varchi
  const extraHeaders = [
    'Piano',
    'Tipo',
    'Vano_o_Da',
    'A_Vano',
    'Codice_o_Varco',
    'Etichetta_Vertici',
    'Misura_o_Spessore_m',
    'Note',
    'Foto_Schermo',
  ];
  const extraImages: XlsxImageEntry[] = [];
  const extraRows: XlsxCell[][] = [];
  internalData.rooms.forEach((room) => {
    const floorName = floorById.get(room.floorId) ?? 'Piano';
    room.diagonals.forEach((d) => {
      const rowIdx0 = extraRows.length + 1;
      const bytes = tryDecodeDataUrl(d.screenImgPath);
      if (bytes) {
        extraImages.push({
          col: 8,
          row: rowIdx0,
          bytes,
          ext: 'jpg',
          maxWidthPx: 164,
          maxHeightPx: 112,
          offsetX: 8,
          offsetY: 6,
        });
      }
      const m = parseNumericMeasureM(d.lengthM);
      extraRows.push([
        { type: 'text', value: floorName },
        { type: 'text', value: 'DIAGONALE' },
        { type: 'text', value: room.name },
        { type: 'text', value: '' },
        { type: 'text', value: d.code },
        {
          type: 'text',
          value: formatDiagonalLabel(d.fromVertexIndex, d.toVertexIndex, room.walls.length),
        },
        m !== null ? { type: 'number', value: m } : { type: 'text', value: d.lengthM },
        { type: 'text', value: d.notes ?? '' },
        {
          type: 'text',
          value: d.screenImgPath ? `diagonale_${room.name}_${d.code}.jpg` : '',
          captionStyle: Boolean(bytes),
        },
      ]);
    });
  });
  internalData.passages.forEach((p) => {
    const floorName = floorById.get(p.floorId) ?? 'Piano';
    const thick = parseNumericMeasureM(p.wallThicknessM);
    extraRows.push([
      { type: 'text', value: floorName },
      { type: 'text', value: 'SPESSORE_MURO' },
      { type: 'text', value: roomById.get(p.fromRoomId) ?? p.fromRoomId },
      { type: 'text', value: roomById.get(p.toRoomId) ?? p.toRoomId },
      { type: 'text', value: p.openingLabel || 'Varco' },
      { type: 'text', value: 'Collegamento tra vani' },
      thick !== null
        ? { type: 'number', value: thick }
        : { type: 'text', value: p.wallThicknessM },
      { type: 'text', value: p.notes ?? '' },
      { type: 'text', value: '' },
    ]);
  });

  const sheets: XlsxSheetInput[] = [
    {
      name: 'Catena_Pareti',
      headers: chainHeaders,
      rows: chainRows,
      colWidths: [14, 16, 8, 15, 16, 11, 24, 7, 18, 18, 12, 11, 13, 22, 26, 26],
      images: chainImages,
      photoRowHeightPt: 112,
      defaultDataRowHeightPt: 22,
      freezeTopRow: true,
    },
    {
      name: 'Vani_Squadro_Planimetrie',
      headers: roomHeaders,
      rows: roomRows,
      colWidths: [14, 18, 14, 13, 12, 34, 14, 28, 42, 46],
      images: roomImages,
      photoRowHeightPt: 220,
      defaultDataRowHeightPt: 28,
      freezeTopRow: true,
    },
  ];

  if (extraRows.length > 0) {
    sheets.push({
      name: 'Diagonali_e_Varchi',
      headers: extraHeaders,
      rows: extraRows,
      colWidths: [14, 15, 18, 18, 16, 30, 18, 24, 26],
      images: extraImages,
      photoRowHeightPt: 112,
      defaultDataRowHeightPt: 22,
      freezeTopRow: true,
    });
  }

  return await writeXlsxWorkbook(sheets);
}

async function exportInternalSurveyFile(
  internalData: InternalSurveyData,
  projectTitle: string,
  format: ExportFormat,
  metadata?: SurveyExportMetadata,
): Promise<string> {
  const baseName = sanitizeName(projectTitle);
  const floorById = new Map(internalData.floors.map((f) => [f.id, f.name]));

  const roomSchematics = new Map<string, string>();
  if (format === 'XLSX' || format === 'CSV' || format === 'ZIP') {
    internalData.rooms.forEach((room) => {
      const floorName = floorById.get(room.floorId) ?? 'Piano';
      const dataUrl = renderRoomSchematicPlanDataUrl(
        room,
        floorName,
        internalData.passages,
        0.9,
      );
      if (dataUrl) roomSchematics.set(room.id, dataUrl);
    });
  }

  if (format === 'XLSX') {
    const bytes = await buildInternalXlsxBytes(internalData, roomSchematics);
    const fileName = `${baseName}.xlsx`;
    const blob = new Blob([bytes.buffer as ArrayBuffer], {
      type: 'application/vnd.openxmlformats-officedocument.spreadsheetml.sheet',
    });
    triggerDownload(blob, fileName);
    return fileName;
  }

  if (format === 'CSV') {
    const csv = buildInternalCsvString(internalData);
    const fileName = `${baseName}.csv`;
    triggerDownload(new Blob([csv], { type: 'text/csv;charset=utf-8' }), fileName);
    let delay = 250;
    roomSchematics.forEach((dataUrl, roomId) => {
      const room = internalData.rooms.find((r) => r.id === roomId);
      if (!room) return;
      const roomSlug = sanitizeName(room.name);
      window.setTimeout(() => {
        const arr = dataUrlToUint8Array(dataUrl);
        triggerDownload(
          new Blob([arr.buffer as ArrayBuffer], { type: 'image/jpeg' }),
          `${baseName}_${roomSlug}_schema.jpg`,
        );
      }, delay);
      delay += 220;
    });
    return fileName;
  }

  if (format === 'JSON') {
    const json = buildInternalJsonString(internalData, projectTitle, metadata);
    const fileName = `${baseName}.json`;
    triggerDownload(
      new Blob([json], { type: 'application/json;charset=utf-8' }),
      fileName,
    );
    return fileName;
  }

  if (format === 'PYTHON') {
    const py = buildPythonScriptString([], projectTitle, metadata);
    const fileName = `${baseName}_analisi.py`;
    triggerDownload(
      new Blob([py], { type: 'text/x-python;charset=utf-8' }),
      fileName,
    );
    return fileName;
  }

  const zip = new JSZip();
  zip.file(`${baseName}.csv`, buildInternalCsvString(internalData));
  zip.file(
    `${baseName}.json`,
    buildInternalJsonString(internalData, projectTitle, metadata),
  );
  zip.file(
    `${baseName}.xlsx`,
    await buildInternalXlsxBytes(internalData, roomSchematics),
  );
  zip.file(
    `${baseName}_analisi.py`,
    buildPythonScriptString([], projectTitle, metadata),
  );

  const flatRows = flattenInternalRows(internalData);
  flatRows.forEach((r) => {
    if (r.screenImgPath) {
      zip.file(
        `foto_interne/${r.photoCode}_disto.jpg`,
        dataUrlToUint8Array(r.screenImgPath),
      );
    }
    if (r.openingPhotoPath) {
      zip.file(
        `foto_interne/${r.photoCode}_serramento.jpg`,
        dataUrlToUint8Array(r.openingPhotoPath),
      );
    }
  });

  roomSchematics.forEach((dataUrl, roomId) => {
    const room = internalData.rooms.find((r) => r.id === roomId);
    if (!room) return;
    const floorName = floorById.get(room.floorId) ?? 'Piano';
    zip.file(
      `planimetrie_vani/${sanitizeName(floorName)}_${sanitizeName(room.name)}.jpg`,
      dataUrlToUint8Array(dataUrl),
    );
  });

  const zipBlob = await zip.generateAsync({ type: 'blob' });
  const fileName = `${baseName}_pacchetto_completo.zip`;
  triggerDownload(zipBlob, fileName);
  return fileName;
}

export async function generateAnnotatedPlanimetrie(
  points: SurveyPoint[],
  plan1ImgPath: string | null | undefined,
  plan2ImgPath: string | null | undefined,
): Promise<{ plan1Composite: string | null; plan2Composite: string | null }> {
  const overlay1 = collectGeneralPlanOverlay(points, 1);
  const overlay2 = collectGeneralPlanOverlay(points, 2);

  const [plan1Composite, plan2Composite] = await Promise.all([
    plan1ImgPath
      ? renderCompositePlanDataUrl(
          plan1ImgPath,
          overlay1.markers,
          0.9,
          overlay1.segments,
        )
      : Promise.resolve(null),
    plan2ImgPath
      ? renderCompositePlanDataUrl(
          plan2ImgPath,
          overlay2.markers,
          0.9,
          overlay2.segments,
        )
      : Promise.resolve(null),
  ]);

  return { plan1Composite, plan2Composite };
}

export async function exportSurveyFile(
  points: SurveyPoint[],
  projectTitle: string,
  format: ExportFormat,
  metadata?: SurveyExportMetadata,
): Promise<string> {
  if (
    metadata?.surveyMode === 'INTERNO_PLANIMETRICO' &&
    metadata.internalData
  ) {
    return exportInternalSurveyFile(
      metadata.internalData,
      projectTitle,
      format,
      metadata,
    );
  }

  const baseName = sanitizeName(projectTitle);
  const hasAnyPlanImg = Boolean(metadata?.plan1ImgPath || metadata?.plan2ImgPath);
  const needsPlans = format === 'XLSX' || format === 'CSV' || format === 'ZIP';
  const [{ plan1Composite, plan2Composite }, rowQuotaImages] = needsPlans
    ? await Promise.all([
        generateAnnotatedPlanimetrie(
          points,
          metadata?.plan1ImgPath,
          metadata?.plan2ImgPath,
        ),
        format === 'XLSX' || format === 'ZIP'
          ? generateRowQuotaPlanImages(points, metadata)
          : Promise.resolve(new Map<number, RowQuotaPlanExportItem>()),
      ])
    : [{ plan1Composite: null, plan2Composite: null }, new Map<number, RowQuotaPlanExportItem>()];

  if (format === 'XLSX') {
    const bytes = await buildXlsxBytes(
      points,
      projectTitle,
      metadata,
      plan1Composite,
      plan2Composite,
      rowQuotaImages,
    );
    const fileName = `${baseName}.xlsx`;
    const blob = new Blob([bytes.buffer as ArrayBuffer], {
      type: 'application/vnd.openxmlformats-officedocument.spreadsheetml.sheet',
    });
    triggerDownload(blob, fileName);
    return fileName;
  }

  if (format === 'CSV') {
    const csv = buildCsvString(points, hasAnyPlanImg);
    const fileName = `${baseName}.csv`;
    const blob = new Blob([csv], { type: 'text/csv;charset=utf-8' });
    triggerDownload(blob, fileName);

    if (plan1Composite) {
      window.setTimeout(() => {
        const arr = dataUrlToUint8Array(plan1Composite);
        triggerDownload(
          new Blob([arr.buffer as ArrayBuffer], { type: 'image/jpeg' }),
          `${baseName}_planimetria_1.jpg`,
        );
      }, 250);
    }
    if (plan2Composite) {
      window.setTimeout(() => {
        const arr = dataUrlToUint8Array(plan2Composite);
        triggerDownload(
          new Blob([arr.buffer as ArrayBuffer], { type: 'image/jpeg' }),
          `${baseName}_planimetria_2.jpg`,
        );
      }, 500);
    }
    return fileName;
  }

  if (format === 'JSON') {
    const json = buildJsonString(points, projectTitle, metadata);
    const fileName = `${baseName}.json`;
    const blob = new Blob([json], { type: 'application/json;charset=utf-8' });
    triggerDownload(blob, fileName);
    return fileName;
  }

  if (format === 'PYTHON') {
    const py = buildPythonScriptString(points, projectTitle, metadata);
    const fileName = `${baseName}_analisi.py`;
    const blob = new Blob([py], { type: 'text/x-python;charset=utf-8' });
    triggerDownload(blob, fileName);
    return fileName;
  }

  const zip = new JSZip();
  zip.file(`${baseName}.csv`, buildCsvString(points, hasAnyPlanImg));
  zip.file(`${baseName}.json`, buildJsonString(points, projectTitle, metadata));
  zip.file(
    `${baseName}.xlsx`,
    await buildXlsxBytes(
      points,
      projectTitle,
      metadata,
      plan1Composite,
      plan2Composite,
      rowQuotaImages,
    ),
  );
  zip.file(`${baseName}_analisi.py`, buildPythonScriptString(points, projectTitle, metadata));

  points.forEach((pt, idx) => {
    const code = formatCode(idx);
    if (pt.screenImgPath) {
      zip.file(`foto/${code}_schermo.jpg`, dataUrlToUint8Array(pt.screenImgPath));
    }
    if (pt.refDaImgPath) {
      zip.file(`foto/${code}_rif_DA.jpg`, dataUrlToUint8Array(pt.refDaImgPath));
    }
    if (pt.refAImgPath) {
      zip.file(`foto/${code}_rif_A.jpg`, dataUrlToUint8Array(pt.refAImgPath));
    }
    const rowQuota = rowQuotaImages.get(idx);
    if (rowQuota) {
      zip.file(`planimetrie/righe/${code}_quota.jpg`, dataUrlToUint8Array(rowQuota.dataUrl));
    }
  });

  if (plan1Composite) {
    zip.file(
      `planimetrie/${baseName}_planimetria_1.jpg`,
      dataUrlToUint8Array(plan1Composite),
    );
  }
  if (plan2Composite) {
    zip.file(
      `planimetrie/${baseName}_planimetria_2.jpg`,
      dataUrlToUint8Array(plan2Composite),
    );
  }

  const zipBlob = await zip.generateAsync({ type: 'blob' });
  const fileName = `${baseName}_pacchetto_completo.zip`;
  triggerDownload(zipBlob, fileName);
  return fileName;
}
