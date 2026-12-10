import { createWorker, Worker } from 'tesseract.js';
import { DistoModel } from '../types/survey';
import { loadImage } from './imageUtils';

let workerPromise: Promise<Worker> | null = null;

async function getOcrWorker(): Promise<Worker> {
  if (!workerPromise) {
    workerPromise = (async () => {
      try {
        const worker = await createWorker('eng');
        await worker.setParameters({
          tessedit_char_whitelist: '0123456789.,mMoO ',
        });
        return worker;
      } catch (err) {
        workerPromise = null;
        throw err;
      }
    })();
  }
  return workerPromise;
}

export async function warmUpOcrWorker(): Promise<boolean> {
  try {
    await getOcrWorker();
    return true;
  } catch {
    return false;
  }
}

function preprocessCanvasForDisto(
  img: HTMLImageElement,
  model: DistoModel,
  enhanced: boolean,
): HTMLCanvasElement {
  const canvas = document.createElement('canvas');
  canvas.width = img.naturalWidth;
  canvas.height = img.naturalHeight;
  const ctx = canvas.getContext('2d');
  if (!ctx) throw new Error('Canvas 2D context unavailable');

  ctx.drawImage(img, 0, 0);
  if (!enhanced) return canvas;

  const imageData = ctx.getImageData(0, 0, canvas.width, canvas.height);
  const data = imageData.data;

  const contrast = model === 'CLASSIC' ? 1.65 : 1.35;
  const translate = (-0.5 * contrast + 0.5) * 255;

  for (let i = 0; i < data.length; i += 4) {
    let r = data[i];
    let g = data[i + 1];
    let b = data[i + 2];

    if (model === 'CLASSIC') {
      const lum = 0.299 * r + 0.587 * g + 0.114 * b;
      r = lum;
      g = lum;
      b = lum;
    }

    data[i] = Math.max(0, Math.min(255, r * contrast + translate));
    data[i + 1] = Math.max(0, Math.min(255, g * contrast + translate));
    data[i + 2] = Math.max(0, Math.min(255, b * contrast + translate));
  }

  ctx.putImageData(imageData, 0, 0);
  return canvas;
}

interface OcrLineBox {
  text: string;
  bboxHeight: number;
  centerY: number;
}

interface Candidate {
  value: string;
  score: number;
  decimals: number;
}

function cleanNumericLine(raw: string): string {
  return raw
    .replace(/,/g, '.')
    .replace(/[Oo]/g, '0')
    .replace(/(\d)\s*\.\s*(\d)/g, '$1.$2')
    .replace(/[mM]/g, ' ')
    .trim();
}

function parseBestDistoNumber(
  lines: OcrLineBox[],
  imageHeight: number,
  fullText: string,
): Candidate | null {
  const decimalRegex = /\d+\.\d{1,4}/g;
  const intRegex = /\d+/g;
  const safeImgH = Math.max(
    1,
    imageHeight,
    ...lines.map((l) => l.centerY + l.bboxHeight * 0.5),
  );

  interface RawMatch {
    value: string;
    decimals: number;
    bboxHeight: number;
    centerY: number;
  }

  const rawDecimals: RawMatch[] = [];
  const rawInts: RawMatch[] = [];

  for (const line of lines) {
    const cleaned = cleanNumericLine(line.text).replace(/\s+/g, '');
    if (!cleaned) continue;

    let match: RegExpExecArray | null;
    decimalRegex.lastIndex = 0;
    let foundDecimal = false;
    while ((match = decimalRegex.exec(cleaned)) !== null) {
      foundDecimal = true;
      const v = match[0];
      const dotIdx = v.indexOf('.');
      const decimals = dotIdx >= 0 ? v.length - dotIdx - 1 : 0;
      rawDecimals.push({
        value: v,
        decimals,
        bboxHeight: line.bboxHeight,
        centerY: line.centerY,
      });
    }

    if (!foundDecimal) {
      intRegex.lastIndex = 0;
      while ((match = intRegex.exec(cleaned)) !== null) {
        rawInts.push({
          value: match[0],
          decimals: 0,
          bboxHeight: line.bboxHeight,
          centerY: line.centerY,
        });
      }
    }
  }

  const pool = rawDecimals.length > 0 ? rawDecimals : rawInts;
  if (pool.length > 0) {
    const maxHeight = Math.max(1, ...pool.map((c) => c.bboxHeight));
    const candidates: Candidate[] = pool.map((item) => {
      const sizeRatio = item.bboxHeight / maxHeight;
      const bottomRatio = Math.min(1, Math.max(0, item.centerY / safeImgH));
      const decimalBonus =
        item.decimals >= 2 ? 0.18 : item.decimals === 1 ? 0.08 : 0;
      // Weight both largest font height and lowest position on the display
      const score = 0.55 * sizeRatio + 0.45 * bottomRatio + decimalBonus;
      return { value: item.value, score, decimals: item.decimals };
    });

    candidates.sort((a, b) => b.score - a.score);
    return candidates[0];
  }

  const normalizedFull = cleanNumericLine(fullText).replace(/\s+/g, '');
  const decMatches = normalizedFull.match(/\d+\.\d{1,4}/g);
  if (decMatches && decMatches.length > 0) {
    const last = decMatches[decMatches.length - 1];
    const dotIdx = last.indexOf('.');
    return {
      value: last,
      score: 0.2,
      decimals: dotIdx >= 0 ? last.length - dotIdx - 1 : 0,
    };
  }

  const intMatches = normalizedFull.match(/\d+/g);
  if (intMatches && intMatches.length > 0) {
    return { value: intMatches[intMatches.length - 1], score: 0.05, decimals: 0 };
  }
  return null;
}

export async function extractDistoMeasure(
  imageDataUrl: string,
  model: DistoModel,
): Promise<string | null> {
  const img = await loadImage(imageDataUrl);
  const worker = await getOcrWorker();

  const runOnCanvas = async (
    canvas: HTMLCanvasElement,
  ): Promise<Candidate | null> => {
    const result = await worker.recognize(canvas, {}, { blocks: true });
    const lines: OcrLineBox[] = [];

    const blocks = result.data.blocks ?? [];
    for (const block of blocks) {
      for (const paragraph of block.paragraphs) {
        for (const line of paragraph.lines) {
          const bboxH = Math.max(4, line.bbox.y1 - line.bbox.y0);
          const centerY = (line.bbox.y0 + line.bbox.y1) / 2;
          lines.push({ text: line.text, bboxHeight: bboxH, centerY });
        }
      }
    }

    return parseBestDistoNumber(lines, canvas.height, result.data.text);
  };

  const enhancedCanvas = preprocessCanvasForDisto(img, model, true);
  const fromEnhanced = await runOnCanvas(enhancedCanvas);
  if (fromEnhanced && fromEnhanced.decimals >= 2) {
    return fromEnhanced.value;
  }

  const originalCanvas = preprocessCanvasForDisto(img, model, false);
  const fromOriginal = await runOnCanvas(originalCanvas);

  if (!fromEnhanced) return fromOriginal?.value ?? null;
  if (!fromOriginal) return fromEnhanced.value;
  return fromOriginal.score > fromEnhanced.score
    ? fromOriginal.value
    : fromEnhanced.value;
}
