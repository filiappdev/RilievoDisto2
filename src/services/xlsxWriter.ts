import JSZip from 'jszip';

export type XlsxCell =
  | { type: 'text'; value: string; captionStyle?: boolean }
  | { type: 'number'; value: number }
  | { type: 'integer'; value: number };

export interface XlsxImageEntry {
  col: number; // 0-based column index
  row: number; // 0-based row index (row 1 header = 0, first data row = 1)
  bytes: Uint8Array;
  ext?: 'jpg' | 'png';
  maxWidthPx?: number;
  maxHeightPx?: number;
  offsetX?: number;
  offsetY?: number;
}

export interface XlsxSheetInput {
  name: string;
  headers: string[];
  rows: XlsxCell[][];
  colWidths?: number[];
  images?: XlsxImageEntry[];
  photoRowHeightPt?: number;
  defaultDataRowHeightPt?: number;
  freezeTopRow?: boolean;
}

const EMU_PER_PX = 9525;

function escapeXml(input: string): string {
  return input
    .replace(/&/g, '&amp;')
    .replace(/</g, '&lt;')
    .replace(/>/g, '&gt;')
    .replace(/"/g, '&quot;')
    .replace(/'/g, '&apos;');
}

function colLetter(index: number): string {
  let n = index + 1;
  let result = '';
  while (n > 0) {
    const rem = (n - 1) % 26;
    result = String.fromCharCode(65 + rem) + result;
    n = Math.floor((n - 1) / 26);
  }
  return result;
}

function detectImageDimensions(bytes: Uint8Array): { width: number; height: number } {
  // PNG check
  if (
    bytes.length >= 24 &&
    bytes[0] === 0x89 &&
    bytes[1] === 0x50 &&
    bytes[2] === 0x4e &&
    bytes[3] === 0x47
  ) {
    const width =
      (bytes[16] << 24) | (bytes[17] << 16) | (bytes[18] << 8) | bytes[19];
    const height =
      (bytes[20] << 24) | (bytes[21] << 16) | (bytes[22] << 8) | bytes[23];
    if (width > 0 && height > 0) return { width, height };
  }

  // JPEG SOF marker scan
  if (bytes.length >= 4 && bytes[0] === 0xff && bytes[1] === 0xd8) {
    let i = 2;
    while (i + 3 < bytes.length) {
      if (bytes[i] !== 0xff) {
        i++;
        continue;
      }
      while (i < bytes.length && bytes[i] === 0xff) i++;
      if (i >= bytes.length) break;
      const marker = bytes[i++];
      if (marker === 0xd9 || marker === 0xda) break;
      if ((marker >= 0xd0 && marker <= 0xd7) || marker === 0x01 || marker === 0x00) {
        continue;
      }
      if (i + 1 >= bytes.length) break;
      const segLen = (bytes[i] << 8) | bytes[i + 1];
      if (segLen < 2 || i + segLen > bytes.length) break;

      const isSof =
        (marker >= 0xc0 && marker <= 0xc3) ||
        (marker >= 0xc5 && marker <= 0xc7) ||
        (marker >= 0xc9 && marker <= 0xcb) ||
        (marker >= 0xcd && marker <= 0xcf);

      if (isSof && segLen >= 7) {
        const height = (bytes[i + 3] << 8) | bytes[i + 4];
        const width = (bytes[i + 5] << 8) | bytes[i + 6];
        if (width > 0 && height > 0) return { width, height };
      }
      i += segLen;
    }
  }

  return { width: 4, height: 3 };
}

function buildContentTypesXml(
  sheetCount: number,
  drawingIndices: number[],
): string {
  const overrides = [
    `<Override PartName="/xl/workbook.xml" ContentType="application/vnd.openxmlformats-officedocument.spreadsheetml.sheet.main+xml"/>`,
    `<Override PartName="/xl/styles.xml" ContentType="application/vnd.openxmlformats-officedocument.spreadsheetml.styles+xml"/>`,
  ];
  for (let i = 1; i <= sheetCount; i++) {
    overrides.push(
      `<Override PartName="/xl/worksheets/sheet${i}.xml" ContentType="application/vnd.openxmlformats-officedocument.spreadsheetml.worksheet+xml"/>`,
    );
  }
  for (const dIdx of drawingIndices) {
    overrides.push(
      `<Override PartName="/xl/drawings/drawing${dIdx}.xml" ContentType="application/vnd.openxmlformats-officedocument.drawing+xml"/>`,
    );
  }
  return `<?xml version="1.0" encoding="UTF-8" standalone="yes"?>
<Types xmlns="http://schemas.openxmlformats.org/package/2006/content-types">
  <Default Extension="rels" ContentType="application/vnd.openxmlformats-package.relationships+xml"/>
  <Default Extension="xml" ContentType="application/xml"/>
  <Default Extension="jpg" ContentType="image/jpeg"/>
  <Default Extension="jpeg" ContentType="image/jpeg"/>
  <Default Extension="png" ContentType="image/png"/>
  ${overrides.join('\n  ')}
</Types>`;
}

const ROOT_RELS_XML = `<?xml version="1.0" encoding="UTF-8" standalone="yes"?>
<Relationships xmlns="http://schemas.openxmlformats.org/package/2006/relationships">
  <Relationship Id="rId1" Type="http://schemas.openxmlformats.org/officeDocument/2006/relationships/officeDocument" Target="xl/workbook.xml"/>
</Relationships>`;

function buildWorkbookXml(sheetNames: string[]): string {
  const sheets = sheetNames
    .map(
      (name, idx) =>
        `<sheet name="${escapeXml(name.slice(0, 31))}" sheetId="${idx + 1}" r:id="rId${idx + 1}"/>`,
    )
    .join('\n    ');
  return `<?xml version="1.0" encoding="UTF-8" standalone="yes"?>
<workbook xmlns="http://schemas.openxmlformats.org/spreadsheetml/2006/main" xmlns:r="http://schemas.openxmlformats.org/officeDocument/2006/relationships">
  <sheets>
    ${sheets}
  </sheets>
</workbook>`;
}

function buildWorkbookRelsXml(sheetCount: number): string {
  const rels: string[] = [];
  for (let i = 1; i <= sheetCount; i++) {
    rels.push(
      `<Relationship Id="rId${i}" Type="http://schemas.openxmlformats.org/officeDocument/2006/relationships/worksheet" Target="worksheets/sheet${i}.xml"/>`,
    );
  }
  rels.push(
    `<Relationship Id="rId${sheetCount + 1}" Type="http://schemas.openxmlformats.org/officeDocument/2006/relationships/styles" Target="styles.xml"/>`,
  );
  return `<?xml version="1.0" encoding="UTF-8" standalone="yes"?>
<Relationships xmlns="http://schemas.openxmlformats.org/package/2006/relationships">
  ${rels.join('\n  ')}
</Relationships>`;
}

// Style indices:
// 0 = default
// 1 = header (orange bg, bold white, centered)
// 2 = data cell (vertical center, wrapText)
// 3 = photo caption (8pt muted gray, bottom-aligned cleanly under embedded cell image)
const STYLES_XML = `<?xml version="1.0" encoding="UTF-8" standalone="yes"?>
<styleSheet xmlns="http://schemas.openxmlformats.org/spreadsheetml/2006/main">
  <fonts count="3">
    <font><sz val="11"/><color rgb="FF1C1917"/><name val="Calibri"/></font>
    <font><b/><sz val="11"/><color rgb="FFFFFFFF"/><name val="Calibri"/></font>
    <font><sz val="8"/><color rgb="FF57534E"/><name val="Calibri"/></font>
  </fonts>
  <fills count="3">
    <fill><patternFill patternType="none"/></fill>
    <fill><patternFill patternType="gray125"/></fill>
    <fill><patternFill patternType="solid"><fgColor rgb="FFEA580C"/></patternFill></fill>
  </fills>
  <borders count="2">
    <border><left/><right/><top/><bottom/><diagonal/></border>
    <border>
      <left style="thin"><color rgb="FFD6D3D1"/></left>
      <right style="thin"><color rgb="FFD6D3D1"/></right>
      <top style="thin"><color rgb="FFD6D3D1"/></top>
      <bottom style="thin"><color rgb="FFD6D3D1"/></bottom>
      <diagonal/>
    </border>
  </borders>
  <cellStyleXfs count="1">
    <xf numFmtId="0" fontId="0" fillId="0" borderId="0"/>
  </cellStyleXfs>
  <cellXfs count="4">
    <xf numFmtId="0" fontId="0" fillId="0" borderId="0" xfId="0"/>
    <xf numFmtId="0" fontId="1" fillId="2" borderId="1" xfId="0" applyFont="1" applyFill="1" applyBorder="1" applyAlignment="1">
      <alignment horizontal="center" vertical="center" wrapText="1"/>
    </xf>
    <xf numFmtId="0" fontId="0" fillId="0" borderId="1" xfId="0" applyFont="1" applyBorder="1" applyAlignment="1">
      <alignment vertical="center" wrapText="1"/>
    </xf>
    <xf numFmtId="0" fontId="2" fillId="0" borderId="1" xfId="0" applyFont="1" applyBorder="1" applyAlignment="1">
      <alignment horizontal="center" vertical="bottom"/>
    </xf>
  </cellXfs>
</styleSheet>`;

function buildSheetXml(
  sheet: XlsxSheetInput,
  hasDrawing: boolean,
): string {
  const imageRows = new Set<number>((sheet.images ?? []).map((img) => img.row));
  const photoRowHt = sheet.photoRowHeightPt ?? 116;
  const normalRowHt = sheet.defaultDataRowHeightPt ?? 24;

  const parts: string[] = [
    '<?xml version="1.0" encoding="UTF-8" standalone="yes"?>',
    '<worksheet xmlns="http://schemas.openxmlformats.org/spreadsheetml/2006/main" xmlns:r="http://schemas.openxmlformats.org/officeDocument/2006/relationships">',
  ];

  if (sheet.freezeTopRow !== false) {
    parts.push(
      '<sheetViews><sheetView workbookViewId="0"><pane ySplit="1" topLeftCell="A2" activePane="bottomLeft" state="frozen"/></sheetView></sheetViews>',
    );
  }
  parts.push(`<sheetFormatPr defaultRowHeight="${normalRowHt}"/>`);

  parts.push('<cols>');
  sheet.headers.forEach((_, idx) => {
    const col = idx + 1;
    const width =
      sheet.colWidths?.[idx] ?? (idx === 0 ? 6 : idx >= 4 && idx <= 7 ? 22 : 24);
    parts.push(`<col min="${col}" max="${col}" width="${width}" customWidth="1"/>`);
  });
  parts.push('</cols><sheetData>');

  parts.push('<row r="1" ht="28" customHeight="1">');
  sheet.headers.forEach((title, cIdx) => {
    const ref = `${colLetter(cIdx)}1`;
    parts.push(`<c r="${ref}" s="1" t="inlineStr"><is><t>${escapeXml(title)}</t></is></c>`);
  });
  parts.push('</row>');

  sheet.rows.forEach((row, rIdx) => {
    const rowNum = rIdx + 2;
    const rowIdx0 = rIdx + 1;
    const rowHt = imageRows.has(rowIdx0) ? photoRowHt : normalRowHt;
    parts.push(`<row r="${rowNum}" ht="${rowHt}" customHeight="1">`);
    row.forEach((cell, cIdx) => {
      const ref = `${colLetter(cIdx)}${rowNum}`;
      const styleIdx = cell.type === 'text' && cell.captionStyle ? 3 : 2;
      if (cell.type === 'integer' || cell.type === 'number') {
        parts.push(`<c r="${ref}" s="${styleIdx}"><v>${cell.value}</v></c>`);
      } else if (cell.value.length > 0) {
        parts.push(
          `<c r="${ref}" s="${styleIdx}" t="inlineStr"><is><t>${escapeXml(cell.value)}</t></is></c>`,
        );
      } else {
        parts.push(`<c r="${ref}" s="${styleIdx}"/>`);
      }
    });
    parts.push('</row>');
  });

  parts.push('</sheetData>');
  if (hasDrawing) {
    parts.push('<drawing r:id="rId1"/>');
  }
  parts.push('</worksheet>');
  return parts.join('');
}

function buildDrawingArtifacts(
  images: XlsxImageEntry[],
  mediaStartIndex: number,
): {
  drawingXml: string;
  drawingRelsXml: string;
  mediaFiles: { path: string; bytes: Uint8Array }[];
  nextMediaIndex: number;
} {
  const anchors: string[] = [];
  const rels: string[] = [];
  const mediaFiles: { path: string; bytes: Uint8Array }[] = [];
  let mediaIdx = mediaStartIndex;

  images.forEach((img, idx) => {
    const picId = idx + 1;
    const rId = `rId${picId}`;
    const ext = img.ext ?? 'jpg';
    const mediaName = `image${mediaIdx}.${ext}`;
    mediaIdx++;
    mediaFiles.push({ path: `xl/media/${mediaName}`, bytes: img.bytes });

    rels.push(
      `<Relationship Id="${rId}" Type="http://schemas.openxmlformats.org/officeDocument/2006/relationships/image" Target="../media/${mediaName}"/>`,
    );

    const dims = detectImageDimensions(img.bytes);
    const boxW = img.maxWidthPx ?? 166;
    const boxH = img.maxHeightPx ?? 116;
    const scale = Math.min(boxW / dims.width, boxH / dims.height);
    const drawW = Math.max(12, Math.round(dims.width * scale));
    const drawH = Math.max(12, Math.round(dims.height * scale));

    const padX = (img.offsetX ?? 10) + Math.max(0, Math.round((boxW - drawW) / 2));
    const padY = (img.offsetY ?? 6) + Math.max(0, Math.round((boxH - drawH) / 2));

    const fromColOff = Math.round(padX * EMU_PER_PX);
    const fromRowOff = Math.round(padY * EMU_PER_PX);
    const toColOff = Math.round((padX + drawW) * EMU_PER_PX);
    const toRowOff = Math.round((padY + drawH) * EMU_PER_PX);
    const cx = Math.round(drawW * EMU_PER_PX);
    const cy = Math.round(drawH * EMU_PER_PX);

    anchors.push(`<xdr:twoCellAnchor editAs="oneCell">
    <xdr:from>
      <xdr:col>${img.col}</xdr:col><xdr:colOff>${fromColOff}</xdr:colOff>
      <xdr:row>${img.row}</xdr:row><xdr:rowOff>${fromRowOff}</xdr:rowOff>
    </xdr:from>
    <xdr:to>
      <xdr:col>${img.col}</xdr:col><xdr:colOff>${toColOff}</xdr:colOff>
      <xdr:row>${img.row}</xdr:row><xdr:rowOff>${toRowOff}</xdr:rowOff>
    </xdr:to>
    <xdr:pic>
      <xdr:nvPicPr>
        <xdr:cNvPr id="${picId}" name="Foto_${picId}"/>
        <xdr:cNvPicPr><a:picLocks noChangeAspect="1"/></xdr:cNvPicPr>
      </xdr:nvPicPr>
      <xdr:blipFill>
        <a:blip r:embed="${rId}"/>
        <a:stretch><a:fillRect/></a:stretch>
      </xdr:blipFill>
      <xdr:spPr>
        <a:xfrm><a:off x="0" y="0"/><a:ext cx="${cx}" cy="${cy}"/></a:xfrm>
        <a:prstGeom prst="rect"><a:avLst/></a:prstGeom>
      </xdr:spPr>
    </xdr:pic>
    <xdr:clientData/>
  </xdr:twoCellAnchor>`);
  });

  const drawingXml = `<?xml version="1.0" encoding="UTF-8" standalone="yes"?>
<xdr:wsDr xmlns:xdr="http://schemas.openxmlformats.org/spreadsheetml/2006/drawing" xmlns:a="http://schemas.openxmlformats.org/drawingml/2006/main" xmlns:r="http://schemas.openxmlformats.org/officeDocument/2006/relationships">
  ${anchors.join('\n  ')}
</xdr:wsDr>`;

  const drawingRelsXml = `<?xml version="1.0" encoding="UTF-8" standalone="yes"?>
<Relationships xmlns="http://schemas.openxmlformats.org/package/2006/relationships">
  ${rels.join('\n  ')}
</Relationships>`;

  return {
    drawingXml,
    drawingRelsXml,
    mediaFiles,
    nextMediaIndex: mediaIdx,
  };
}

export async function writeXlsxWorkbook(
  sheets: XlsxSheetInput[],
): Promise<Uint8Array> {
  const zip = new JSZip();
  const drawingIndices: number[] = [];
  let nextDrawingIdx = 1;
  let nextMediaIdx = 1;

  sheets.forEach((sheet, idx) => {
    const sheetNum = idx + 1;
    const imgs = sheet.images ?? [];
    const hasDrawing = imgs.length > 0;
    zip.file(`xl/worksheets/sheet${sheetNum}.xml`, buildSheetXml(sheet, hasDrawing));

    if (hasDrawing) {
      const dIdx = nextDrawingIdx++;
      drawingIndices.push(dIdx);
      zip.file(
        `xl/worksheets/_rels/sheet${sheetNum}.xml.rels`,
        `<?xml version="1.0" encoding="UTF-8" standalone="yes"?>
<Relationships xmlns="http://schemas.openxmlformats.org/package/2006/relationships">
  <Relationship Id="rId1" Type="http://schemas.openxmlformats.org/officeDocument/2006/relationships/drawing" Target="../drawings/drawing${dIdx}.xml"/>
</Relationships>`,
      );

      const built = buildDrawingArtifacts(imgs, nextMediaIdx);
      nextMediaIdx = built.nextMediaIndex;
      zip.file(`xl/drawings/drawing${dIdx}.xml`, built.drawingXml);
      zip.file(`xl/drawings/_rels/drawing${dIdx}.xml.rels`, built.drawingRelsXml);
      built.mediaFiles.forEach((mf) => {
        zip.file(mf.path, mf.bytes);
      });
    }
  });

  zip.file('[Content_Types].xml', buildContentTypesXml(sheets.length, drawingIndices));
  zip.file('_rels/.rels', ROOT_RELS_XML);
  zip.file('xl/workbook.xml', buildWorkbookXml(sheets.map((s) => s.name)));
  zip.file('xl/_rels/workbook.xml.rels', buildWorkbookRelsXml(sheets.length));
  zip.file('xl/styles.xml', STYLES_XML);

  return zip.generateAsync({ type: 'uint8array' });
}

export async function writeXlsxBytes(
  sheetName: string,
  headers: string[],
  rows: XlsxCell[][],
  images: XlsxImageEntry[] = [],
  colWidths?: number[],
): Promise<Uint8Array> {
  return writeXlsxWorkbook([
    {
      name: sheetName,
      headers,
      rows,
      images,
      colWidths,
    },
  ]);
}
